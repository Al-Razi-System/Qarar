-- The council chair can record a unanimous decision on an agenda item instead of opening the vote to the members.
-- The consensus is a closed, approved voting round carrying the chair's name, reason and the number present;
-- it creates no member votes and no eligible-voter rows. Forward-only; every existing round stays a member vote.
-- Impact map: docs/engineering/impact/MEETING_CHAIR_UNANIMOUS_DECISION_AR.md
begin;

alter table qarar_voting.voting_rounds
  add column resolution_method text not null default 'member_vote',
  add column unanimity_declared_by_user_id uuid,
  add column unanimity_declared_at timestamptz,
  add column unanimity_reason text,
  add column unanimity_present_count integer;

alter table qarar_voting.voting_rounds
  add constraint voting_rounds_resolution_method_check
    check (resolution_method in ('member_vote','chair_unanimous')),
  add constraint voting_rounds_unanimity_declarant_fk
    foreign key (unanimity_declared_by_user_id, organization_id) references qarar_iam.users(id, organization_id),
  add constraint voting_rounds_unanimity_shape_check check (
    (resolution_method = 'member_vote'
      and unanimity_declared_by_user_id is null and unanimity_declared_at is null
      and unanimity_reason is null and unanimity_present_count is null)
    or
    (resolution_method = 'chair_unanimous'
      and unanimity_declared_by_user_id is not null and unanimity_declared_at is not null
      and char_length(btrim(unanimity_reason)) between 5 and 2000
      and unanimity_present_count > 0
      and approve_count is null and reject_count is null and abstain_count is null
      and (status = 'open' or (status = 'closed' and result = 'approved')))
  );

create function qarar_voting.declare_unanimous_decision(
  p_agenda_item_id uuid, p_reason text, p_expected_meeting_updated_at timestamptz)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog'
as $function$
declare
  v_item qarar_meetings.agenda_items%rowtype;
  v_m qarar_meetings.meetings%rowtype;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_present integer;
  v_no integer;
  v_round uuid;
