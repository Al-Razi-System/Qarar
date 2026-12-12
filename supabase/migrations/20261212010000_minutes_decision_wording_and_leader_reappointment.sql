-- 12 December 2026, two defects reported from the first real use.
-- A. The minutes read gives each decision its version token and tells the chair and rapporteur they may reword it,
--    so the minutes screen can adopt the wording the rapporteur wrote in the minutes as the decision text.
-- B. A chair or rapporteur whose period was ended today can be appointed again today: the earlier period of the
--    same person closes the day before (or is reopened when it began today), and any other overlap is refused in Arabic.
-- Impact map: docs/engineering/impact/MINUTES_WORDING_AND_LEADER_REAPPOINTMENT_20261212_AR.md
begin;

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
      'chair_approved_by_name_ar', (select cu.full_name_ar from qarar_iam.users cu where cu.id = mm.chair_approved_by_user_id),
      'withdrawn_versions', (select count(*) from qarar_minutes.minute_versions v where v.minute_id = mm.id),
      -- Every signer sees that a return is under the chair's review, not whose or why.
      'pending_return_requests', (select count(*) from qarar_minutes.minute_return_requests rr where rr.minute_id = mm.id and rr.status = 'pending'),
      'decisions', v_decisions,
      'approvals', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', ma.id,
          'user_id', ma.user_id,
          'name_ar', u.full_name_ar,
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
          'requested_by_name_ar', ru.full_name_ar,
          'reason', rr.reason,
          'status', rr.status,
          'decision_note', rr.decision_note,
          'decided_by_name_ar', du.full_name_ar,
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
$function$;

