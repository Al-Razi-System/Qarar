-- The academic title a user holds (د.، أ.م.د.…) is shown before the name wherever a meeting names a person: the live room, the
-- member card, votes, assignments, signatures, amendments and the WhatsApp messages. Until now only the minutes' text printed it.
-- One function in the iam module builds the name; the readers below keep their contracts, order and permissions and change only
-- the text of the name. Lists stay ordered by the plain name. Saved minutes text is not touched.
-- Impact map: docs/engineering/impact/ACADEMIC_TITLES_EVERYWHERE_20261228_AR.md
begin;

create function qarar_iam.titled_name(p_user uuid)
returns text language sql stable security definer set search_path = pg_catalog as $$
  select coalesce(nullif(btrim(t.label_ar), '') || ' ', '') || u.full_name_ar
  from qarar_iam.users u left join qarar_iam.academic_titles t on t.id = u.academic_title_id where u.id = p_user
$$;
alter function qarar_iam.titled_name(uuid) owner to qarar_iam_executor;
revoke all on function qarar_iam.titled_name(uuid) from public, anon, authenticated, service_role;
grant execute on function qarar_iam.titled_name(uuid) to qarar_attendance_executor, qarar_voting_executor, qarar_minutes_executor, qarar_meetings_executor, qarar_governance_executor;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
values ('qarar_iam.titled_name(uuid)'::regprocedure, 'titled_name', 'p_user uuid', 'iam', 'qarar_iam', false) on conflict (function_oid) do nothing;
insert into qarar_architecture.module_function_execute_allowlist(source_module, target_schema, function_name, identity_arguments, rationale)
select m, 'qarar_iam', 'titled_name', 'p_user uuid', 'Show the academic title before a person''s name'
from unnest(array['attendance', 'voting', 'minutes', 'meetings', 'governance']) m on conflict do nothing;

-- The minutes build the name from the same place, so their own read of the titles table is no longer needed.
create or replace function qarar_minutes.display_name(p_user uuid)
returns text language sql stable security definer set search_path = pg_catalog as $$ select qarar_iam.titled_name(p_user) $$;
revoke select on qarar_iam.academic_titles from qarar_minutes_executor;
delete from qarar_architecture.module_table_read_allowlist
 where source_module = 'minutes' and target_schema = 'qarar_iam' and table_name = 'academic_titles';

