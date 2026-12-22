-- Meeting assignments wait for the approved minutes, then the council chair sends them (owner's requirements 2 and 6,
-- 22 December 2026): «عدم إرسال التكاليف تلقائياً إلى المكلفين في نفس وقت المحضر حتى يتم اعتماد المحضر من رئيس المجلس»
-- and «بعد إكمال المحضر … يتم فتح إرسال تكاليف لجهات التنفيذ من قبل رئيس المجلس».
--
-- Before: confirming an assignment in the live session created its execution task at once, and the task's insert
-- trigger notified the assignee. Now confirming records the assignment as confirmed (status 'active') with no task
-- ("held"); qarar_meetings.release_meeting_assignments creates the tasks, and so the notices, only when the council
-- chair sends them after the minutes are approved. Assignments issued before this migration keep their tasks.
-- The transaction-local setting qarar.release_meeting_assignments is set only by the release function.
begin;

create or replace function qarar_meetings.issue_meeting_assignment(p_assignment_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog'
as $function$
declare
  a qarar_meetings.meeting_assignments%rowtype;
  v_topic uuid;
  v_task jsonb;
begin
  select * into a from qarar_meetings.meeting_assignments
  where id = p_assignment_id and organization_id = qarar_iam.current_organization_id();
  if coalesce(current_setting('qarar.release_meeting_assignments', true), '') <> 'on' then
    -- Confirmed in the session; its task and notice wait for the chair to send it after the minutes are approved.
    perform qarar_audit.append_audit_log(a.organization_id, 'meetings.assignment.held', 'meeting_assignments', a.id,
      jsonb_build_object('meeting_id', a.meeting_id, 'decision_id', a.decision_id));
    return jsonb_build_object('held', true);
  end if;
  select topic_id into v_topic from qarar_meetings.agenda_items
  where id = a.agenda_item_id and organization_id = a.organization_id;
  v_task := qarar_execution.create_meeting_action_item(a.id, a.decision_id, v_topic, a.title_ar, a.description,
    a.assigned_user_id, a.assigned_unit_id, a.due_date, a.follow_up_user_id, a.requires_evidence);
  update qarar_meetings.meeting_assignments
  set action_item_id = (v_task->>'id')::uuid, updated_at = clock_timestamp()
  where id = a.id and organization_id = a.organization_id;
  perform qarar_audit.append_audit_log(a.organization_id, 'meetings.assignment.issue', 'meeting_assignments', a.id,
    jsonb_build_object('meeting_id', a.meeting_id, 'decision_id', a.decision_id, 'action_item_id', v_task->>'id', 'action_no', v_task->>'action_no'));
  return v_task;
end;
$function$;

-- What the minutes page needs to offer the chair the send action, and why it is unavailable when it is.
create function qarar_meetings.assignment_release_state(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog
as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_held integer;
  v_sent integer;
  v_approved boolean;
  v_chair boolean;
begin
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  select count(*) filter (where action_item_id is null), count(*) filter (where action_item_id is not null)
  into v_held, v_sent
  from qarar_meetings.meeting_assignments where meeting_id = v_m.id and organization_id = v_m.organization_id and status = 'active';
  v_approved := exists (select 1 from qarar_minutes.meeting_minutes mm where mm.meeting_id = v_m.id and mm.status = 'approved');
  v_chair := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair']);
  return jsonb_build_object('meeting_id', v_m.id, 'held_count', v_held, 'sent_count', v_sent,
    'minutes_approved', v_approved, 'viewer_is_chair', v_chair,
    'can_release', v_chair and v_approved and v_held > 0,
    'blocked_reason', case
      when v_held = 0 then null
      when not v_approved then 'تُرسل التكاليف إلى جهات التنفيذ بعد اعتماد المحضر.'
      when not v_chair then 'إرسال التكاليف إلى جهات التنفيذ صلاحية رئيس المجلس.'
    end);
end;
$$;

create function qarar_meetings.release_meeting_assignments(p_meeting_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_assignment record;
  v_count integer := 0;
begin
  select * into v_m from qarar_meetings.meetings
  where id = p_meeting_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair']) then
    raise exception using errcode = '42501', message = 'إرسال التكاليف إلى جهات التنفيذ صلاحية رئيس المجلس.',
      detail = 'meetings.assignments.release denied';
  end if;
  if not exists (select 1 from qarar_minutes.meeting_minutes mm where mm.meeting_id = v_m.id and mm.status = 'approved') then
    raise exception using errcode = '23514', message = 'تُرسل التكاليف إلى جهات التنفيذ بعد اعتماد المحضر.';
  end if;
  perform set_config('qarar.release_meeting_assignments', 'on', true);
  for v_assignment in
    select id from qarar_meetings.meeting_assignments
    where meeting_id = v_m.id and organization_id = v_m.organization_id and status = 'active' and action_item_id is null
    order by created_at, id for update
  loop
    perform qarar_meetings.issue_meeting_assignment(v_assignment.id);
    v_count := v_count + 1;
  end loop;
  perform set_config('qarar.release_meeting_assignments', '', true);
  if v_count > 0 then
    perform qarar_audit.append_audit_log(v_m.organization_id, 'meetings.assignments.release', 'meetings', v_m.id,
      jsonb_build_object('meeting_no', v_m.meeting_no, 'released_count', v_count));
  end if;
  return qarar_meetings.assignment_release_state(v_m.id) || jsonb_build_object('released_count', v_count);
end;
$$;

create function api_v2.get_meeting_assignment_release_v2(p_meeting_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog
as $$select qarar_meetings.assignment_release_state($1)$$;
create function api_v2.release_meeting_assignments_v2(p_meeting_id uuid)
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_meetings.release_meeting_assignments($1)$$;

do $owners$
declare f text;
begin
  foreach f in array array['qarar_meetings.assignment_release_state(uuid)', 'qarar_meetings.release_meeting_assignments(uuid)'] loop
    execute format('alter function %s owner to qarar_meetings_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
    execute format('grant execute on function %s to qarar_api_executor', f);
  end loop;
  foreach f in array array['api_v2.get_meeting_assignment_release_v2(uuid)', 'api_v2.release_meeting_assignments_v2(uuid)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end
$owners$;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'meetings','qarar_meetings',false
from pg_proc p
where p.oid in ('qarar_meetings.assignment_release_state(uuid)'::regprocedure, 'qarar_meetings.release_meeting_assignments(uuid)'::regprocedure)
on conflict(function_oid) do nothing;

insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
  ('v2','get_meeting_assignment_release_v2','qarar_meetings','assignment_release_state','p_meeting_id uuid','meetings','authenticated'),
  ('v2','release_meeting_assignments_v2','qarar_meetings','release_meeting_assignments','p_meeting_id uuid','meetings','authenticated')
on conflict(api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