CREATE OR REPLACE FUNCTION qarar_iam.admin_assign_council_leadership(p_council_id uuid, p_role_code text, p_user_id uuid, p_effective_date date, p_reason text, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'qarar_iam'
AS $function$
declare o uuid:=qarar_iam.current_organization_id();r uuid;other_code text;
 dual_allowed boolean;old_membership qarar_iam.memberships;own_previous qarar_iam.memberships;new_id uuid;changed timestamptz;
begin
 perform qarar_iam.assert_permission('governance.leadership.assign',p_council_id);
 perform pg_advisory_xact_lock(hashtextextended(o::text||':'||p_council_id::text,0));
 if p_role_code not in('council_chair','council_rapporteur') or p_effective_date is null
  or nullif(btrim(p_reason),'') is null
 then raise exception using errcode='22023',message='دور القيادة وتاريخ النفاذ والسبب مطلوبة';end if;
 select allow_dual_leadership into dual_allowed from qarar_core.governance_units u
 join qarar_core.governance_unit_types t on t.id=u.unit_type_id and t.organization_id=u.organization_id
 where u.id=p_council_id and u.organization_id=o and u.status<>'archived' and t.is_council_type
  and u.updated_at=p_expected_updated_at;
 if dual_allowed is null then
  if exists(select 1 from qarar_core.governance_units where id=p_council_id and organization_id=o)
  then raise exception using errcode='PT409',message='تم تعديل المجلس؛ حدّث البيانات';end if;
  raise exception using errcode='P0002',message='المجلس غير موجود أو مؤرشف';
 end if;
 select id into r from qarar_iam.roles where organization_id=o and code=p_role_code
  and is_active and role_scope='governance_unit';
 if r is null then raise exception using errcode='23503',message='دور القيادة غير مهيأ داخل المؤسسة';end if;
 if not exists(select 1 from qarar_iam.memberships m join qarar_iam.roles mr
   on mr.id=m.role_id and mr.organization_id=m.organization_id
  where m.organization_id=o and m.governance_unit_id=p_council_id and m.user_id=p_user_id
   and m.membership_status='active' and m.start_date<=p_effective_date
   and(m.end_date is null or m.end_date>=p_effective_date)
   and mr.code not in('council_chair','council_rapporteur'))
 then raise exception using errcode='23503',message='يجب أن يكون القائد عضوًا فعالًا في المجلس';end if;
 other_code:=case p_role_code when 'council_chair' then 'council_rapporteur' else 'council_chair'end;
 if not dual_allowed and exists(select 1 from qarar_iam.memberships m join qarar_iam.roles rr
   on rr.id=m.role_id and rr.organization_id=m.organization_id
  where m.organization_id=o and m.governance_unit_id=p_council_id and m.user_id=p_user_id
   and rr.code=other_code and m.membership_status='active' and m.start_date<=p_effective_date
   and(m.end_date is null or m.end_date>=p_effective_date))
 then raise exception using errcode='23514',message='لا يسمح المجلس بازدواج أدوار القيادة';end if;
 select m.* into old_membership from qarar_iam.memberships m where m.organization_id=o
  and m.governance_unit_id=p_council_id and m.role_id=r and m.membership_status='active'
  and m.start_date<=p_effective_date and(m.end_date is null or m.end_date>=p_effective_date)
  order by m.start_date desc limit 1 for update;
 if old_membership.user_id=p_user_id then
  return jsonb_build_object('membership_id',old_membership.id,'role_code',p_role_code,
   'user_id',p_user_id,'effective_date',p_effective_date,'idempotent_replay',true);
 end if;
 if old_membership.id is not null then
  if p_effective_date<=old_membership.start_date then
   raise exception using errcode='22023',message='تاريخ القيادة الجديدة يجب أن يلي بداية القيادة الحالية';end if;
  update qarar_iam.memberships set membership_status='ended',end_date=p_effective_date-1
   where id=old_membership.id;
 end if;
 -- The same person's own earlier period of this role that has not ended before the new date: a chair whose
 -- period was ended today and is appointed again today. A period that began before the new date now closes the
 -- day before it; one that began on or after it is reopened instead of being duplicated.
 select m.* into own_previous from qarar_iam.memberships m where m.organization_id=o
  and m.governance_unit_id=p_council_id and m.role_id=r and m.user_id=p_user_id
  and m.membership_status<>'active' and coalesce(m.end_date,'infinity'::date)>=p_effective_date
  order by m.start_date desc limit 1 for update;
 if own_previous.id is not null and own_previous.start_date>=p_effective_date then
  update qarar_iam.memberships set membership_status='active',start_date=p_effective_date,end_date=null,
   membership_title=case p_role_code when 'council_chair' then 'رئيس المجلس' else 'مقرر المجلس'end
   where id=own_previous.id returning id into new_id;
 else
  if own_previous.id is not null then
   update qarar_iam.memberships set end_date=p_effective_date-1 where id=own_previous.id;
  end if;
  begin
   insert into qarar_iam.memberships(organization_id,user_id,governance_unit_id,role_id,
    membership_title,membership_status,start_date)
   values(o,p_user_id,p_council_id,r,case p_role_code when 'council_chair' then 'رئيس المجلس' else 'مقرر المجلس'end,
    'active',p_effective_date)returning id into new_id;
  exception when exclusion_violation or unique_violation then
   raise exception using errcode='23P01',
    message='لهذا المستخدم فترة أخرى في الدور نفسه تتداخل مع تاريخ السريان؛ اختر تاريخاً بعدها أو عدّل الفترة السابقة من صفحة المستخدم.',
    detail='council.leadership.overlapping_period';
  end;
 end if;
 changed:=p_expected_updated_at;
 perform qarar_audit.append_audit_log(o,'council.leadership.changed','governance_unit',p_council_id,
  jsonb_build_object('role_code',p_role_code,'from_user_id',old_membership.user_id,
   'to_user_id',p_user_id,'effective_date',p_effective_date,'reason',btrim(p_reason)));
 return jsonb_build_object('membership_id',new_id,'role_code',p_role_code,'user_id',p_user_id,
  'effective_date',p_effective_date,'council_updated_at',changed,'idempotent_replay',false);
end $function$;

notify pgrst, 'reload schema';
commit;