CREATE OR REPLACE FUNCTION qarar_attendance.get_meeting_session_detail(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_user_id uuid := auth.uid();
  v_full_name_ar text;
  v_mode text := 'member';
  v_is_roster_member boolean;
  v_is_admin boolean;
  v_is_chair boolean;
  v_is_rapporteur boolean;
  v_can_manage boolean;
  v_can_verify boolean;
  v_can_lock boolean;
  v_can_vote boolean;
  v_can_record boolean;
begin
  select * into v_m
  from qarar_meetings.meetings
  where id = p_meeting_id
    and organization_id = qarar_iam.current_organization_id();

  if v_m.id is null then
    raise exception 'meeting not found' using errcode = 'P0002';
  end if;

  if not qarar_iam.is_system_admin()
     and not qarar_iam.has_permission('attendance.read', v_m.governance_unit_id)
     and not qarar_iam.has_permission('attendance.manage', v_m.governance_unit_id) then
    raise exception 'permission denied: attendance.read' using errcode = '42501';
  end if;

  select qarar_iam.titled_name(u.id) into v_full_name_ar
  from qarar_iam.users u
  where u.id = v_user_id;

  v_is_admin := qarar_iam.is_system_admin();
  v_is_chair := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair']);
  v_is_rapporteur := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_rapporteur']);
  v_is_roster_member := exists (
    select 1 from qarar_attendance.attendance_records a
    where a.meeting_id = v_m.id and a.user_id = v_user_id
  );
  -- Chair/rapporteur are meeting assignments, not permission aliases. Both
  -- roles intentionally share several operating permissions, so deriving the
  -- display role from `meetings.manage` incorrectly promoted rapporteurs to
  -- chairs and hid their minute-taking controls.
  v_can_manage := v_is_admin or v_is_chair or (
    not v_is_rapporteur
    and qarar_iam.has_permission('meetings.manage', v_m.governance_unit_id)
  );
  v_can_verify := v_is_admin or qarar_iam.has_permission('attendance.verify', v_m.governance_unit_id);
  v_can_lock := v_is_admin or qarar_iam.has_permission('attendance.lock', v_m.governance_unit_id);
  v_can_vote := v_is_admin or qarar_iam.has_permission('voting.cast', v_m.governance_unit_id);
  v_can_record := v_can_manage or qarar_iam.has_permission('agenda.manage', v_m.governance_unit_id);
  -- Keep attendance independent from IAM's role catalogue. Capabilities are
  -- authoritative and also cover delegated operators correctly.
  v_mode := case
    when v_is_admin or v_is_chair then 'chair'
    when v_is_rapporteur then 'rapporteur'
    when v_can_manage then 'chair'
    when v_can_record or v_can_verify then 'rapporteur'
    else 'member'
  end;

  return jsonb_build_object(
    'viewer', jsonb_build_object(
      'user_id', v_user_id,
      'full_name_ar', coalesce(v_full_name_ar, ''),
      'mode', v_mode,
      'is_roster_member', v_is_roster_member,
      'can_manage_session', v_can_manage,
      'can_decide_quorum', v_is_chair and qarar_iam.has_permission('quorum.manage',v_m.governance_unit_id),
      'can_operate_attendance', v_can_verify or v_can_lock,
      'can_create_checkin', v_can_verify,
      'can_verify_attendance', v_can_verify,
      'can_lock_attendance', v_can_lock,
      'can_record_proceedings', v_can_record,
      'can_manage_voting', v_is_admin or qarar_iam.has_permission('voting.manage', v_m.governance_unit_id),
      'can_complete_session', v_can_manage,
      'can_self_check_in', v_is_roster_member and v_m.status = 'in_progress' and v_m.attendance_locked_at is null,
      'can_vote', v_is_roster_member and v_can_vote
    ),
    'meeting', jsonb_build_object(
      'id', v_m.id, 'meeting_no', v_m.meeting_no, 'title_ar', v_m.title_ar,
      'status', v_m.status, 'quorum_status', v_m.quorum_status, 'updated_at', v_m.updated_at,
      'quorum_continuation', v_m.quorum_continuation,
      'attendance_locked', v_m.attendance_locked_at is not null,
      'attendance_locked_at', v_m.attendance_locked_at,
      'attendance_locked_by_user_id', v_m.attendance_locked_by_user_id
    ),
    'attendance', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id, 'user_id', a.user_id, 'membership_id', a.membership_id,
        'full_name_ar', qarar_iam.titled_name(u.id), 'status', a.attendance_status,
        'verification_status', a.verification_status, 'check_in_method', a.check_in_method,
        'self_checked_in_at', a.self_checked_in_at, 'check_in_at', a.check_in_at,
        'check_out_at', a.check_out_at, 'remarks', a.remarks,
        'verified_by_user_id', a.verified_by_user_id, 'verified_at', a.verified_at,
        'verification_note', a.verification_note, 'updated_at', a.updated_at
      ) order by u.full_name_ar, a.id)
      from qarar_attendance.attendance_records a
      join qarar_iam.users u on u.id = a.user_id
      where a.meeting_id = v_m.id
    ), '[]'::jsonb),
    'my_attendance', (
      select jsonb_build_object(
        'id', a.id, 'user_id', a.user_id, 'membership_id', a.membership_id,
        'full_name_ar', qarar_iam.titled_name(u.id), 'status', a.attendance_status,
        'verification_status', a.verification_status, 'check_in_method', a.check_in_method,
        'self_checked_in_at', a.self_checked_in_at, 'check_in_at', a.check_in_at,
        'check_out_at', a.check_out_at, 'remarks', a.remarks, 'updated_at', a.updated_at
      )
      from qarar_attendance.attendance_records a
      join qarar_iam.users u on u.id = a.user_id
      where a.meeting_id = v_m.id and a.user_id = v_user_id
      limit 1
    ),
    'quorum', (
      select to_jsonb(q) - 'organization_id'
      from qarar_attendance.quorum_snapshots q
      where q.meeting_id = v_m.id
      order by q.calculated_at desc, q.id desc limit 1
    ),
    'checkin_session', case when v_can_verify or v_can_lock then (
      select jsonb_build_object(
        'id', s.id,
        'status', case when s.status = 'active' and s.expires_at <= clock_timestamp() then 'expired' else s.status end,
        'starts_at', s.starts_at, 'expires_at', s.expires_at,
        'created_by_user_id', s.created_by_user_id, 'created_at', s.created_at
      )
      from qarar_attendance.meeting_checkin_sessions s
      where s.meeting_id = v_m.id
      order by s.created_at desc, s.id desc limit 1
    ) else null end,
    'open_voting_rounds', coalesce((
      select jsonb_agg(to_jsonb(vr) - 'organization_id' order by vr.opened_at)
      from qarar_voting.voting_rounds vr
      where vr.meeting_id = v_m.id and vr.status = 'open'
    ), '[]'::jsonb)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_attendance.list_meeting_member_profiles(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype := qarar_attendance.meeting_for_member_profiles(p_meeting_id);
  v_mobile_visible boolean := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair', 'council_rapporteur']);
begin
  return jsonb_build_object(
    'mobile_visible', v_mobile_visible,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', u.id,
        'attendance_record_id', a.id,
        'full_name_ar', qarar_iam.titled_name(u.id),
        'job_title', u.job_title,
        'email', u.email,
        'mobile', case when v_mobile_visible then u.mobile end,
        'home_unit_name_ar', home.name_ar,
        'council_role_code', role.code,
        'council_role_name_ar', role.name_ar,
        'membership_title', role.membership_title,
        'membership_start_date', role.start_date,
        'attendance_status', a.attendance_status,
        'verification_status', a.verification_status,
        'has_avatar', coalesce(av.content is not null, false),
        'avatar_revision', coalesce(av.revision, 0)
      ) order by u.full_name_ar, u.id)
      from qarar_attendance.attendance_records a
      join qarar_iam.users u on u.id = a.user_id and u.organization_id = a.organization_id
      left join qarar_iam.user_submission_profiles_v2 sp
        on sp.user_id = u.id and sp.organization_id = u.organization_id
      left join qarar_core.governance_units home
        on home.id = sp.home_unit_id and home.organization_id = sp.organization_id
      left join qarar_iam.user_avatars_v2 av
        on av.user_id = u.id and av.organization_id = u.organization_id
      -- The member's active role in this council; the chair and the
      -- rapporteur come first when one person holds several roles.
      left join lateral (
        select r.code, r.name_ar, ms.membership_title, ms.start_date
        from qarar_iam.memberships ms
        join qarar_iam.roles r on r.id = ms.role_id and r.organization_id = ms.organization_id
        where ms.user_id = u.id
          and ms.organization_id = v_m.organization_id
          and ms.governance_unit_id = v_m.governance_unit_id
          and ms.membership_status = 'active'
          and r.is_active
          and (ms.end_date is null or ms.end_date >= current_date)
        order by case r.code when 'council_chair' then 0 when 'council_rapporteur' then 1 else 2 end,
          ms.start_date, ms.id
        limit 1
      ) role on true
      where a.meeting_id = v_m.id
        and a.organization_id = v_m.organization_id
    ), '[]'::jsonb)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_voting.close_voting_round_by_chair(p_voting_round_id uuid, p_reason text, p_assignments jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid();
  v_r qarar_voting.voting_rounds%rowtype; v_unit uuid; v_topic uuid; v_missing jsonb; v_value text;
  v_item jsonb; v_self integer; v_result jsonb; v_m record;
begin
  if v_org is null or v_actor is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول.'; end if;
  select * into v_r from qarar_voting.voting_rounds where id = p_voting_round_id and organization_id = v_org for update;
  if v_r.id is null then raise exception using errcode='P0002', message='جولة التصويت غير موجودة.'; end if;
  select m.governance_unit_id into v_unit from qarar_meetings.meetings m where m.id = v_r.meeting_id and m.organization_id = v_org;
  if not qarar_iam.has_unit_role_code(v_unit, array['council_chair']) then
    raise exception using errcode='42501', message='إغلاق التصويت قبل اكتمال الأصوات من اختصاص رئيس المجلس.';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception using errcode='22023', message='اكتب سبب إغلاق التصويت قبل اكتمال الأصوات في عشرة أحرف على الأقل.';
  end if;
  if v_r.status <> 'open' then raise exception using errcode='55000', message='جولة التصويت ليست مفتوحة.'; end if;
  if p_assignments is null or jsonb_typeof(p_assignments) <> 'array' then
    raise exception using errcode='22023', message='تعذر قراءة أصوات من لم يصوّت.';
  end if;

  -- Who has not voted, and what the chair set for each (none when not given).
  select coalesce(jsonb_agg(jsonb_build_object('user_id', e.user_id, 'membership_id', e.membership_id,
           'full_name_ar', qarar_iam.titled_name(u.id), 'assigned', 'none') order by u.full_name_ar), '[]'::jsonb)
    into v_missing
  from qarar_voting.voting_eligible_members e join qarar_iam.users u on u.id = e.user_id
  where e.voting_round_id = v_r.id
    and not exists (select 1 from qarar_voting.votes v where v.voting_round_id = v_r.id and v.user_id = e.user_id);
  if jsonb_array_length(v_missing) = 0 then
    raise exception using errcode='55000', message='صوّت جميع الأعضاء؛ أغلق التصويت بالطريقة المعتادة.';
  end if;
  for v_item in select * from jsonb_array_elements(p_assignments) loop
    v_value := v_item->>'vote';
    if v_value is null or v_value not in ('approve','reject','abstain','none') then
      raise exception using errcode='22023', message='صوت الرئيس عن العضو: موافق أو غير موافق أو ممتنع أو لم يصوّت.';
    end if;
    if not exists (select 1 from jsonb_array_elements(v_missing) m where m->>'user_id' = v_item->>'user_id') then
      raise exception using errcode='22023', message='يحدد الرئيس الصوت لمن لم يصوّت من الأعضاء المؤهلين فقط.';
    end if;
  end loop;
  select coalesce(jsonb_agg(m || jsonb_build_object('assigned', coalesce((select a->>'vote' from jsonb_array_elements(p_assignments) a
           where a->>'user_id' = m->>'user_id' limit 1), 'none'))), '[]'::jsonb)
    into v_missing from jsonb_array_elements(v_missing) m;

  select count(*)::integer into v_self from qarar_voting.votes where voting_round_id = v_r.id;
  select topic_id into v_topic from qarar_meetings.agenda_items where id = v_r.agenda_item_id;
  for v_m in select m from jsonb_array_elements(v_missing) m where m->>'assigned' <> 'none' loop
    insert into qarar_voting.votes(organization_id, meeting_id, topic_id, user_id, membership_id, vote_value, voting_round_id,
      cast_by, assigned_by_user_id, vote_note)
    values (v_org, v_r.meeting_id, v_topic, (v_m.m->>'user_id')::uuid, (v_m.m->>'membership_id')::uuid, v_m.m->>'assigned', v_r.id,
      'chair', v_actor, 'حدّده رئيس المجلس عند إغلاق التصويت قبل اكتمال الأصوات');
  end loop;

  v_result := qarar_voting.close_voting_round_after_full_participation(v_r.id,
    'أُغلق التصويت بقرار رئيس المجلس قبل اكتمال الأصوات: ' || btrim(p_reason));
  insert into qarar_voting.chair_vote_closures(organization_id, voting_round_id, meeting_id, governance_unit_id, agenda_item_id,
    topic_id, closed_by_user_id, reason, eligible_count, self_cast_count, missing, result)
  values (v_org, v_r.id, v_r.meeting_id, v_unit, v_r.agenda_item_id, v_topic, v_actor, btrim(p_reason),
    (select count(*) from qarar_voting.voting_eligible_members where voting_round_id = v_r.id), v_self,
    (select jsonb_agg(m - 'membership_id') from jsonb_array_elements(v_missing) m), v_result->>'result');
  perform qarar_audit.append_audit_log(v_org, 'voting.chair_closed_early', 'voting_rounds', v_r.id,
    jsonb_build_object('reason', btrim(p_reason), 'self_cast_count', v_self, 'missing', v_missing, 'result', v_result->>'result'));
  return v_result || jsonb_build_object('closed_by_chair', true, 'missing_count', jsonb_array_length(v_missing));
end $function$
;

CREATE OR REPLACE FUNCTION qarar_voting.get_voting_round_detail(p_voting_round_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_r qarar_voting.voting_rounds%rowtype;v_unit uuid;v_manage boolean;
begin
 select * into v_r from qarar_voting.voting_rounds where id=p_voting_round_id
 and organization_id=qarar_iam.current_organization_id();
 if v_r.id is null then raise exception 'voting round not found' using errcode='P0002'; end if;
 select governance_unit_id into v_unit from qarar_meetings.meetings where id=v_r.meeting_id;
 v_manage:=qarar_iam.is_system_admin() or qarar_iam.has_permission('voting.manage',v_unit);
 if not v_manage and not exists(select 1 from qarar_voting.voting_eligible_members
  where voting_round_id=v_r.id and user_id=auth.uid())
 then raise exception 'permission denied: voting.read' using errcode='42501'; end if;
 return to_jsonb(v_r)-'organization_id'||jsonb_build_object(
  'has_voted',exists(select 1 from qarar_voting.votes where voting_round_id=v_r.id and user_id=auth.uid()),
  'my_vote',(select vote_value from qarar_voting.votes where voting_round_id=v_r.id and user_id=auth.uid()),
  'eligible_members',case when v_manage then coalesce((select jsonb_agg(jsonb_build_object(
   'user_id',e.user_id,'membership_id',e.membership_id,'full_name_ar',qarar_iam.titled_name(u.id),
   'has_voted',v.id is not null,'voted_at',v.voted_at) order by u.full_name_ar,e.user_id)
   from qarar_voting.voting_eligible_members e join qarar_iam.users u on u.id=e.user_id
   left join qarar_voting.votes v on v.voting_round_id=e.voting_round_id and v.user_id=e.user_id
   where e.voting_round_id=v_r.id),'[]'::jsonb) else null end,
  'votes',case when v_manage then coalesce((select jsonb_agg(jsonb_build_object(
   'user_id',v.user_id,'full_name_ar',qarar_iam.titled_name(u.id),'vote_value',v.vote_value,
   'vote_note',v.vote_note,'voted_at',v.voted_at) order by v.voted_at)
   from qarar_voting.votes v join qarar_iam.users u on u.id=v.user_id where v.voting_round_id=v_r.id),'[]'::jsonb)
   else null end);
end $function$
;

CREATE OR REPLACE FUNCTION qarar_voting.list_chair_vote_closures(p_governance_unit_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare v_org uuid := qarar_iam.current_organization_id(); v_items jsonb;
begin
  if v_org is null or auth.uid() is null or not (qarar_iam.is_system_admin()
     or qarar_iam.has_unit_role_code(p_governance_unit_id, array['council_chair','council_rapporteur'])) then
    raise exception using errcode='42501', message='سجل إغلاق التصويت من اختصاص رئيس المجلس ومقرره.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'closed_at', c.created_at, 'reason', c.reason,
      'meeting_id', c.meeting_id, 'meeting_no', m.meeting_no, 'meeting_title', m.title_ar,
      'topic_title', t.title_ar, 'agenda_order', a.agenda_order, 'result', c.result,
      'eligible_count', c.eligible_count, 'self_cast_count', c.self_cast_count, 'missing', c.missing,
      'closed_by_name_ar', qarar_iam.titled_name(u.id)) order by c.created_at desc), '[]'::jsonb)
    into v_items
  from qarar_voting.chair_vote_closures c
  join qarar_meetings.meetings m on m.id = c.meeting_id
  join qarar_meetings.agenda_items a on a.id = c.agenda_item_id
  left join qarar_topics.topics t on t.id = c.topic_id
  join qarar_iam.users u on u.id = c.closed_by_user_id
  where c.organization_id = v_org and c.governance_unit_id = p_governance_unit_id;
  return jsonb_build_object('count', jsonb_array_length(v_items), 'items', v_items);
