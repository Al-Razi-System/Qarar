-- The live room read ten contracts for one refresh (seven in parallel, then three one after another),
-- each through the web server, PostgREST and the database. One read-only contract now returns the same
-- sections, each one produced by the function that produced it before, as the same user.
-- Impact map: docs/engineering/impact/MEETING_ROOM_SNAPSHOT_20261206_AR.md
begin;

create function qarar_meetings.get_meeting_room_snapshot_v2(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare v jsonb; v_failed text[]:=array[]::text[]; v_part jsonb;
begin
  if auth.uid() is null then raise exception using errcode='42501',message='يلزم تسجيل الدخول.'; end if;
  -- The core sections fail together, with the original function's own error, as the parallel batch did.
  v:=jsonb_build_object(
    'session',qarar_attendance.get_meeting_session_detail(p_meeting_id),
    'detail',qarar_meetings.get_meeting_detail(p_meeting_id),
    'my_votes',qarar_voting.get_my_open_votes(p_meeting_id),
    'decisions',qarar_decisions.list_meeting_decisions(p_meeting_id),
    'rounds',qarar_voting.list_meeting_voting_rounds(p_meeting_id),
    'attachments',qarar_meetings.list_meeting_topic_attachments(p_meeting_id),
    'pending_rejections',qarar_voting.list_pending_rejected_vote_resolutions(p_meeting_id));
  -- Timers, referrals and assignments were optional: one failing leaves the others and the room working.
  begin v_part:=qarar_meetings.list_meeting_item_timers(p_meeting_id);
    exception when others then v_part:=null; v_failed:=v_failed||'timers'; end;
  v:=v||jsonb_build_object('timers',v_part);
  begin v_part:=qarar_meetings.list_meeting_referrals(p_meeting_id);
    exception when others then v_part:=null; v_failed:=v_failed||'referrals'; end;
  v:=v||jsonb_build_object('referrals',v_part);
  begin v_part:=qarar_meetings.list_meeting_assignments_with_batches(p_meeting_id);
    exception when others then v_part:=null; v_failed:=v_failed||'assignments'; end;
  return v||jsonb_build_object('assignments',v_part,'failed_sections',to_jsonb(v_failed));
end;
$$;

create function api_v2.get_meeting_room_snapshot_v2(p_meeting_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog
as $$select qarar_meetings.get_meeting_room_snapshot_v2($1)$$;

alter function qarar_meetings.get_meeting_room_snapshot_v2(uuid) owner to qarar_meetings_executor;
alter function api_v2.get_meeting_room_snapshot_v2(uuid) owner to qarar_api_executor;
revoke all on function qarar_meetings.get_meeting_room_snapshot_v2(uuid) from public,anon,authenticated,service_role;
revoke all on function api_v2.get_meeting_room_snapshot_v2(uuid) from public,anon,service_role;
grant execute on function qarar_meetings.get_meeting_room_snapshot_v2(uuid) to qarar_api_executor;
grant execute on function api_v2.get_meeting_room_snapshot_v2(uuid) to authenticated;

grant execute on function qarar_attendance.get_meeting_session_detail(uuid),
  qarar_voting.get_my_open_votes(uuid),qarar_voting.list_meeting_voting_rounds(uuid),
  qarar_voting.list_pending_rejected_vote_resolutions(uuid),qarar_decisions.list_meeting_decisions(uuid)
to qarar_meetings_executor;
insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values
('meetings','qarar_attendance','get_meeting_session_detail','p_meeting_id uuid','Read the live room in one round trip'),
('meetings','qarar_voting','get_my_open_votes','p_meeting_id uuid','Read the live room in one round trip'),
('meetings','qarar_voting','list_meeting_voting_rounds','p_meeting_id uuid','Read the live room in one round trip'),
('meetings','qarar_voting','list_pending_rejected_vote_resolutions','p_meeting_id uuid','Read the live room in one round trip'),
('meetings','qarar_decisions','list_meeting_decisions','p_meeting_id uuid','Read the live room in one round trip')
on conflict do nothing;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'meetings','qarar_meetings',false
from pg_proc p where p.oid='qarar_meetings.get_meeting_room_snapshot_v2(uuid)'::regprocedure
on conflict(function_oid) do update set function_name=excluded.function_name,identity_arguments=excluded.identity_arguments,
  module_code=excluded.module_code,owning_schema=excluded.owning_schema,is_rls_predicate=false;

insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values('v2','get_meeting_room_snapshot_v2','qarar_meetings','get_meeting_room_snapshot_v2','p_meeting_id uuid','meetings','authenticated')
on conflict(api_version,contract_name,identity_arguments) do update set implementation_schema=excluded.implementation_schema,
  implementation_name=excluded.implementation_name,module_code=excluded.module_code,audience=excluded.audience;

notify pgrst,'reload schema';
commit;
