-- The minutes screen lets the council rapporteur edit the draft (get_meeting_minutes sets can_edit from
-- qarar_attendance.can_operate_live_meeting), but generate, save and submit required meetings.manage,
-- which the council_rapporteur role does not hold. The rapporteur saw an enabled action that the server
-- refused with «لا تملك الصلاحية المطلوبة». Owner decision (1 December 2026): the chair and the contextual
-- rapporteur both draft, save and submit the minutes. The three commands now use the same rule as the
-- screen. Every other check in them (status, version, decision-text lock) is unchanged.
-- Impact map: docs/engineering/impact/MINUTES_DRAFTED_BY_CHAIR_OR_RAPPORTEUR_AR.md
begin;

do $$
declare
  v_fn regprocedure;
  v_def text;
  v_old constant text := 'perform qarar_iam.assert_permission(''meetings.manage'',v_m.governance_unit_id);';
  v_new constant text := 'if not qarar_attendance.can_operate_live_meeting(v_m.id) then raise exception ''يُعدّ المحضر رئيس المجلس أو مقرره أو مدير الاجتماع.'' using errcode=''42501'', detail=''minutes.operate denied''; end if;';
begin
  foreach v_fn in array array[
    'qarar_minutes.generate_meeting_minutes_draft(uuid)'::regprocedure,
    'qarar_minutes.save_meeting_minutes_draft(uuid,text,timestamptz)'::regprocedure,
    'qarar_minutes.submit_meeting_minutes(uuid,text,timestamptz)'::regprocedure]
  loop
    v_def := pg_get_functiondef(v_fn);
    if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
      raise exception '% changed shape; review this migration', v_fn;
    end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end
$$;

insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values('minutes','qarar_attendance','can_operate_live_meeting','p_meeting_id uuid',
  'The minutes commands use the same chair/rapporteur/manager rule as the minutes screen')
on conflict do nothing;

notify pgrst,'reload schema';
commit;