end $function$
;

CREATE OR REPLACE FUNCTION qarar_voting.list_meeting_voting_rounds(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', vr.id,
    'agenda_item_id', vr.agenda_item_id,
    'status', vr.status,
    'result', vr.result,
    'eligible_voter_count', vr.eligible_voter_count,
    -- Never expose option totals while a round is open.
    'approve_count', case when vr.status = 'closed' then vr.approve_count else null end,
    'reject_count', case when vr.status = 'closed' then vr.reject_count else null end,
    'abstain_count', case when vr.status = 'closed' then vr.abstain_count else null end,
    'votes_cast_count', case
      when vr.resolution_method = 'chair_unanimous' then null
      when vr.status = 'open' and permission.can_follow then participation.votes_cast_count
      when vr.status = 'closed' then coalesce(vr.approve_count, 0) + coalesce(vr.reject_count, 0) + coalesce(vr.abstain_count, 0)
      else null
    end,
    'participation', case
      when vr.status = 'open' and permission.can_follow then participation.people
      else '[]'::jsonb
    end,
    -- A consensus the chair declared has no member counts: the names and reason stand in for them.
    'resolution_method', vr.resolution_method,
    'unanimity_reason', vr.unanimity_reason,
    'unanimity_declared_at', vr.unanimity_declared_at,
    'unanimity_present_count', vr.unanimity_present_count,
    'unanimity_declared_by_name_ar', (select qarar_iam.titled_name(u.id) from qarar_iam.users u where u.id = vr.unanimity_declared_by_user_id and u.organization_id = vr.organization_id),
    'tie_break_applied', vr.tie_break_applied,
    'chair_vote', vr.chair_vote,
    'closed_at', vr.closed_at
  ) order by vr.opened_at), '[]'::jsonb)
  from qarar_voting.voting_rounds vr
  join qarar_meetings.meetings meeting on meeting.id = vr.meeting_id
  cross join lateral (
    select qarar_iam.is_system_admin()
      or qarar_iam.has_permission('voting.manage', meeting.governance_unit_id)
      or qarar_iam.has_permission('agenda.manage', meeting.governance_unit_id)
      -- A member snapshotted as eligible for this round follows its participation.
      or exists (
        select 1
        from qarar_voting.voting_eligible_members own_seat
        where own_seat.voting_round_id = vr.id
          and own_seat.organization_id = vr.organization_id
          and own_seat.user_id = auth.uid()
      )
      as can_follow
  ) permission
  cross join lateral (
    select
      count(vote.user_id)::integer as votes_cast_count,
      coalesce(jsonb_agg(jsonb_build_object(
        'user_id', eligible.user_id,
        'full_name_ar', qarar_iam.titled_name(app_user.id),
        'has_voted', vote.user_id is not null
      ) order by (vote.user_id is not null) desc, app_user.full_name_ar), '[]'::jsonb) as people
    from qarar_voting.voting_eligible_members eligible
    join qarar_iam.users app_user on app_user.id = eligible.user_id
    left join qarar_voting.votes vote
      on vote.voting_round_id = eligible.voting_round_id
     and vote.user_id = eligible.user_id
    where eligible.voting_round_id = vr.id
  ) participation
  where vr.meeting_id = p_meeting_id
    and vr.organization_id = qarar_iam.current_organization_id()
    and (
      qarar_iam.is_system_admin()
      or qarar_iam.has_permission('voting.read', meeting.governance_unit_id)
      or qarar_iam.has_permission('voting.manage', meeting.governance_unit_id)
    );
