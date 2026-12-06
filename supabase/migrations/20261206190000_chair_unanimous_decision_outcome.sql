-- The chair's unanimous decision can be unanimous approval or unanimous rejection. A rejection closes the round as
-- 'rejected' through the same path as a rejected member vote, so the route's rejected-vote policy still applies.
-- Forward-only correction of 20261206180000 (already applied to dev): the function takes the outcome explicitly.
-- Impact map: docs/engineering/impact/MEETING_CHAIR_UNANIMOUS_DECISION_AR.md
begin;

alter table qarar_voting.voting_rounds drop constraint voting_rounds_unanimity_shape_check;
alter table qarar_voting.voting_rounds add constraint voting_rounds_unanimity_shape_check check (
  (resolution_method = 'member_vote'
    and unanimity_declared_by_user_id is null and unanimity_declared_at is null
    and unanimity_reason is null and unanimity_present_count is null)
  or
  (resolution_method = 'chair_unanimous'
    and unanimity_declared_by_user_id is not null and unanimity_declared_at is not null
    and char_length(btrim(unanimity_reason)) between 5 and 2000
    and unanimity_present_count > 0
    and approve_count is null and reject_count is null and abstain_count is null
    and (status = 'open' or (status = 'closed' and result in ('approved','rejected'))))
);

delete from qarar_architecture.api_contract_registry where api_version='v2' and contract_name='declare_unanimous_decision_v2';
delete from qarar_architecture.function_registry where function_oid='qarar_voting.declare_unanimous_decision(uuid,text,timestamptz)'::regprocedure;
drop function api_v2.declare_unanimous_decision_v2(uuid,text,timestamptz);
drop function qarar_voting.declare_unanimous_decision(uuid,text,timestamptz);

create function qarar_voting.declare_unanimous_decision(
  p_agenda_item_id uuid, p_outcome text, p_reason text, p_expected_meeting_updated_at timestamptz)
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
  v_outcome text := lower(btrim(coalesce(p_outcome, '')));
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
  if v_outcome not in ('approved','rejected') then
    raise exception 'اختر نتيجة الإجماع: موافقة أو رفض.' using errcode = '22023'; end if;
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
  -- An item already settled by an approved or rejected round is not settled again.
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

  update qarar_voting.voting_rounds set status = 'closed', result = v_outcome,
    closed_by_user_id = auth.uid(), closed_at = clock_timestamp(), close_reason = v_reason
  where id = v_round;

  update qarar_meetings.agenda_items set voting_status = 'closed', voting_result = v_outcome where id = v_item.id;

  perform qarar_audit.append_audit_log(v_m.organization_id, 'voting.unanimous_declared', 'voting_rounds', v_round,
    jsonb_build_object('meeting_id', v_m.id, 'agenda_item_id', v_item.id, 'outcome', v_outcome, 'reason', v_reason,
      'present_count', v_present, 'declared_by_user_id', auth.uid()));

  return jsonb_build_object('voting_round_id', v_round, 'meeting_id', v_m.id, 'agenda_item_id', v_item.id,
    'round_number', v_no, 'status', 'closed', 'result', v_outcome, 'resolution_method', 'chair_unanimous',
    'present_count', v_present);
end
$function$;

alter function qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz) owner to qarar_voting_executor;
revoke all on function qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz) from public, anon, authenticated, service_role;
grant execute on function qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz) to qarar_api_executor;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'voting', 'qarar_voting', false
from pg_proc p where p.oid = 'qarar_voting.declare_unanimous_decision(uuid,text,text,timestamptz)'::regprocedure
on conflict (function_oid) do nothing;

create function api_v2.declare_unanimous_decision_v2(
  p_agenda_item_id uuid, p_outcome text, p_reason text, p_expected_meeting_updated_at timestamptz)
returns jsonb language sql security definer set search_path = pg_catalog
as $$ select qarar_voting.declare_unanimous_decision($1, $2, $3, $4) $$;
alter function api_v2.declare_unanimous_decision_v2(uuid,text,text,timestamptz) owner to qarar_api_executor;
revoke all on function api_v2.declare_unanimous_decision_v2(uuid,text,text,timestamptz) from public, anon, service_role;
grant execute on function api_v2.declare_unanimous_decision_v2(uuid,text,text,timestamptz) to authenticated;
insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
values ('v2', 'declare_unanimous_decision_v2', 'qarar_voting', 'declare_unanimous_decision',
  'p_agenda_item_id uuid, p_outcome text, p_reason text, p_expected_meeting_updated_at timestamp with time zone', 'voting', 'authenticated');

notify pgrst, 'reload schema';
commit;
