-- Governed topics added while the meeting runs: the chair or the rapporteur picks a topic the council already holds.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;

CREATE OR REPLACE FUNCTION qarar_meetings.search_live_governed_topics(p_meeting_id uuid, p_query text DEFAULT NULL::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'qarar_meetings'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  select *
    into v_m
  from qarar_meetings.meetings
  where id = p_meeting_id
    and organization_id = qarar_iam.current_organization_id();

  if v_m.id is null then
    raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.';
  end if;

  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then raise exception using errcode = '42501', message = 'إضافة المواضيع أثناء الاجتماع من اختصاص رئيس المجلس ومقرره.'; end if;

  if v_m.status <> 'in_progress' then
    return jsonb_build_object(
      'items', '[]'::jsonb,
      'total', 0,
      'locked', true,
      'limit', v_limit,
      'offset', v_offset
    );
  end if;

  return (
    with eligible as (
      select
        t.id,
        t.topic_no,
        t.title_ar,t.typed_creation_request#>>'{snapshot,authoring,discussion_instructions}' as discussion_instructions,
        t.priority,
        t.status,
        t.updated_at,
        t.created_at,
        s.snapshot->>'name_ar' as step_name,
        s.snapshot->>'responsibility' as responsibility,
        source_context.source_meeting_no,
        source_context.source_meeting_title_ar,
        source_context.source_unit_name_ar,
        source_context.source_decision_no,
        source_context.source_decision_text,
        source_context.source_decision_status,
        source_context.source_minutes_status,
        source_context.source_minutes_approved_at
      from qarar_topics.topics t
      left join qarar_governance.workflow_instance_steps s
        on s.id = t.current_workflow_step_id
       and s.workflow_instance_id = t.workflow_instance_id
       and s.status = 'active'
      left join lateral (
        select
          source_m.meeting_no as source_meeting_no,
          source_m.title_ar as source_meeting_title_ar,
          source_unit.name_ar as source_unit_name_ar,
          d.decision_no as source_decision_no,
          d.decision_text as source_decision_text,
          d.decision_status as source_decision_status,
          source_minutes.status as source_minutes_status,
          source_minutes.approved_at as source_minutes_approved_at
        from qarar_decisions.decisions d
        join qarar_meetings.meetings source_m on source_m.id = d.meeting_id
        left join qarar_core.governance_units source_unit on source_unit.id = source_m.governance_unit_id
        left join lateral (
          select mm.status, mm.approved_at
          from qarar_minutes.meeting_minutes mm
          where mm.meeting_id = source_m.id
            and mm.organization_id = source_m.organization_id
          order by mm.approved_at desc nulls last, mm.updated_at desc
          limit 1
        ) source_minutes on true
        where d.topic_id = t.id
          and d.organization_id = t.organization_id
          and d.meeting_id <> v_m.id
        order by coalesce(source_minutes.approved_at, d.issued_at, d.created_at) desc
        limit 1
      ) source_context on true
      where t.organization_id = v_m.organization_id
        and t.current_unit_id = v_m.governance_unit_id
        and (t.topic_type_version_id is null or (select count(*) from qarar_topics.topic_attachments f where f.topic_id=t.id and f.organization_id=t.organization_id)>=coalesce((t.typed_creation_request#>>'{snapshot,authoring,required_attachment_count}')::integer,0))
        and not exists (
          select 1
          from qarar_meetings.agenda_items ai
          where ai.meeting_id = v_m.id
            and ai.topic_id = t.id
        )
        and (
          (t.governance_source = 'legacy' and t.status = 'approved')
          or (
            coalesce(t.governance_source, '') <> 'legacy'
            and t.status in ('new', 'under_review', 'approved')
            and t.routing_status = 'routing_ready'
            and t.workflow_instance_id is not null
            and t.current_workflow_step_id is not null
            and s.assigned_unit_id = v_m.governance_unit_id
            and ( (t.topic_type_version_id is not null and s.snapshot->>'responsibility'='review') or s.snapshot->>'responsibility' in (
              'present',
              'discuss',
              'recommend',
              'initial_approve',
              'final_approve'
            ))
          )
        )
        and (
          nullif(btrim(p_query), '') is null
          or t.topic_no ilike '%' || btrim(p_query) || '%'
          or t.title_ar ilike '%' || btrim(p_query) || '%'
          or source_context.source_decision_no ilike '%' || btrim(p_query) || '%'
          or source_context.source_meeting_no ilike '%' || btrim(p_query) || '%'
        )
    ), paged as (
      select *
      from eligible
      order by created_at desc
      limit v_limit offset v_offset
    )
    select jsonb_build_object(
      'items', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', p.id,
          'topic_no', p.topic_no,
          'title_ar', p.title_ar,'discussion_instructions',p.discussion_instructions,
          'priority', p.priority,
          'status', p.status,
          'updated_at', p.updated_at,
          'current_step', p.step_name,
          'responsibility', p.responsibility,
          'source_meeting_no', p.source_meeting_no,
          'source_meeting_title_ar', p.source_meeting_title_ar,
          'source_unit_name_ar', p.source_unit_name_ar,
          'source_decision_no', p.source_decision_no,
          'source_decision_text', p.source_decision_text,
          'source_decision_status', p.source_decision_status,
          'source_minutes_status', p.source_minutes_status,
          'source_minutes_approved_at', p.source_minutes_approved_at
        ) order by p.created_at desc)
        from paged p
      ), '[]'::jsonb),
      'total', (select count(*) from eligible),
      'locked', false,
      'limit', v_limit,
      'offset', v_offset
    )
  );