$function$
;

CREATE OR REPLACE FUNCTION qarar_minutes.get_meeting_minutes(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_can_view boolean;
  v_can_edit boolean;
  v_is_chair boolean;
  v_is_leader boolean;
  v_decisions jsonb;
begin
  select * into v_m from qarar_meetings.meetings
  where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception 'الاجتماع غير موجود.' using errcode = 'P0002'; end if;

  v_can_edit := qarar_attendance.can_operate_live_meeting(v_m.id);
  v_is_chair := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair']);
  v_is_leader := qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur']);
  v_can_view := v_can_edit or v_is_leader or qarar_iam.is_system_admin()
    or exists (select 1 from qarar_attendance.attendance_records a where a.meeting_id = v_m.id and a.user_id = auth.uid());
  if not v_can_view then raise exception 'المحضر متاح لأعضاء الاجتماع فقط.' using errcode = '42501'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', d.id, 'decision_no', d.decision_no, 'agenda_item_id', d.agenda_item_id, 'decision_text', d.decision_text,
    -- The version token the decision text edit needs, so the minutes screen can adopt the minutes wording.
    'updated_at', d.updated_at
  ) order by d.created_at), '[]'::jsonb) into v_decisions
  from qarar_decisions.decisions d
  where d.meeting_id = v_m.id and d.organization_id = v_m.organization_id;

  return coalesce((
    select to_jsonb(mm) - 'organization_id' || jsonb_build_object(
      'viewer_can_edit', v_can_edit,
      'viewer_can_decide_returns', v_is_chair,
      'viewer_can_withdraw', v_is_leader and mm.status = 'ready_for_approval',
      -- The chair and the rapporteur may reword a decision while the minutes are prepared, as update_meeting_decision_text allows.
      'viewer_can_edit_decisions', v_is_leader and v_m.status in ('in_progress', 'waiting_for_minutes'),
      -- What the chair's approval before all signatures needs and what is met, so the screen can say why it is unavailable.
      'early_approval', case when mm.status = 'ready_for_approval'
        then qarar_minutes.early_approval_state(mm.id) || jsonb_build_object('is_chair', v_is_chair) end,
      'chair_approved_by_name_ar', (select qarar_iam.titled_name(cu.id) from qarar_iam.users cu where cu.id = mm.chair_approved_by_user_id),
      'withdrawn_versions', (select count(*) from qarar_minutes.minute_versions v where v.minute_id = mm.id),
      -- Every signer sees that a return is under the chair's review, not whose or why.
      'pending_return_requests', (select count(*) from qarar_minutes.minute_return_requests rr where rr.minute_id = mm.id and rr.status = 'pending'),
      'decisions', v_decisions,
      'approvals', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', ma.id,
          'user_id', ma.user_id,
          'name_ar', qarar_iam.titled_name(u.id),
          'approval_status', ma.approval_status,
          'notes', ma.notes,
          'resolved_at', ma.resolved_at,
          'updated_at', ma.updated_at,
          'signed_at', ma.signed_at,
          'has_signature', ma.signature_hash is not null,
          'signature_strokes', case when mm.status = 'approved' and ma.approval_status = 'approved' then ma.signature_strokes else null end,
          'can_respond', ma.user_id = auth.uid() and ma.approval_status = 'pending',
          'is_mine', ma.user_id = auth.uid(),
          'can_request_return', ma.user_id = auth.uid() and mm.status = 'ready_for_approval' and not v_is_leader
            and not exists (select 1 from qarar_minutes.minute_return_requests rr
                            where rr.minute_id = mm.id and rr.requested_by_user_id = auth.uid() and rr.status = 'pending')
        ) order by u.full_name_ar, ma.created_at)
        from qarar_minutes.minute_approvals ma
        join qarar_iam.users u on u.id = ma.user_id
        where ma.minute_id = mm.id
      ), '[]'::jsonb),
      'return_requests', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', rr.id,
          'requested_by_user_id', rr.requested_by_user_id,
          'requested_by_name_ar', qarar_iam.titled_name(ru.id),
          'reason', rr.reason,
          'status', rr.status,
          'decision_note', rr.decision_note,
          'decided_by_name_ar', qarar_iam.titled_name(du.id),
          'decided_at', rr.decided_at,
          'created_at', rr.created_at,
          'updated_at', rr.updated_at,
          'is_mine', rr.requested_by_user_id = auth.uid(),
          'can_decide', v_is_chair and rr.status = 'pending' and mm.status = 'ready_for_approval',
          'can_cancel', rr.requested_by_user_id = auth.uid() and rr.status = 'pending'
        ) order by rr.created_at desc)
        from qarar_minutes.minute_return_requests rr
        join qarar_iam.users ru on ru.id = rr.requested_by_user_id
        left join qarar_iam.users du on du.id = rr.decided_by_user_id
        where rr.minute_id = mm.id
          and (v_is_leader or v_can_edit or rr.requested_by_user_id = auth.uid())
      ), '[]'::jsonb)
    )
    from qarar_minutes.meeting_minutes mm
    where mm.meeting_id = v_m.id
  ), jsonb_build_object(
    'meeting_id', v_m.id, 'status', 'draft', 'viewer_can_edit', v_can_edit,
    'viewer_can_decide_returns', v_is_chair, 'viewer_can_withdraw', false, 'withdrawn_versions', 0, 'pending_return_requests', 0,
    'decisions', v_decisions, 'approvals', '[]'::jsonb, 'return_requests', '[]'::jsonb
  ));
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_minutes.get_minutes_amendments(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_m qarar_meetings.meetings%rowtype; v_min qarar_minutes.meeting_minutes%rowtype; v_role text;
begin
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = v_org;
  if v_m.id is null then raise exception using errcode='P0002', message='الاجتماع غير موجود.'; end if;
  -- The same readers as the minutes themselves (get_meeting_minutes).
  if not (qarar_attendance.can_operate_live_meeting(v_m.id) or qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur'])
          or qarar_iam.is_system_admin() or exists (select 1 from qarar_attendance.attendance_records a where a.meeting_id = v_m.id and a.user_id = auth.uid())) then
    raise exception using errcode='42501', message='المحضر متاح لأعضاء الاجتماع فقط.';
  end if;
  select * into v_min from qarar_minutes.meeting_minutes where meeting_id = v_m.id and organization_id = v_org;
  v_role := qarar_minutes.minutes_amendment_role(v_m.governance_unit_id);
  return jsonb_build_object(
    'viewer_role', v_role,
    'viewer_can_amend', v_role is not null and v_min.status = 'approved' and v_m.status in ('closed','archived'),
    'open', case when v_role is not null then (
      select jsonb_build_object('id', a.id, 'amendment_no', a.amendment_no, 'kind', a.amendment_kind, 'reason', a.reason,
        'status', a.status, 'content', a.content_after, 'content_before', a.content_before, 'updated_at', a.updated_at,
        'chair_name_ar', qarar_iam.titled_name(cu.id), 'chair_signed_at', a.chair_signed_at,
        'rapporteur_name_ar', qarar_iam.titled_name(ru.id), 'rapporteur_signed_at', a.rapporteur_signed_at,
        'viewer_signed', auth.uid() in (a.chair_user_id, a.rapporteur_user_id),
        'viewer_slot_taken', (v_role = 'chair' and a.chair_signed_at is not null) or (v_role = 'rapporteur' and a.rapporteur_signed_at is not null))
      from qarar_minutes.minute_amendments a
      left join qarar_iam.users cu on cu.id = a.chair_user_id left join qarar_iam.users ru on ru.id = a.rapporteur_user_id
      where a.minute_id = v_min.id and a.status in ('draft','awaiting_signatures')) end,
    'applied', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'amendment_no', a.amendment_no, 'kind', a.amendment_kind, 'reason', a.reason,
        'applied_at', a.applied_at, 'chair_name_ar', qarar_iam.titled_name(cu.id), 'chair_signed_at', a.chair_signed_at,
        'chair_signature_strokes', a.chair_signature_strokes, 'rapporteur_name_ar', qarar_iam.titled_name(ru.id),
        'rapporteur_signed_at', a.rapporteur_signed_at, 'rapporteur_signature_strokes', a.rapporteur_signature_strokes,
        'content_after_hash', a.content_after_hash) order by a.amendment_no)
      from qarar_minutes.minute_amendments a
      join qarar_iam.users cu on cu.id = a.chair_user_id join qarar_iam.users ru on ru.id = a.rapporteur_user_id
      where a.minute_id = v_min.id and a.status = 'applied'), '[]'::jsonb));
