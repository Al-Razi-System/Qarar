-- Topics added while the meeting runs: before the agenda is approved and during the meeting («ما يستجد من أعمال»).
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;

alter table qarar_meetings.agenda_items
  add column added_stage text not null default 'prepared'
  constraint agenda_items_added_stage_check check (added_stage in ('prepared', 'during_approval', 'during_meeting'));

create function qarar_meetings.add_live_agenda_topic(
  p_meeting_id uuid, p_title_ar text, p_description text, p_requires_voting boolean, p_client_request_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $function$
declare v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid();
  v_m qarar_meetings.meetings%rowtype; v_created jsonb; v_topic_id uuid; v_item_id uuid; v_order integer;
  v_stage text; v_replay boolean;
begin
  if v_actor is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  if p_client_request_id is null then raise exception using errcode = '22023', message = 'إيصال الإضافة مطلوب.'; end if;
  if char_length(btrim(coalesce(p_title_ar, ''))) not between 5 and 300 then
    raise exception using errcode = '22023', message = 'عنوان الموضوع يجب أن يكون بين 5 و300 حرف.';
  end if;
  if char_length(coalesce(p_description, '')) > 10000 then
    raise exception using errcode = '22023', message = 'وصف الموضوع أطول من الحد المسموح.';
  end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = v_org for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'إضافة المواضيع أثناء الاجتماع من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '23514', message = 'تُضاف المواضيع أثناء انعقاد الاجتماع فقط.';
  end if;
  v_stage := case when exists (select 1 from qarar_meetings.meeting_opening_items
      where meeting_id = v_m.id and item_key = 'agenda_approval' and status = 'done')
    then 'during_meeting' else 'during_approval' end;
  v_created := qarar_topics.create_meeting_scoped_topic(v_org, v_m.id, v_m.governance_unit_id,
    p_title_ar, p_description, 'medium', v_actor, p_client_request_id);
  v_topic_id := (v_created->>'topic_id')::uuid; v_replay := coalesce((v_created->>'idempotent_replay')::boolean, false);
  select id into v_item_id from qarar_meetings.agenda_items
   where meeting_id = v_m.id and topic_id = v_topic_id and organization_id = v_org;
  if v_item_id is null then
    select coalesce(max(agenda_order), 0) + 1 into v_order from qarar_meetings.agenda_items where meeting_id = v_m.id;
    insert into qarar_meetings.agenda_items(organization_id, meeting_id, topic_id, agenda_order, agenda_status, requires_voting, added_stage)
    values (v_org, v_m.id, v_topic_id, v_order, 'pending', coalesce(p_requires_voting, false), v_stage) returning id into v_item_id;
    update qarar_meetings.meetings set updated_at = clock_timestamp() where id = v_m.id;
    perform qarar_audit.append_audit_log(v_org, 'meetings.live_topic.add', 'agenda_items', v_item_id,
      jsonb_build_object('meeting_id', v_m.id, 'topic_id', v_topic_id, 'topic_no', v_created->>'topic_no',
        'added_stage', v_stage, 'requires_voting', coalesce(p_requires_voting, false)));
  else
    select added_stage into v_stage from qarar_meetings.agenda_items where id = v_item_id;
  end if;
  return v_created || jsonb_build_object('meeting_id', v_m.id, 'agenda_item_id', v_item_id,
    'added_stage', v_stage, 'requires_voting', coalesce(p_requires_voting, false), 'idempotent_replay', v_replay);
end $function$;
alter function qarar_meetings.add_live_agenda_topic(uuid,text,text,boolean,uuid) owner to qarar_meetings_executor;
revoke all on function qarar_meetings.add_live_agenda_topic(uuid,text,text,boolean,uuid) from public, anon, authenticated, service_role;
grant execute on function qarar_meetings.add_live_agenda_topic(uuid,text,text,boolean,uuid) to qarar_api_executor;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'meetings', 'qarar_meetings', false
from pg_proc p where p.oid = 'qarar_meetings.add_live_agenda_topic(uuid,text,text,boolean,uuid)'::regprocedure
on conflict (function_oid) do nothing;

create function api_v2.add_live_agenda_topic_v2(
  p_meeting_id uuid, p_title_ar text, p_description text, p_requires_voting boolean, p_client_request_id uuid)
returns jsonb language sql security definer set search_path = pg_catalog
as $$ select qarar_meetings.add_live_agenda_topic($1, $2, $3, $4, $5) $$;
alter function api_v2.add_live_agenda_topic_v2(uuid,text,text,boolean,uuid) owner to qarar_api_executor;
revoke all on function api_v2.add_live_agenda_topic_v2(uuid,text,text,boolean,uuid) from public, anon, service_role;
grant execute on function api_v2.add_live_agenda_topic_v2(uuid,text,text,boolean,uuid) to authenticated;
insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
values ('v2', 'add_live_agenda_topic_v2', 'qarar_meetings', 'add_live_agenda_topic',
  'p_meeting_id uuid, p_title_ar text, p_description text, p_requires_voting boolean, p_client_request_id uuid', 'meetings', 'authenticated');

-- The structure tells the room which items were added during the approval or during the meeting.
CREATE OR REPLACE FUNCTION qarar_meetings.meeting_agenda_structure(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare v_m qarar_meetings.meetings%rowtype;
begin
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  return jsonb_build_object(
    'domains', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name_ar', c.name_ar, 'sort_order', c.sort_order, 'system_key', c.system_key) order by c.sort_order)
      from qarar_governance.topic_classifications_v2 c where c.organization_id = v_m.organization_id and c.status <> 'retired'
       or c.id in (select v.classification_id from qarar_meetings.agenda_items ai join qarar_topics.topics t on t.id = ai.topic_id
                   join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id where ai.meeting_id = v_m.id)), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(jsonb_build_object('agenda_item_id', ai.id,
        'domain_id', (select c.id from qarar_topics.topics t join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id
                        join qarar_governance.topic_classifications_v2 c on c.id = v.classification_id where t.id = ai.topic_id),
        'domain_sort', qarar_meetings.topic_domain_sort(ai.organization_id, ai.topic_id), 'added_stage', ai.added_stage) order by ai.agenda_order)
      from qarar_meetings.agenda_items ai where ai.meeting_id = v_m.id), '[]'::jsonb),
    'opening_items', coalesce((select jsonb_agg(jsonb_build_object('key', o.item_key, 'order', o.item_order, 'status', o.status,
        'completed_at', o.completed_at, 'completed_by_name_ar', u.full_name_ar,
        'resolution_text', o.resolution_text, 'resolution_edited', o.resolution_edited, 'opened_at', o.opened_at,
        'title_ar', case o.item_key when 'agenda_approval' then 'قراءة وإقرار جدول الأعمال'
          when 'previous_minutes_approval' then 'قراءة وإقرار محضر الاجتماع السابق' else 'متابعة تنفيذ القرارات السابقة' end) order by o.item_order)
      from qarar_meetings.meeting_opening_items o left join qarar_iam.users u on u.id = o.completed_by_user_id
      where o.meeting_id = v_m.id), '[]'::jsonb),
    'can_complete_opening', v_m.status = 'in_progress' and qarar_meetings.can_run_opening(v_m.governance_unit_id)
  );
end $function$

;

notify pgrst, 'reload schema';
commit;
