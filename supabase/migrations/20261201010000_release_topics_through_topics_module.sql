-- Approving the minutes failed with «permission denied for table topic_status_history» whenever a
-- meeting had a rejected item or an approved item bound for another council: the meetings function
-- updated the topic and wrote its history itself, and the meetings executor may not write that table.
-- The topic's status change and its history now belong to the topics module, called by meetings.
-- Impact map: docs/engineering/impact/RELEASE_TOPICS_AFTER_MINUTES_AR.md
begin;

create function qarar_topics.settle_listed_topic_after_minutes(
  p_organization_id uuid, p_topic_id uuid, p_to_status text, p_decision_id uuid, p_actor_user_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path=pg_catalog
as $$
begin
  if p_to_status not in ('approved','rejected') then
    raise exception using errcode='22023', message='حالة الموضوع بعد اعتماد المحضر غير صالحة.';
  end if;
  update qarar_topics.topics
     set status = p_to_status,
         routing_decision_id = case when p_to_status='approved' then coalesce(p_decision_id, routing_decision_id) else routing_decision_id end,
         updated_at = clock_timestamp()
   where id = p_topic_id and organization_id = p_organization_id and status = 'listed';
  if not found then return false; end if;
  insert into qarar_topics.topic_status_history(organization_id, topic_id, from_status, to_status, changed_by_user_id, change_reason)
  values (p_organization_id, p_topic_id, 'listed', p_to_status, p_actor_user_id, p_reason);
  return true;
end;
$$;
alter function qarar_topics.settle_listed_topic_after_minutes(uuid,uuid,text,uuid,uuid,text) owner to qarar_topics_executor;
revoke all on function qarar_topics.settle_listed_topic_after_minutes(uuid,uuid,text,uuid,uuid,text) from public,anon,authenticated,service_role;
grant usage on schema qarar_topics to qarar_meetings_executor;
grant execute on function qarar_topics.settle_listed_topic_after_minutes(uuid,uuid,text,uuid,uuid,text) to qarar_meetings_executor;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'topics','qarar_topics',false
from pg_proc p where p.oid='qarar_topics.settle_listed_topic_after_minutes(uuid,uuid,text,uuid,uuid,text)'::regprocedure
on conflict(function_oid) do nothing;
insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values('meetings','qarar_topics','settle_listed_topic_after_minutes',
  'p_organization_id uuid, p_topic_id uuid, p_to_status text, p_decision_id uuid, p_actor_user_id uuid, p_reason text',
  'Approving the minutes closes a rejected topic or releases an approved one; the topic history stays with topics')
on conflict do nothing;

create or replace function qarar_meetings.release_approved_agenda_topics_after_minutes(p_meeting_id uuid, p_actor_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_meeting qarar_meetings.meetings%rowtype;
  v_minutes qarar_minutes.meeting_minutes%rowtype;
  v_item record;
  v_released integer := 0;
  v_rejected integer := 0;
  v_skipped integer := 0;
  v_reason text;
begin
  select *
    into v_meeting
  from qarar_meetings.meetings
  where id = p_meeting_id
  for update;

  if v_meeting.id is null then
    raise exception 'الاجتماع غير موجود.' using errcode = 'P0002';
  end if;

  select *
    into v_minutes
  from qarar_minutes.meeting_minutes
  where meeting_id = v_meeting.id
    and organization_id = v_meeting.organization_id
    and status = 'approved'
  order by approved_at desc nulls last, updated_at desc
  limit 1;

  if v_minutes.id is null then
    return jsonb_build_object(
      'meeting_id', v_meeting.id,
      'released', 0,
      'rejected', 0,
      'skipped', 0,
      'reason', 'minutes_not_approved'
    );
  end if;

  for v_item in
    select
      ai.id as agenda_item_id,
      ai.agenda_order,
      ai.agenda_status,
      ai.voting_result,
      ai.topic_status_before_listing,
      t.id as topic_id,
      t.status as topic_status,
      t.current_unit_id,
      d.id as decision_id,
      d.decision_no,
      target_unit.name_ar as target_unit_name_ar
    from qarar_meetings.agenda_items ai
    join qarar_topics.topics t on t.id = ai.topic_id
    left join qarar_decisions.decisions d
      on d.organization_id = ai.organization_id
     and d.agenda_item_id = ai.id
    left join qarar_core.governance_units target_unit on target_unit.id = t.current_unit_id
    where ai.meeting_id = v_meeting.id
      and ai.organization_id = v_meeting.organization_id
    order by ai.agenda_order
  loop
    if exists (
      select 1
      from qarar_meetings.agenda_items next_ai
      join qarar_meetings.meetings next_m on next_m.id = next_ai.meeting_id
      where next_ai.topic_id = v_item.topic_id
        and next_ai.meeting_id <> v_meeting.id
        and next_m.status in (
          'draft',
          'scheduled',
          'ready_to_start',
          'in_progress',
          'waiting_for_minutes',
          'waiting_for_approval'
        )
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    if v_item.agenda_status = 'discussed'
       and v_item.voting_result = 'approved'
       and v_item.topic_status = 'listed'
       and v_item.current_unit_id is not null
       and v_item.current_unit_id is distinct from v_meeting.governance_unit_id then
      v_reason := 'إتاحة الموضوع للمجلس التالي بعد اعتماد محضر ' || coalesce(v_meeting.meeting_no, v_meeting.id::text);
      if v_item.decision_no is not null then
        v_reason := v_reason || ' وصدور القرار ' || v_item.decision_no;
      end if;

      if qarar_topics.settle_listed_topic_after_minutes(v_meeting.organization_id, v_item.topic_id, 'approved',
           v_item.decision_id, p_actor_user_id, v_reason) then
        v_released := v_released + 1;
      else
        v_skipped := v_skipped + 1;
      end if;
    elsif v_item.agenda_status = 'discussed'
          and v_item.voting_result = 'rejected'
          and v_item.topic_status = 'listed' then
      v_reason := 'إغلاق الموضوع بالرفض بعد اعتماد محضر ' || coalesce(v_meeting.meeting_no, v_meeting.id::text);

      if qarar_topics.settle_listed_topic_after_minutes(v_meeting.organization_id, v_item.topic_id, 'rejected',
           null, p_actor_user_id, v_reason) then
        v_rejected := v_rejected + 1;
      else
        v_skipped := v_skipped + 1;
      end if;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;

  if v_released > 0 or v_rejected > 0 then
    perform qarar_audit.append_audit_log(
      v_meeting.organization_id,
      'meeting.topics.release_after_minutes',
      'meetings',
      v_meeting.id,
      jsonb_build_object(
        'minute_id', v_minutes.id,
        'released', v_released,
        'rejected', v_rejected,
        'skipped', v_skipped
      )
    );
  end if;

  return jsonb_build_object(
    'meeting_id', v_meeting.id,
    'minute_id', v_minutes.id,
    'released', v_released,
    'rejected', v_rejected,
    'skipped', v_skipped
  );
end
$function$;

notify pgrst,'reload schema';
commit;