begin
  if auth.uid() is null then raise exception 'يلزم تسجيل الدخول.' using errcode = '42501'; end if;

  select * into v_item from qarar_meetings.agenda_items
  where id = p_agenda_item_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_item.id is null then raise exception 'بند جدول الأعمال غير موجود.' using errcode = 'P0002'; end if;
  select * into v_m from qarar_meetings.meetings where id = v_item.meeting_id for update;

  -- The declaration is the chair's own, in this council only: no global role and no permission alone stands in for it.
  if not (qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair'])
          and qarar_iam.has_permission('voting.manage', v_m.governance_unit_id)) then
    raise exception 'تسجيل القرار بالإجماع من اختصاص رئيس هذا المجلس.' using errcode = '42501';
  end if;
  if char_length(v_reason) not between 5 and 2000 then
    raise exception 'اكتب سبب تسجيل الإجماع، من 5 إلى 2000 حرف.' using errcode = '22023';
  end if;
  if v_m.status <> 'in_progress' then raise exception 'الاجتماع ليس قيد الانعقاد.' using errcode = '23514'; end if;
  if v_m.attendance_locked_at is null then raise exception 'ثبّت سجل الحضور قبل تسجيل القرار بالإجماع.' using errcode = '23514'; end if;
  if v_m.quorum_status <> 'met' and v_m.quorum_continuation is null then
    raise exception 'النصاب غير مكتمل؛ يلزم قرار الرئيس بالمتابعة أولاً.' using errcode = '23514'; end if;
  if p_expected_meeting_updated_at is null or p_expected_meeting_updated_at <> v_m.updated_at then
    raise exception 'تغيّر الاجتماع منذ فتح الصفحة؛ حدّثها ثم أعد المحاولة.' using errcode = 'PT409'; end if;
  if not v_item.requires_voting then raise exception 'هذا البند لا يتطلب تصويتاً.' using errcode = '23514'; end if;
  if v_item.agenda_status <> 'discussed' then
    raise exception 'أنهِ مناقشة البند أولاً ثم سجّل القرار بالإجماع.' using errcode = '23514'; end if;
  if exists (select 1 from qarar_voting.voting_rounds where meeting_id = v_m.id and status = 'open') then
    raise exception 'توجد جولة تصويت مفتوحة في هذا الاجتماع؛ أغلقها أو ألغِها أولاً.' using errcode = '23514'; end if;
  -- A decision can only come from a closed approved round, so this also covers an item that already has one.
  if exists (select 1 from qarar_voting.voting_rounds where agenda_item_id = v_item.id and status = 'closed' and result in ('approved','rejected')) then
    raise exception 'حُسم هذا البند بنتيجة مسجلة ولا يُحسم مرة أخرى.' using errcode = '23514'; end if;

  select count(*)::integer into v_present
  from qarar_attendance.attendance_records a
  join qarar_iam.memberships ms on ms.id = a.membership_id and ms.membership_status = 'active'
  where a.meeting_id = v_m.id and a.attendance_status in ('present','late') and a.verification_status = 'verified';
  if v_present = 0 then raise exception 'لا يوجد حاضرون موثقون لتسجيل القرار بالإجماع.' using errcode = '23514'; end if;

  select coalesce(max(round_number), 0) + 1 into v_no from qarar_voting.voting_rounds where agenda_item_id = v_item.id;

  -- Same insert path as a member vote, so every route / requirement / referral guard still runs.
  insert into qarar_voting.voting_rounds(organization_id, meeting_id, agenda_item_id, round_number, eligible_voter_count,
    opened_by_user_id, resolution_method, unanimity_declared_by_user_id, unanimity_declared_at, unanimity_reason, unanimity_present_count)
  values (v_m.organization_id, v_m.id, v_item.id, v_no, v_present, auth.uid(),
    'chair_unanimous', auth.uid(), clock_timestamp(), v_reason, v_present)
  returning id into v_round;

  update qarar_voting.voting_rounds set status = 'closed', result = 'approved',
    closed_by_user_id = auth.uid(), closed_at = clock_timestamp(), close_reason = v_reason
  where id = v_round;

  update qarar_meetings.agenda_items set voting_status = 'closed', voting_result = 'approved' where id = v_item.id;

  perform qarar_audit.append_audit_log(v_m.organization_id, 'voting.unanimous_declared', 'voting_rounds', v_round,
    jsonb_build_object('meeting_id', v_m.id, 'agenda_item_id', v_item.id, 'reason', v_reason,
      'present_count', v_present, 'declared_by_user_id', auth.uid()));

  return jsonb_build_object('voting_round_id', v_round, 'meeting_id', v_m.id, 'agenda_item_id', v_item.id,
    'round_number', v_no, 'status', 'closed', 'result', 'approved', 'resolution_method', 'chair_unanimous',
    'present_count', v_present);
end
$function$;

alter function qarar_voting.declare_unanimous_decision(uuid,text,timestamptz) owner to qarar_voting_executor;
revoke all on function qarar_voting.declare_unanimous_decision(uuid,text,timestamptz) from public, anon, authenticated, service_role;
grant execute on function qarar_voting.declare_unanimous_decision(uuid,text,timestamptz) to qarar_api_executor;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'voting', 'qarar_voting', false
from pg_proc p where p.oid = 'qarar_voting.declare_unanimous_decision(uuid,text,timestamptz)'::regprocedure
on conflict (function_oid) do nothing;

create function api_v2.declare_unanimous_decision_v2(
  p_agenda_item_id uuid, p_reason text, p_expected_meeting_updated_at timestamptz)
