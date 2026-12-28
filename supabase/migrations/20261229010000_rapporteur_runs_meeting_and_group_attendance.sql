-- Owner decisions 28 December 2026. Impact map:
-- docs/engineering/impact/RAPPORTEUR_FULL_CONTROL_AND_GROUP_ATTENDANCE_20261228_AR.md
--  1. The council rapporteur runs the live meeting with the same authority as the chair, together with them:
--     no handover of the broadcast. Every action still records who did it.
--  2. The attendance of many members is saved, and the roster locked, in one atomic call; the chair and the
--     rapporteur may record their own attendance.
--  3. Editing the agenda no longer notifies the invitees; a new date, time or place and a cancellation still do.
--  4. The minutes name the chair in their opening line only, not again in the list of attendees.
-- What stays with the chair alone: deciding minutes return requests, approving minutes before all signatures,
-- sending the assignments after the minutes are approved, returning and correcting topics outside a session,
-- and the casting vote on a tie.
begin;

-- Edits one function in place and refuses to continue when its text is not the one this migration was written for.
create function pg_temp.edit_function(p_function regprocedure, p_old text, p_new text, p_times integer default 1)
returns void language plpgsql as $$
declare v_def text := pg_get_functiondef(p_function); v_found integer;
begin
  v_found := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  if v_found <> p_times then
    raise exception 'edit of % expected % occurrence(s) of [%], found %', p_function, p_times, p_old, v_found;
  end if;
  execute replace(v_def, p_old, p_new);
end $$;

-- 1. The rapporteur runs the meeting ------------------------------------------------------------------------------

insert into qarar_iam.role_permissions(organization_id, role_id, permission_id)
select r.organization_id, r.id, p.id
from qarar_iam.roles r
join qarar_iam.permissions p on p.organization_id = r.organization_id
where r.code = 'council_rapporteur'
  and p.code in ('agenda.manage', 'attendance.check_in', 'attendance.lock', 'attendance.manage', 'attendance.override',
    'attendance.read', 'attendance.verify', 'decisions.create', 'decisions.read', 'meetings.create', 'meetings.manage',
    'meetings.read', 'quorum.manage', 'quorum.read', 'voting.cast', 'voting.manage', 'voting.read')
on conflict (organization_id, role_id, permission_id) do nothing;

do $$
declare
  v_one text := 'array[''council_chair'']';
  v_two text := 'array[''council_chair'',''council_rapporteur'']';