end $function$
;

CREATE OR REPLACE FUNCTION qarar_meetings.get_completed_meeting_record(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_meeting qarar_meetings.meetings%rowtype;
  v_result jsonb;
begin
  select * into v_meeting
  from qarar_meetings.meetings
  where id = p_meeting_id and organization_id = v_org;

  if not found then
    raise exception 'meeting_not_found' using errcode = 'P0002';
  end if;

  if not (
    qarar_iam.is_system_admin()
    or v_meeting.created_by_user_id = auth.uid()
    or qarar_iam.has_permission('meetings.read', v_meeting.governance_unit_id)
    or qarar_iam.has_permission('meetings.manage', v_meeting.governance_unit_id)
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if v_meeting.status not in ('closed', 'archived') then
    raise exception 'meeting_not_completed' using errcode = '22023';
  end if;

  select jsonb_build_object(
    'meeting_id', v_meeting.id,
    'status', v_meeting.status,
    'quorum', coalesce((
      select to_jsonb(q) - 'organization_id'
      from qarar_attendance.quorum_snapshots q
      where q.organization_id = v_org and q.meeting_id = v_meeting.id
      order by q.calculated_at desc limit 1
    ), '{}'::jsonb),
    'attendance', jsonb_build_object(
      'eligible_count', (select count(*) from qarar_attendance.attendance_records a where a.organization_id = v_org and a.meeting_id = v_meeting.id),
      'present_count', (select count(*) from qarar_attendance.attendance_records a where a.organization_id = v_org and a.meeting_id = v_meeting.id and a.attendance_status in ('present', 'late')),
      'absent_count', (select count(*) from qarar_attendance.attendance_records a where a.organization_id = v_org and a.meeting_id = v_meeting.id and a.attendance_status = 'absent'),
      'excused_count', (select count(*) from qarar_attendance.attendance_records a where a.organization_id = v_org and a.meeting_id = v_meeting.id and a.attendance_status = 'excused'),
      'records', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', a.id, 'user_id', a.user_id, 'full_name_ar', coalesce(qarar_iam.titled_name(u.id), u.full_name_en, '—'),
          'status', a.attendance_status, 'verification_status', a.verification_status,
          'check_in_method', a.check_in_method, 'check_in_at', a.check_in_at, 'verified_at', a.verified_at
        ) order by coalesce(u.full_name_ar, u.full_name_en, ''))
        from qarar_attendance.attendance_records a
        left join qarar_iam.users u on u.id = a.user_id and u.organization_id = a.organization_id
        where a.organization_id = v_org and a.meeting_id = v_meeting.id
      ), '[]'::jsonb)
    ),
    'agenda_items', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', ai.id, 'agenda_order', ai.agenda_order, 'agenda_status', ai.agenda_status,
        'discussion_notes', ai.discussion_notes, 'voting_status', ai.voting_status,
        'voting_result', ai.voting_result,
        'topic', jsonb_build_object('id', t.id, 'topic_no', t.topic_no, 'title_ar', t.title_ar, 'status', t.status, 'priority', t.priority),
        'voting_rounds', coalesce((select jsonb_agg(to_jsonb(vr) - 'organization_id' order by vr.round_number) from qarar_voting.voting_rounds vr where vr.organization_id = v_org and vr.agenda_item_id = ai.id), '[]'::jsonb),
        'decisions', coalesce((select jsonb_agg(to_jsonb(d) - 'organization_id' order by d.issued_at, d.created_at) from qarar_decisions.decisions d where d.organization_id = v_org and d.agenda_item_id = ai.id), '[]'::jsonb)
      ) order by ai.agenda_order)
      from qarar_meetings.agenda_items ai
      left join qarar_topics.topics t on t.id = ai.topic_id and t.organization_id = ai.organization_id
      where ai.organization_id = v_org and ai.meeting_id = v_meeting.id
    ), '[]'::jsonb),
    'minutes', (
      select (to_jsonb(mm) - 'organization_id') || jsonb_build_object(
        'approvals', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', ma.id, 'user_id', ma.user_id, 'full_name_ar', coalesce(qarar_iam.titled_name(u.id), u.full_name_en, '—'),
            'approval_status', ma.approval_status, 'notes', ma.notes, 'resolved_at', ma.resolved_at,
            'signed_at', ma.signed_at, 'has_signature', ma.signature_hash is not null
          ) order by ma.created_at)
          from qarar_minutes.minute_approvals ma
          left join qarar_iam.users u on u.id = ma.user_id and u.organization_id = ma.organization_id
          where ma.organization_id = v_org and ma.minute_id = mm.id
        ), '[]'::jsonb)
      )
      from qarar_minutes.meeting_minutes mm
      where mm.organization_id = v_org and mm.meeting_id = v_meeting.id
      order by mm.updated_at desc limit 1
    )
  ) into v_result;

  return v_result;
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_meetings.list_meeting_assignments(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_ctx jsonb;
begin
  select * into v_m from qarar_meetings.meetings
  where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then
    raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.';
  end if;
  if not qarar_iam.is_system_admin()
     and not qarar_iam.has_permission('attendance.read', v_m.governance_unit_id)
     and not qarar_iam.has_permission('attendance.manage', v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'متابعة التكليفات متاحة لمن يطّلع على حضور هذا المجلس.';
  end if;
  v_ctx := qarar_meetings.assignment_context(v_m.id);
  return jsonb_build_object(
    'viewer', jsonb_build_object('can_issue', (v_ctx->>'chair')::boolean, 'can_propose', (v_ctx->>'rapporteur')::boolean),
    'assignments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id,
        'agenda_item_id', a.agenda_item_id,
        'decision_id', a.decision_id,
        'title_ar', a.title_ar,
        'description', a.description,
        'assigned_user_id', a.assigned_user_id,
        'assigned_user_name_ar', qarar_iam.titled_name(u.id),
        'assigned_unit_id', a.assigned_unit_id,
        'assigned_unit_name_ar', g.name_ar,
        'follow_up_user_id', a.follow_up_user_id,
        'follow_up_user_name_ar', qarar_iam.titled_name(f.id),
        'requires_evidence', a.requires_evidence,
        'due_date', a.due_date,
        'status', a.status,
        'revision', a.revision,
        'proposed_by_me', a.proposed_by_user_id = auth.uid(),
        'action_no', t.action_no,
        'action_status', t.status
      ) order by a.created_at)
      from qarar_meetings.meeting_assignments a
      left join qarar_iam.users u on u.id = a.assigned_user_id and u.organization_id = a.organization_id
      left join qarar_iam.users f on f.id = a.follow_up_user_id and f.organization_id = a.organization_id
      left join qarar_core.governance_units g on g.id = a.assigned_unit_id and g.organization_id = a.organization_id
      left join qarar_execution.action_items t on t.id = a.action_item_id and t.organization_id = a.organization_id
      where a.meeting_id = v_m.id and a.organization_id = v_m.organization_id
    ), '[]'::jsonb),
    'options', case when (v_ctx->>'chair')::boolean or (v_ctx->>'rapporteur')::boolean then jsonb_build_object(
      'users', coalesce((
        select jsonb_agg(jsonb_build_object('id', u.id, 'name_ar', qarar_iam.titled_name(u.id)) order by u.full_name_ar)
        from qarar_iam.users u
        where u.organization_id = v_m.organization_id and u.status = 'active'
          and u.id in (select r.user_id from qarar_attendance.attendance_records r
                       where r.meeting_id = v_m.id and r.organization_id = v_m.organization_id)
      ), '[]'::jsonb),
      'units', coalesce((
        select jsonb_agg(jsonb_build_object('id', g.id, 'name_ar', g.name_ar) order by g.name_ar)
        from qarar_core.governance_units g
        where g.organization_id = v_m.organization_id and g.status = 'active'
      ), '[]'::jsonb)
    ) end
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_meetings.minutes_assignment_lines(p_meeting_id uuid, p_organization_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  with source as(
    select a.id,a.assignment_batch_id,a.agenda_item_id,
      coalesce(b.title_ar,a.title_ar) title_ar,
      coalesce(qarar_iam.titled_name(u.id),g.name_ar) assignee_ar,
      qarar_iam.titled_name(f.id) follow_up_ar,a.due_date,a.requires_evidence,a.created_at,
      t.action_no,t.status task_status,t.progress_percent,
      coalesce(b.target_count,1) declared_target_count
    from qarar_meetings.meeting_assignments a
    join qarar_meetings.meetings m on m.id=a.meeting_id and m.organization_id=a.organization_id
    left join qarar_meetings.meeting_assignment_batches b
      on b.id=a.assignment_batch_id and b.organization_id=a.organization_id
    left join qarar_iam.users u on u.id=a.assigned_user_id and u.organization_id=a.organization_id
    left join qarar_iam.users f on f.id=a.follow_up_user_id and f.organization_id=a.organization_id
    left join qarar_core.governance_units g on g.id=a.assigned_unit_id and g.organization_id=a.organization_id
    left join qarar_execution.action_items t on t.id=a.action_item_id and t.organization_id=a.organization_id
    where a.meeting_id=p_meeting_id and a.organization_id=p_organization_id
      and a.status='active' and coalesce(t.status,'new')<>'cancelled'
  ), grouped as(
    select coalesce(assignment_batch_id,id) group_id,assignment_batch_id,
      min(agenda_item_id::text)::uuid agenda_item_id,min(title_ar) title_ar,
      string_agg(distinct assignee_ar,'، ' order by assignee_ar) assignee_ar,
      min(follow_up_ar) follow_up_ar,min(due_date) due_date,
      bool_or(requires_evidence) requires_evidence,
      string_agg(action_no,'، ' order by action_no) action_no,
      greatest(max(declared_target_count),count(*))::integer target_count,
      count(*) filter(where task_status='completed')::integer completed_count,
      round(avg(coalesce(progress_percent,0)))::integer progress_percent,
      min(created_at) created_at
    from source
    group by coalesce(assignment_batch_id,id),assignment_batch_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'assignment_batch_id',grouped.assignment_batch_id,
    'agenda_item_id',grouped.agenda_item_id,
    'title_ar',grouped.title_ar,
    'assignee_ar',grouped.assignee_ar,
    'follow_up_ar',grouped.follow_up_ar,
    'due_date',grouped.due_date,
    'duration_days',grouped.due_date-m.scheduled_date,
    'requires_evidence',grouped.requires_evidence,
    'action_no',grouped.action_no,
    'target_count',grouped.target_count,
    'completed_count',grouped.completed_count,
    'progress_percent',grouped.progress_percent
  ) order by grouped.created_at),'[]'::jsonb)
  from grouped
  join qarar_meetings.meetings m on m.id=p_meeting_id and m.organization_id=p_organization_id
