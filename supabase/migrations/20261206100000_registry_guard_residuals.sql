-- Two residues of earlier migrations broke the architecture contract tests (14 #22, #25):
-- 1. renaming qarar_meetings.get_meeting_detail to *_before_invitation_visibility (20261130070000) carried the
--    topics executor's execute grant along with it; topics reaches the meeting detail only through the
--    registered wrapper, so the grant on the renamed implementation is revoked.
-- 2. the typed-submission preparation wrapper delegated to the draft saver without an explicit tenant guard.
begin;

revoke execute on function qarar_meetings.get_meeting_detail_before_invitation_visibility(uuid)
  from qarar_topics_executor;

create or replace function qarar_topics.prepare_typed_submission_v2(p_request_id uuid, p_input jsonb)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog' as $function$
declare draft jsonb;
begin
  if qarar_iam.current_organization_id() is null then
    raise exception using errcode='42501',message='ليس لديك صلاحية تنفيذ هذا الإجراء.';
  end if;
  draft:=qarar_topics.save_typed_submission_draft_v2(p_request_id,p_input);
  return jsonb_build_object('request_id',p_request_id,'result',draft->'result','files',draft->'files');
end $function$;

notify pgrst, 'reload schema';
commit;