end;
$function$;

create function qarar_meetings.add_live_governed_topic(p_meeting_id uuid, p_topic_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $function$
declare v_org uuid := qarar_iam.current_organization_id(); v_m qarar_meetings.meetings%rowtype; v_t qarar_topics.topics%rowtype;
  v_item uuid; v_order integer; v_stage text;
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = v_org for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'إضافة المواضيع أثناء الاجتماع من اختصاص رئيس المجلس ومقرره.'; end if;
  if v_m.status <> 'in_progress' then raise exception using errcode = '23514', message = 'تُضاف المواضيع أثناء انعقاد الاجتماع فقط.'; end if;
  select * into v_t from qarar_topics.topics where id = p_topic_id and organization_id = v_org for update;
  if v_t.id is null then raise exception using errcode = 'P0002', message = 'الموضوع غير موجود.'; end if;
  if v_t.current_unit_id <> v_m.governance_unit_id then
    raise exception using errcode = '22023', message = 'الموضوع ليس في اختصاص هذا المجلس.'; end if;
  if exists (select 1 from qarar_meetings.agenda_items where meeting_id = v_m.id and topic_id = v_t.id) then
    raise exception using errcode = 'PT409', message = 'الموضوع مدرج في جدول الأعمال أصلاً.'; end if;
  if v_t.status <> 'approved' and not (v_t.topic_type_version_id is not null and v_t.status in ('new', 'under_review') and v_t.routing_status = 'routing_ready') then
    raise exception using errcode = '23514', message = 'الموضوع غير مؤهل للإدراج في جدول الأعمال بحالته الحالية.'; end if;
  if v_t.topic_type_version_id is not null then perform qarar_topics.assert_topic_requirements_ready(v_t.id, 'before_review'); end if;
  v_stage := case when exists (select 1 from qarar_meetings.meeting_opening_items
      where meeting_id = v_m.id and item_key = 'agenda_approval' and status = 'done')
    then 'during_meeting' else 'during_approval' end;
  select coalesce(max(agenda_order), 0) + 1 into v_order from qarar_meetings.agenda_items where meeting_id = v_m.id;
  insert into qarar_meetings.agenda_items(organization_id, meeting_id, topic_id, agenda_order, agenda_status, added_stage)
  values (v_org, v_m.id, v_t.id, v_order, 'pending', v_stage) returning id into v_item;
  update qarar_meetings.meetings set updated_at = clock_timestamp() where id = v_m.id;
  perform qarar_audit.append_audit_log(v_org, 'meetings.live_topic.add', 'agenda_items', v_item,
    jsonb_build_object('meeting_id', v_m.id, 'topic_id', v_t.id, 'topic_no', v_t.topic_no, 'added_stage', v_stage, 'kind', 'governed'));
  return jsonb_build_object('meeting_id', v_m.id, 'topic_id', v_t.id, 'agenda_item_id', v_item, 'added_stage', v_stage);
end $function$;

do $reg$
declare f record;
begin
  for f in select * from (values
    ('search_live_governed_topics', 'p_meeting_id uuid, p_query text, p_limit integer, p_offset integer', 'uuid,text,integer,integer', 'stable', '$1, $2, $3, $4'),
    ('add_live_governed_topic', 'p_meeting_id uuid, p_topic_id uuid', 'uuid,uuid', 'volatile', '$1, $2')) t(name, args, types, vol, call)
  loop
    execute format('alter function qarar_meetings.%I(%s) owner to qarar_meetings_executor', f.name, f.types);
    execute format('revoke all on function qarar_meetings.%I(%s) from public, anon, authenticated, service_role', f.name, f.types);
    execute format('grant execute on function qarar_meetings.%I(%s) to qarar_api_executor', f.name, f.types);
    insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'meetings', 'qarar_meetings', false from pg_proc p
    where p.pronamespace = 'qarar_meetings'::regnamespace and p.proname = f.name on conflict (function_oid) do nothing;
    execute format('create function api_v2.%I(%s) returns jsonb language sql %s security definer set search_path = pg_catalog as $b$ select qarar_meetings.%I(%s) $b$', f.name || '_v2', f.args, f.vol, f.name, f.call);
    execute format('alter function api_v2.%I(%s) owner to qarar_api_executor', f.name || '_v2', f.types);
    execute format('revoke all on function api_v2.%I(%s) from public, anon, service_role', f.name || '_v2', f.types);
    execute format('grant execute on function api_v2.%I(%s) to authenticated', f.name || '_v2', f.types);
    insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
    values ('v2', f.name || '_v2', 'qarar_meetings', f.name, f.args, 'meetings', 'authenticated');
  end loop;
end $reg$;

notify pgrst, 'reload schema';
commit;