$function$
;

CREATE OR REPLACE FUNCTION qarar_meetings.opening_item_view(p_meeting_id uuid, p_item_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype; v_item qarar_meetings.meeting_opening_items%rowtype;
  v_prev uuid; v_prev_json jsonb; v_minutes jsonb; v_doc jsonb; v_decisions jsonb; v_summary jsonb; v_out jsonb;
begin
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  select * into v_item from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and item_key = p_item_key;
  if v_item.id is null then raise exception using errcode = 'P0002', message = 'بند الافتتاح غير موجود.'; end if;
  v_prev := qarar_meetings.opening_previous_meeting_id(v_m.id);
  v_out := jsonb_build_object(
    'item', jsonb_build_object('key', v_item.item_key, 'order', v_item.item_order, 'status', v_item.status,
      'opened_at', v_item.opened_at, 'completed_at', v_item.completed_at,
      'resolution_text', v_item.resolution_text, 'resolution_edited', v_item.resolution_edited,
      'completed_by_name_ar', (select qarar_iam.titled_name(u.id) from qarar_iam.users u where u.id = v_item.completed_by_user_id)),
    'default_resolution_text', qarar_meetings.opening_default_resolution(v_m.id, p_item_key),
    'can_run', v_m.status = 'in_progress' and qarar_meetings.can_run_opening(v_m.governance_unit_id));

  if p_item_key = 'agenda_approval' then
    return v_out || jsonb_build_object('agenda', coalesce((
      select jsonb_agg(jsonb_build_object('agenda_item_id', ai.id, 'agenda_order', ai.agenda_order, 'title_ar', t.title_ar, 'topic_no', t.topic_no,
        'domain_id', coalesce(c.id, e.id), 'domain_name_ar', coalesce(c.name_ar, e.name_ar)) order by ai.agenda_order)
      from qarar_meetings.agenda_items ai
      join qarar_topics.topics t on t.id = ai.topic_id
      left join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id
      left join qarar_governance.topic_classifications_v2 c on c.id = v.classification_id
      left join qarar_governance.topic_classifications_v2 e on e.organization_id = ai.organization_id and e.system_key = 'emerging'
      where ai.meeting_id = v_m.id), '[]'::jsonb));
  end if;

  select jsonb_build_object('meeting_id', pm.id, 'meeting_no', pm.meeting_no, 'title_ar', pm.title_ar, 'scheduled_date', pm.scheduled_date)
    into v_prev_json from qarar_meetings.meetings pm where pm.id = v_prev;
  select jsonb_build_object('text', mm.content_final, 'approved_at', mm.approved_at) into v_minutes
    from qarar_minutes.meeting_minutes mm where mm.meeting_id = v_prev and mm.organization_id = v_m.organization_id
     and mm.status = 'approved' and mm.content_final is not null;
  select jsonb_build_object('id', d.id, 'file_name', d.file_name, 'mime_type', d.mime_type, 'file_size_bytes', d.file_size_bytes, 'created_at', d.created_at)
    into v_doc from qarar_meetings.meeting_opening_documents d where d.meeting_id = v_m.id;
  v_out := v_out || jsonb_build_object('previous_meeting', v_prev_json, 'minutes', v_minutes, 'document', v_doc);

  if p_item_key = 'previous_minutes_approval' then
    return v_out || jsonb_build_object('can_upload', v_m.status = 'in_progress' and v_item.status <> 'done'
      and qarar_meetings.can_run_opening(v_m.governance_unit_id) and v_minutes is null);
  end if;

  -- Previous decisions that were given tasks, each with the level its tasks have reached.
  select coalesce(jsonb_agg(jsonb_build_object('decision_id', d.id, 'decision_no', d.decision_no, 'decision_text', d.decision_text,
      'agenda_title_ar', t.title_ar, 'tasks', x.tasks) order by d.issued_at, d.decision_no), '[]'::jsonb)
    into v_decisions
  from qarar_decisions.decisions d
  join qarar_topics.topics t on t.id = d.topic_id
  cross join lateral (
    select jsonb_agg(jsonb_build_object('id', a.id, 'action_no', a.action_no, 'title_ar', a.title_ar, 'status', a.status,
        'progress_percent', a.progress_percent, 'due_date', a.due_date,
        'overdue', a.status not in ('completed', 'closed') and a.due_date is not null and a.due_date < current_date,
        'assignee_ar', coalesce(qarar_iam.titled_name(u.id), gu.name_ar)) order by a.created_at, a.action_no) as tasks
    from qarar_execution.action_items a
    left join qarar_iam.users u on u.id = a.assigned_user_id
    left join qarar_core.governance_units gu on gu.id = a.assigned_unit_id
    where a.decision_id = d.id and a.organization_id = d.organization_id and a.status <> 'cancelled') x
  where d.meeting_id = v_prev and d.organization_id = v_m.organization_id
    and d.decision_status not in ('draft', 'rejected', 'cancelled') and x.tasks is not null;
  select jsonb_build_object(
      'total', count(*),
      'completed', count(*) filter (where task->>'status' in ('completed', 'closed')),
      'overdue', count(*) filter (where (task->>'overdue')::boolean),
      'not_started', count(*) filter (where task->>'status' = 'new'),
      'average_progress', coalesce(round(avg((task->>'progress_percent')::numeric))::int, 0))
    into v_summary
  from jsonb_array_elements(v_decisions) dec, jsonb_array_elements(dec->'tasks') task;
  return v_out || jsonb_build_object('decisions', v_decisions, 'summary', v_summary,
    'fallback_minutes', case when jsonb_array_length(v_decisions) = 0 then v_minutes else null end);
end $function$
;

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
        'completed_at', o.completed_at, 'completed_by_name_ar', qarar_iam.titled_name(u.id),
        'resolution_text', o.resolution_text, 'resolution_edited', o.resolution_edited, 'opened_at', o.opened_at,
        'title_ar', case o.item_key when 'agenda_approval' then 'قراءة وإقرار جدول الأعمال'
          when 'previous_minutes_approval' then 'قراءة وإقرار محضر الاجتماع السابق' else 'متابعة تنفيذ القرارات السابقة' end) order by o.item_order)
      from qarar_meetings.meeting_opening_items o left join qarar_iam.users u on u.id = o.completed_by_user_id
      where o.meeting_id = v_m.id), '[]'::jsonb),
    'can_complete_opening', v_m.status = 'in_progress' and qarar_meetings.can_run_opening(v_m.governance_unit_id)
  );