begin
  perform pg_temp.edit_function('qarar_attendance.can_manage_live_meeting(uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_attendance.apply_quorum_failure(uuid,text,text,timestamptz)', v_one, v_two);
  perform pg_temp.edit_function('qarar_attendance.apply_quorum_failure(uuid,text,text,timestamptz)',
    'من اختصاص رئيس المجلس نفسه.', 'من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function('qarar_meetings.guard_quorum_continuation()', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.guard_quorum_continuation()', 'يتطلب رئيس المجلس وحضورًا', 'يتطلب رئيس المجلس أو مقرره وحضورًا');
  perform pg_temp.edit_function('qarar_attendance.get_meeting_session_start_timing_v2(uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_attendance.open_meeting_session(uuid,timestamptz,boolean)',
    'array[''council_chair'']) then ''council_chair''',
    'array[''council_chair'']) then ''council_chair''
      when qarar_iam.has_unit_role_code(v_m.governance_unit_id,array[''council_rapporteur'']) then ''council_rapporteur''');
  perform pg_temp.edit_function('qarar_attendance.open_meeting_session(uuid,timestamptz,boolean)',
    'when ''system_admin'' then ''مسؤول النظام''',
    'when ''system_admin'' then ''مسؤول النظام''
      when ''council_rapporteur'' then ''مقرر المجلس''');
  perform pg_temp.edit_function('qarar_attendance.open_meeting_session(uuid,timestamptz,boolean)',
    'تأكيد رئيس المجلس أو مسؤول النظام.', 'تأكيد رئيس المجلس أو مقرره أو مسؤول النظام.');
  perform pg_temp.edit_function('qarar_attendance.open_meeting_session(uuid,timestamptz,boolean)',
    'متاح لرئيس المجلس أو مسؤول النظام فقط.', 'متاح لرئيس المجلس أو مقرره أو مسؤول النظام فقط.');

  perform pg_temp.edit_function('qarar_attendance.get_meeting_session_detail(uuid)',
    'v_can_manage := v_is_admin or v_is_chair or (
    not v_is_rapporteur
    and qarar_iam.has_permission(''meetings.manage'', v_m.governance_unit_id)
  );',
    'v_can_manage := v_is_admin or v_is_chair or v_is_rapporteur
    or qarar_iam.has_permission(''meetings.manage'', v_m.governance_unit_id);');
  perform pg_temp.edit_function('qarar_attendance.get_meeting_session_detail(uuid)',
    'v_is_chair and qarar_iam.has_permission(''quorum.manage''', '(v_is_chair or v_is_rapporteur) and qarar_iam.has_permission(''quorum.manage''');

  perform pg_temp.edit_function('qarar_meetings.assignment_context(uuid)', v_one, v_two);
  perform pg_temp.edit_function((select oid from pg_proc where proname = 'confirm_meeting_assignment' and pronamespace = 'qarar_meetings'::regnamespace)::regprocedure, 'من اختصاص رئيس المجلس.', 'من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function((select oid from pg_proc where proname = 'propose_meeting_assignment' and pronamespace = 'qarar_meetings'::regnamespace)::regprocedure, 'من اختصاص رئيس المجلس، ويقترحه مقرر المجلس.', 'من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function((select oid from pg_proc where proname = 'assert_agenda_item_votable' and pronamespace = 'qarar_meetings'::regnamespace)::regprocedure, 'أحال رئيس المجلس هذا البند', 'أُحيل هذا البند');
  perform pg_temp.edit_function((select oid from pg_proc where proname = 'update_agenda_discussion' and pronamespace = 'qarar_meetings'::regnamespace)::regprocedure, 'يختار رئيس المجلس التأجيل', 'يختار رئيس المجلس أو مقرره التأجيل');
  perform pg_temp.edit_function((select oid from pg_proc where proname = 'record_agenda_item_decision' and pronamespace = 'qarar_decisions'::regnamespace)::regprocedure, 'يحدد رئيس المجلس أولاً', 'يحدد رئيس المجلس أو مقرره أولاً');
  perform pg_temp.edit_function('qarar_meetings.refer_agenda_item(uuid,uuid,text,timestamptz)', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.refer_agenda_item(uuid,uuid,text,timestamptz)', 'إحالة البند من اختصاص رئيس المجلس.', 'إحالة البند من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function('qarar_meetings.list_meeting_referrals(uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.list_meeting_referrals(uuid)', 'Only the chair refers, so only the chair needs the choices.', 'Only the chair and the rapporteur refer, so only they need the choices.');
  perform pg_temp.edit_function('qarar_meetings.set_agenda_item_planned_minutes(uuid,integer,integer)', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.set_agenda_item_planned_minutes(uuid,integer,integer)', 'من اختصاص رئيس المجلس.', 'من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function('qarar_meetings.create_direct_agenda_topic(uuid,text,text,text,boolean,uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.create_direct_agenda_topic(uuid,text,text,text,boolean,uuid)', 'متاحة لرئيس المجلس فقط.', 'متاحة لرئيس المجلس ومقرره فقط.');
  perform pg_temp.edit_function('qarar_meetings.get_meeting_detail_before_unit_status(uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.get_meeting_detail_before_direct_topics(uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_meetings.can_resume_postponed_meeting_v2(uuid)', v_one, v_two);

  perform pg_temp.edit_function('qarar_voting.close_voting_round_after_full_participation(uuid,text)', 'من اختصاص رئيس المجلس.', 'من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function('qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz)', v_one, v_two);
  perform pg_temp.edit_function('qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz)', 'The declaration is the chair''s own, in this council only', 'The declaration belongs to this council''s chair and rapporteur');
  perform pg_temp.edit_function('qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz)', 'من اختصاص رئيس هذا المجلس.', 'من اختصاص رئيس هذا المجلس ومقرره.');
  perform pg_temp.edit_function('qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz)', 'يلزم قرار الرئيس بالمتابعة', 'يلزم قرار الرئيس أو المقرر بالمتابعة');
  perform pg_temp.edit_function('qarar_voting.list_pending_rejected_vote_resolutions(uuid)', v_one, v_two);
  perform pg_temp.edit_function('qarar_voting.resolve_rejected_vote(uuid,text,text,uuid,integer)', v_one, v_two);
  perform pg_temp.edit_function('qarar_voting.resolve_rejected_vote(uuid,text,text,uuid,integer)', 'من اختصاص رئيس المجلس الحالي.', 'من اختصاص رئيس المجلس الحالي ومقرره.');
  perform pg_temp.edit_function('qarar_voting.resolve_rejected_vote(uuid,text,text,uuid,integer)', '''حسم الرئيس نتيجة التصويت بالرفض''',
    'case when qarar_iam.has_unit_role_code(v_meeting.governance_unit_id,array[''council_chair'']) then ''حسم الرئيس نتيجة التصويت بالرفض'' else ''حسم المقرر نتيجة التصويت بالرفض'' end');

  -- The record of an early close names the role of whoever closed it.
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', v_one, v_two);
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', 'v_item jsonb; v_self integer;', 'v_item jsonb; v_role text; v_self integer;');
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', 'من اختصاص رئيس المجلس.', 'من اختصاص رئيس المجلس ومقرره.');
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', '  if char_length(btrim(coalesce(p_reason, ''''))) < 10 then',
    '  v_role := case when qarar_iam.has_unit_role_code(v_unit, array[''council_chair'']) then ''رئيس المجلس'' else ''مقرر المجلس'' end;
  if char_length(btrim(coalesce(p_reason, ''''))) < 10 then');
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', '''حدّده رئيس المجلس عند', '''حدّده '' || v_role || '' عند');
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', '''أُغلق التصويت بقرار رئيس المجلس قبل', '''أُغلق التصويت بقرار '' || v_role || '' قبل');
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', 'صوت الرئيس عن العضو:', 'الصوت المحدد للعضو:');
  perform pg_temp.edit_function('qarar_voting.close_voting_round_by_chair(uuid,text,jsonb)', 'يحدد الرئيس الصوت لمن', 'يُحدَّد الصوت لمن');
end $$;

-- The chair and the rapporteur steer the broadcast together. controller_role now says who changed it last.
create or replace function qarar_meetings.assert_broadcast_controller(v_m qarar_meetings.meetings, b qarar_meetings.meeting_broadcasts)
returns void language plpgsql stable security definer set search_path = pg_catalog as $$
begin
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur']) then
    raise exception using errcode = '42501', message = 'التحكم في البث لرئيس المجلس ومقرره.';
  end if;
end $$;

create or replace function qarar_meetings.broadcast_view(v_m qarar_meetings.meetings, b qarar_meetings.meeting_broadcasts)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
begin
  return jsonb_build_object(
    'meeting_id', v_m.id,
    'active', v_m.status = 'in_progress',
    'controller_role', coalesce(b.controller_role, 'chair'),
    'agenda_item_id', b.agenda_item_id,
    'panel', coalesce(b.panel, 'instructions'),
    'attachment_id', b.attachment_id,
    'page', b.page,
    'revision', coalesce(b.revision, 0),
    'updated_at', b.updated_at,
    'viewer_controls', v_m.status = 'in_progress'
      and qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur']),
    -- Kept for screens opened before the update: nothing is handed over any more.
    'can_hand_over', false, 'can_take_back', false, 'can_return', false
  );
end $$;

do $$
declare
  v_set text := 'qarar_meetings.set_meeting_broadcast(uuid,uuid,text,integer)';
  v_document text := 'qarar_meetings.set_meeting_broadcast_document(uuid,uuid,integer,integer)';
  v_role text := 'controller_role = case when qarar_iam.has_unit_role_code(v_m.governance_unit_id, array[''council_chair'']) then ''chair'' else ''rapporteur'' end,
      revision = revision + 1';
begin
  -- Both leaders' screens follow the council to the next item by themselves; the second one to ask finds it already
  -- shown and gets it back, instead of a conflict.
  perform pg_temp.edit_function(v_set::regprocedure,
    'b qarar_meetings.meeting_broadcasts%rowtype := qarar_meetings.lock_broadcast(v_m, p_expected_revision);',
    'b qarar_meetings.meeting_broadcasts%rowtype;');
  perform pg_temp.edit_function(v_set::regprocedure,
    '  perform qarar_meetings.assert_broadcast_controller(v_m, b);',
    '  perform qarar_meetings.assert_broadcast_controller(v_m, b);
  select * into b from qarar_meetings.meeting_broadcasts
  where meeting_id = v_m.id and organization_id = v_m.organization_id for update;
  if v_m.status = ''in_progress'' and b.agenda_item_id = p_agenda_item_id and b.panel = p_panel then
    return qarar_meetings.broadcast_view(v_m, b);
  end if;
  b := qarar_meetings.lock_broadcast(v_m, p_expected_revision);');
  perform pg_temp.edit_function(v_set::regprocedure, 'revision = revision + 1', v_role);
  perform pg_temp.edit_function(v_document::regprocedure, 'revision = revision + 1', v_role, 2);
end $$;

-- 2. Attendance of many members in one call -------------------------------------------------------------------------

create function qarar_attendance.record_meeting_attendance(p_meeting_id uuid, p_entries jsonb, p_lock boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_a qarar_attendance.attendance_records%rowtype;
  v_entry record;
  v_leader boolean;
  v_saved integer := 0;
begin
  -- The roster is locked before the meeting, in the order a single verification takes them, so the two never deadlock.
  perform 1 from qarar_attendance.attendance_records
  where meeting_id = p_meeting_id and organization_id = qarar_iam.current_organization_id() order by id for update;
  select * into v_m from qarar_meetings.meetings
  where id = p_meeting_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  perform qarar_iam.assert_permission('attendance.verify', v_m.governance_unit_id);
  if coalesce(p_lock, false) then perform qarar_iam.assert_permission('attendance.lock', v_m.governance_unit_id); end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '23514', message = 'يُسجَّل الحضور أثناء انعقاد الجلسة فقط.';
  end if;
  if v_m.attendance_locked_at is not null then
    raise exception using errcode = 'PT409', message = 'ثُبّت سجل الحضور من شاشة أخرى، فلا يتغير بعد ذلك.';
  end if;
  if p_entries is null or jsonb_typeof(p_entries) <> 'array' or jsonb_array_length(p_entries) > 500 then
    raise exception using errcode = '22023', message = 'تعذرت قراءة قائمة الحضور. حدّث الصفحة ثم أعد المحاولة.';
  end if;
  v_leader := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur']);

  for v_entry in
    select e.attendance_record_id, e.status, e.expected_updated_at
    from jsonb_to_recordset(p_entries) e(attendance_record_id uuid, status text, expected_updated_at timestamptz)
    order by e.attendance_record_id
  loop
    if v_entry.status is null or v_entry.status not in ('present','absent','excused') then
      raise exception using errcode = '22023', message = 'حالة الحضور: حاضر أو معتذر أو غائب.';
    end if;
    select * into v_a from qarar_attendance.attendance_records
    where id = v_entry.attendance_record_id and meeting_id = v_m.id and organization_id = v_m.organization_id for update;
    if v_a.id is null then
      raise exception using errcode = 'P0002', message = 'أحد الأسماء ليس في سجل هذا الاجتماع. حدّث الصفحة ثم أعد المحاولة.';
    end if;
    if v_a.user_id = auth.uid() and not v_leader then
      raise exception using errcode = '42501', message = 'لا يعتمد العضو حضوره بنفسه؛ يعتمده رئيس المجلس أو مقرره.';
    end if;
    if v_entry.expected_updated_at is distinct from v_a.updated_at then
      raise exception using errcode = 'PT409', message = 'تغيّر سجل الحضور من شاشة أخرى، فحُدّثت القائمة. راجعها ثم احفظ مرة أخرى.';
    end if;
    -- Nothing to record twice when the server already holds this answer.
    continue when v_a.attendance_status = v_entry.status and v_a.verification_status in ('verified','rejected');
    perform qarar_attendance.verify_attendance(v_a.id, v_entry.status, 'سُجّل من قائمة التحضير', v_a.updated_at);
    v_saved := v_saved + 1;
  end loop;

  if coalesce(p_lock, false) then
    if exists (select 1 from qarar_attendance.attendance_records a where a.meeting_id = v_m.id
               and (a.attendance_status = 'pending' or a.verification_status not in ('verified','rejected'))) then
      raise exception using errcode = '23514', message = 'حدّد حالة كل عضو قبل تثبيت الحضور.';
    end if;
    perform qarar_attendance.lock_attendance_roster(v_m.id, (select updated_at from qarar_meetings.meetings where id = v_m.id));
  end if;
  return jsonb_build_object('meeting_id', v_m.id, 'saved_count', v_saved, 'attendance_locked', coalesce(p_lock, false));
end $$;

-- A leader of the council may record their own attendance even where the override permission was never granted.
do $$
begin
  perform pg_temp.edit_function('qarar_attendance.verify_attendance(uuid,text,text,timestamptz)',
    'if v_a.user_id=auth.uid() and not qarar_iam.has_permission(''attendance.override'',v_m.governance_unit_id) then',
    'if v_a.user_id=auth.uid() and not qarar_iam.has_permission(''attendance.override'',v_m.governance_unit_id)
  and not qarar_iam.has_unit_role_code(v_m.governance_unit_id,array[''council_chair'',''council_rapporteur'']) then');
end $$;

create function api_v2.record_meeting_attendance_v2(p_meeting_id uuid, p_entries jsonb, p_lock boolean default false)
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_attendance.record_meeting_attendance($1,$2,$3)$$;

do $$
begin
  execute format('alter function qarar_attendance.record_meeting_attendance(uuid,jsonb,boolean) owner to %I',
    (select pg_get_userbyid(proowner) from pg_proc where oid = 'qarar_attendance.verify_attendance(uuid,text,text,timestamptz)'::regprocedure));
end $$;
revoke all on function qarar_attendance.record_meeting_attendance(uuid,jsonb,boolean) from public, anon, authenticated, service_role;
grant execute on function qarar_attendance.record_meeting_attendance(uuid,jsonb,boolean) to qarar_api_executor;
alter function api_v2.record_meeting_attendance_v2(uuid,jsonb,boolean) owner to qarar_api_executor;
revoke all on function api_v2.record_meeting_attendance_v2(uuid,jsonb,boolean) from public, anon, service_role;
grant execute on function api_v2.record_meeting_attendance_v2(uuid,jsonb,boolean) to authenticated;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'attendance', 'qarar_attendance', false
from pg_proc p where p.oid = 'qarar_attendance.record_meeting_attendance(uuid,jsonb,boolean)'::regprocedure
on conflict (function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values ('v2','record_meeting_attendance_v2','qarar_attendance','record_meeting_attendance','p_meeting_id uuid, p_entries jsonb, p_lock boolean','attendance','authenticated')
on conflict (api_version,contract_name,identity_arguments) do nothing;

-- 3. Agenda edits stay silent ---------------------------------------------------------------------------------------

drop trigger meeting_agenda_change_notification_events on qarar_meetings.agenda_items;
delete from qarar_architecture.function_registry where function_oid = 'qarar_meetings.enqueue_agenda_change_notifications()'::regprocedure;
drop function qarar_meetings.enqueue_agenda_change_notifications();

-- 4. The chair is named once in the minutes --------------------------------------------------------------------------

do $$
declare v_fn regprocedure := 'qarar_minutes.generate_meeting_minutes_draft(uuid)'::regprocedure;
begin
  perform pg_temp.edit_function(v_fn, '  v_chair text;', '  v_chair text;
  v_chair_user uuid;');
  perform pg_temp.edit_function(v_fn, ''' – ''||r.name_ar,'' ''||r.name_ar)
  into v_chair
', ''' – ''||r.name_ar,'' ''||r.name_ar), u.id
  into v_chair, v_chair_user
');
  -- The opening line already names the chair who presided, so the table lists the other attendees.
  perform pg_temp.edit_function(v_fn, 'ar.attendance_status in (''present'',''late'',''remote'')',
    'ar.attendance_status in (''present'',''late'',''remote'') and ar.user_id is distinct from v_chair_user');
  perform pg_temp.edit_function(v_fn, 'case when u.is_system_admin then ''مسؤول النظام'' else ''رئيس المجلس'' end into v_confirmation_label',
    'case when u.is_system_admin then ''مسؤول النظام'' when qarar_minutes.attendee_rank(u.id,v_m.governance_unit_id,v_m.organization_id)=2 then ''مقرر المجلس'' else ''رئيس المجلس'' end into v_confirmation_label');
end $$;

notify pgrst,'reload schema';
commit;