returns jsonb language sql security definer set search_path = pg_catalog
as $$ select qarar_voting.declare_unanimous_decision($1, $2, $3) $$;
alter function api_v2.declare_unanimous_decision_v2(uuid,text,timestamptz) owner to qarar_api_executor;
revoke all on function api_v2.declare_unanimous_decision_v2(uuid,text,timestamptz) from public, anon, service_role;
grant execute on function api_v2.declare_unanimous_decision_v2(uuid,text,timestamptz) to authenticated;
insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
values ('v2', 'declare_unanimous_decision_v2', 'qarar_voting', 'declare_unanimous_decision',
  'p_agenda_item_id uuid, p_reason text, p_expected_meeting_updated_at timestamp with time zone', 'voting', 'authenticated');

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
    'unanimity_declared_by_name_ar', (select u.full_name_ar from qarar_iam.users u where u.id = vr.unanimity_declared_by_user_id and u.organization_id = vr.organization_id),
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
        'full_name_ar', app_user.full_name_ar,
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
$function$;

CREATE OR REPLACE FUNCTION qarar_topics.get_topic_meeting_history(p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'qarar_topics'
AS $function$
declare v_unit uuid;
begin
  select current_unit_id into v_unit from qarar_topics.topics
    where id=p_topic_id and organization_id=qarar_iam.current_organization_id();
  if v_unit is null then raise exception using errcode='P0002',message='الموضوع غير موجود';end if;
  if not qarar_topics.can_read_topic(p_topic_id) then raise exception 'permission denied: topics.read' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
    'agenda_item_id',a.id,'agenda_status',a.agenda_status,'discussion_notes',a.discussion_notes,
    'meeting',jsonb_build_object('id',m.id,'meeting_no',m.meeting_no,'title',m.title_ar,'status',m.status,
      'scheduled_date',m.scheduled_date,'unit_name',u.name_ar),
    'minutes',case when mm.id is null then null else jsonb_build_object(
      'id',mm.id,'status',mm.status,
      'content',case when mm.status='approved' then mm.content_final else null end,
      'submitted_at',mm.reviewed_at,'approved_at',mm.approved_at,'updated_at',mm.updated_at
    ) end,
    'voting_rounds',coalesce((select jsonb_agg(jsonb_build_object(
      'id',vr.id,'round_number',vr.round_number,'status',vr.status,'result',vr.result,
      'eligible_voter_count',vr.eligible_voter_count,'approve_count',vr.approve_count,
      'reject_count',vr.reject_count,'abstain_count',vr.abstain_count,'opened_at',vr.opened_at,'closed_at',vr.closed_at,
      'resolution_method',vr.resolution_method,'unanimity_reason',vr.unanimity_reason,
      'unanimity_present_count',vr.unanimity_present_count,'unanimity_declared_at',vr.unanimity_declared_at,
      'unanimity_declared_by_name_ar',(select u.full_name_ar from qarar_iam.users u where u.id=vr.unanimity_declared_by_user_id and u.organization_id=vr.organization_id)
    ) order by vr.round_number) from qarar_voting.voting_rounds vr where vr.agenda_item_id=a.id),'[]'::jsonb),
    'decisions',coalesce((select jsonb_agg(jsonb_build_object(
      'id',d.id,'decision_no',d.decision_no,'decision_text',d.decision_text,
      'decision_status',d.decision_status,'requires_approval',d.requires_approval,'issued_at',d.issued_at
    ) order by d.created_at) from qarar_decisions.decisions d where d.agenda_item_id=a.id),'[]'::jsonb)
  ) order by m.scheduled_date desc,m.created_at desc)
  from qarar_meetings.agenda_items a
  join qarar_meetings.meetings m on m.id=a.meeting_id and m.organization_id=a.organization_id
  join qarar_core.governance_units u on u.id=m.governance_unit_id and u.organization_id=m.organization_id
  left join qarar_minutes.meeting_minutes mm on mm.meeting_id=m.id and mm.organization_id=m.organization_id
  where a.topic_id=p_topic_id and a.organization_id=qarar_iam.current_organization_id()),'[]'::jsonb);
end $function$;

notify pgrst, 'reload schema';
commit;
