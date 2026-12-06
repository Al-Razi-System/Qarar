-- The live room reads the agenda structure (domains, opening items) with the same snapshot request.
begin;

create or replace function qarar_meetings.get_meeting_room_snapshot_v2(p_meeting_id uuid)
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
  v:=v||jsonb_build_object('assignments',v_part);
  -- The agenda structure (domains and opening items) is optional too: without it the agenda shows flat.
  begin v_part:=qarar_meetings.meeting_agenda_structure(p_meeting_id);
    exception when others then v_part:=null; v_failed:=v_failed||'structure'; end;
  return v||jsonb_build_object('structure',v_part,'failed_sections',to_jsonb(v_failed));
end;
$$;

commit;