end $function$
;

CREATE OR REPLACE FUNCTION qarar_meetings.preview_meeting_assignment_targets(p_agenda_item_id uuid, p_selections jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare v_org uuid:=qarar_iam.current_organization_id();v_meeting_id uuid;v_ctx jsonb;
begin
  select meeting_id into v_meeting_id from qarar_meetings.agenda_items
  where id=p_agenda_item_id and organization_id=v_org;
  if v_meeting_id is null then raise exception using errcode='P0002',message='بند الاجتماع غير موجود.';end if;
  v_ctx:=qarar_meetings.assignment_context(v_meeting_id);
  if not(coalesce((v_ctx->>'chair')::boolean,false) or coalesce((v_ctx->>'rapporteur')::boolean,false)) then
    raise exception using errcode='42501',message='معاينة مستهدفي التكليف متاحة لرئيس المجلس ومقرره.';
  end if;
  if jsonb_typeof(p_selections)<>'array' or jsonb_array_length(p_selections) not between 1 and 200 then
    raise exception using errcode='22023',message='اختر مستهدفاً واحداً على الأقل، وبحد أقصى 200.';
  end if;
  with recursive selections as(
    select x.kind,x.id,x.scope_unit_id from jsonb_to_recordset(p_selections) x(kind text,id uuid,scope_unit_id uuid)
  ), descendants as(
    select g.id,g.parent_unit_id,g.unit_type_id from qarar_core.governance_units g,selections s
    where s.kind='unit_type' and s.scope_unit_id is not null and g.id=s.scope_unit_id and g.organization_id=v_org
    union all
    select c.id,c.parent_unit_id,c.unit_type_id from qarar_core.governance_units c join descendants p on c.parent_unit_id=p.id
    where c.organization_id=v_org and c.status='active'
  ), raw_targets as(
    select 'user'::text target_kind,s.id target_user_id,null::uuid target_unit_id,'user'::text selection_kind,null::uuid source_type,null::uuid source_scope from selections s where s.kind='user'
    union all select 'unit',null,s.id,'unit',null,null from selections s where s.kind='unit'
    union all
    select 'unit',null,g.id,'unit_type',s.id,s.scope_unit_id from selections s join qarar_core.governance_units g
      on s.kind='unit_type' and g.organization_id=v_org and g.status='active' and g.unit_type_id=s.id
      and (s.scope_unit_id is null or g.id in(select id from descendants))
  ), targets as(select distinct * from raw_targets), resolved as(
    select t.*,coalesce(t.target_user_id,leader.user_id) resolved_user_id,
      qarar_iam.titled_name(u.id) resolved_user_name_ar,gu.name_ar resolved_unit_name_ar,
      case when t.target_kind='user' and u.id is null then 'المستخدم غير موجود أو غير نشط.'
           when t.target_kind='unit' and gu.id is null then 'الوحدة غير موجودة أو غير نشطة.'
           when t.target_kind='unit' and leader.candidate_count=0 then 'لا يوجد مسؤول محدد لهذه الوحدة.'
           when t.target_kind='unit' and leader.candidate_count>1 then 'يوجد أكثر من مسؤول محتمل لهذه الوحدة.' end blocker
    from targets t
    left join qarar_core.governance_units gu on gu.id=t.target_unit_id and gu.organization_id=v_org and gu.status='active'
    left join lateral(
      select count(*)::integer candidate_count,min(c.user_id::text)::uuid user_id from(
        select r.user_id from qarar_core.organizational_unit_responsibles r
        join qarar_iam.users ru on ru.id=r.user_id and ru.organization_id=r.organization_id and ru.status='active'
        where r.organization_id=v_org and r.governance_unit_id=t.target_unit_id
          and r.valid_from<=current_date and (r.valid_until is null or r.valid_until>=current_date)
        union
        select m.user_id from qarar_core.governance_units council
        join qarar_iam.memberships m on m.governance_unit_id=council.id and m.organization_id=council.organization_id
          and m.membership_status='active' and m.start_date<=current_date and (m.end_date is null or m.end_date>=current_date)
        join qarar_iam.roles role on role.id=m.role_id and role.organization_id=m.organization_id and role.code='council_chair' and role.is_active
        join qarar_iam.users cu on cu.id=m.user_id and cu.organization_id=m.organization_id and cu.status='active'
        where council.organization_id=v_org and council.scope_unit_id=t.target_unit_id and council.status='active'
          and not exists(select 1 from qarar_core.organizational_unit_responsibles r where r.organization_id=v_org and r.governance_unit_id=t.target_unit_id and r.valid_from<=current_date and (r.valid_until is null or r.valid_until>=current_date))
      ) c
    ) leader on t.target_kind='unit'
    left join qarar_iam.users u on u.id=coalesce(t.target_user_id,leader.user_id) and u.organization_id=v_org and u.status='active'
  )
  select jsonb_build_object(
    'count',count(*) filter(where blocker is null),
    'targets',coalesce(jsonb_agg(jsonb_build_object('target_kind',target_kind,'target_user_id',target_user_id,'target_unit_id',target_unit_id,'resolved_user_id',resolved_user_id,'resolved_user_name_ar',resolved_user_name_ar,'resolved_unit_name_ar',resolved_unit_name_ar,'selection_kind',selection_kind,'source_unit_type_id',source_type,'source_scope_unit_id',source_scope) order by coalesce(resolved_unit_name_ar,resolved_user_name_ar)) filter(where blocker is null),'[]'::jsonb),
    'blockers',coalesce(jsonb_agg(jsonb_build_object('target_unit_id',target_unit_id,'unit_name_ar',resolved_unit_name_ar,'reason',blocker) order by resolved_unit_name_ar) filter(where blocker is not null),'[]'::jsonb)
  ) into v_ctx from resolved;
  return v_ctx;
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_meetings.search_meeting_assignment_options(p_meeting_id uuid, p_query text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_context jsonb := qarar_meetings.assignment_context(p_meeting_id);
  v_organization_id uuid := qarar_iam.current_organization_id();
  v_query text := lower(btrim(coalesce(p_query, '')));
begin
  if v_organization_id is null or not exists (
    select 1 from qarar_meetings.meetings m where m.id = p_meeting_id and m.organization_id = v_organization_id
  ) then
    raise exception 'الاجتماع غير موجود.' using errcode = 'P0002';
  end if;
  if not coalesce((v_context->>'chair')::boolean, false)
     and not coalesce((v_context->>'rapporteur')::boolean, false) then
    raise exception 'البحث عن المكلّفين متاح لرئيس هذا المجلس ومقرره فقط.' using errcode = '42501';
  end if;
  if not coalesce((v_context->>'live')::boolean, false) then
    raise exception 'تُضاف تكليفات الاجتماع أثناء انعقاده فقط.' using errcode = '23514';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 20 then
    raise exception 'حد نتائج البحث يجب أن يكون بين 1 و20.' using errcode = '22023';
  end if;
  if char_length(v_query) < 2 then
    return jsonb_build_object('users', '[]'::jsonb);
  end if;

  return jsonb_build_object('users', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', found.id,
      'name_ar', qarar_iam.titled_name(found.id),
      'email', found.email,
      'job_title', found.job_title
    ) order by found.rank, found.full_name_ar, found.id)
    from (
      select u.id, u.full_name_ar, u.email, u.job_title,
        case when lower(u.full_name_ar) like v_query || '%' then 0 else 1 end as rank
      from qarar_iam.users u
      where u.organization_id = v_organization_id
        and u.status = 'active'
        and strpos(lower(concat_ws(' ', u.full_name_ar, u.email, u.employee_no, u.job_title)), v_query) > 0
      order by rank, u.full_name_ar, u.id
      limit p_limit
    ) found
  ), '[]'::jsonb));
end;
$function$
;

CREATE OR REPLACE FUNCTION qarar_governance.get_notification_dispatch_context_base(p_event_id uuid, p_lock_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auth'
AS $function$
declare
  e qarar_governance.notification_outbox%rowtype;
  u qarar_iam.users%rowtype;
  recipient uuid;
  enriched_payload jsonb;
begin
  if auth.role() <> 'service_role' then
    raise exception using errcode = '42501', message = 'service role required';
  end if;

  select * into e
  from qarar_governance.notification_outbox
  where id = p_event_id;

  if e.id is null or e.status <> 'processing'
     or e.lock_token is distinct from p_lock_token
     or e.lease_expires_at <= clock_timestamp() then
    raise exception using errcode = 'PT409', message = 'notification event lease is not current';
  end if;

  recipient := nullif(e.payload->>'recipient_user_id', '')::uuid;
  select * into u
  from qarar_iam.users
  where id = recipient
    and organization_id = e.organization_id
    and status = 'active';
  enriched_payload := e.payload;

  if e.aggregate_type = 'meeting' then
    select enriched_payload || jsonb_strip_nulls(jsonb_build_object(
      'meeting_id', m.id,
      'meeting_no', m.meeting_no,
      'title_ar', m.title_ar,
      'scheduled_date', m.scheduled_date,
      'start_time', m.start_time,
      'end_time', m.end_time,
      'location_type', m.location_type,
      'location_details', m.location_details,
      'planned_window_start', m.planned_window_start,
      'planned_window_end', m.planned_window_end,
      'governance_unit_name_ar', g.name_ar,
      'agenda_titles', coalesce((
        select jsonb_agg(t.title_ar order by ai.agenda_order, ai.id)
        from qarar_meetings.agenda_items ai
        join qarar_topics.topics t
          on t.id = ai.topic_id and t.organization_id = ai.organization_id
        where ai.meeting_id = m.id and ai.organization_id = m.organization_id
      ), '[]'::jsonb)
    )) into enriched_payload
    from qarar_meetings.meetings m
    left join qarar_core.governance_units g
      on g.id = m.governance_unit_id and g.organization_id = m.organization_id
    where m.id = e.aggregate_id and m.organization_id = e.organization_id;

  elsif e.aggregate_type = 'action_item' then
    select enriched_payload || jsonb_strip_nulls(jsonb_build_object(
      'action_item_id', t.id,
      'action_no', t.action_no,
      'title_ar', t.title_ar,
      'description', t.description,
      'due_date', t.due_date,
      'remaining_days', case when t.due_date is not null
        then t.due_date - (clock_timestamp() at time zone 'Asia/Riyadh')::date end,
      'requires_evidence', t.requires_evidence,
      'decision_no', d.decision_no,
      'meeting_id', m.id,
      'meeting_no', m.meeting_no,
      'meeting_title_ar', m.title_ar,
      'meeting_date', m.scheduled_date,
      'governance_unit_name_ar', g.name_ar,
      'assigned_user_name_ar', qarar_iam.titled_name(assignee.id),
      'assigned_unit_name_ar', assigned_unit.name_ar,
      'follow_up_user_name_ar', qarar_iam.titled_name(follower.id),
      'return_reason', returned.note
    )) into enriched_payload
    from qarar_execution.action_items t
    left join qarar_decisions.decisions d
      on d.id = t.decision_id and d.organization_id = t.organization_id
    left join qarar_meetings.meetings m
      on m.id = d.meeting_id and m.organization_id = d.organization_id
    left join qarar_core.governance_units g
      on g.id = d.governance_unit_id and g.organization_id = d.organization_id
    left join qarar_iam.users assignee
      on assignee.id = t.assigned_user_id and assignee.organization_id = t.organization_id
    left join qarar_core.governance_units assigned_unit
      on assigned_unit.id = t.assigned_unit_id and assigned_unit.organization_id = t.organization_id
    left join qarar_iam.users follower
      on follower.id = t.follow_up_user_id and follower.organization_id = t.organization_id
    left join lateral (
      select event.note
      from qarar_execution.action_item_events event
      where event.action_item_id = t.id
        and event.organization_id = t.organization_id
        and event.event_type = 'return'
      order by event.created_at desc, event.id desc
      limit 1
    ) returned on true
    where t.id = e.aggregate_id and t.organization_id = e.organization_id;
  end if;

  return jsonb_build_object(
    'event_id', e.id,
    'organization_id', e.organization_id,
    'event_type', e.event_type,
    'payload', coalesce(enriched_payload, e.payload),
    'recipient_user_id', recipient,
    'recipient_name_ar', qarar_iam.titled_name(u.id),
    'mobile', u.mobile,
    'recipient_active', u.id is not null
  );
end
$function$
;

notify pgrst, 'reload schema';
commit;
