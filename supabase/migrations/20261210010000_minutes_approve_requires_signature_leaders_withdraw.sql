-- Two closures in the minutes signing stage (owner request, 10 December 2026):
-- 1. api_v1.respond_meeting_minutes_approval no longer approves: approving without a drawn signature, and
--    without checking that the minutes await approval, bypassed sign_meeting_minutes_approval. 'return'
--    still forwards to request_minutes_return.
-- 2. The council chair and rapporteur cannot file a return request: they withdraw the minutes for editing
--    themselves, so the request is refused in the database and not offered on their card.
-- Impact map: docs/engineering/impact/MINUTES_APPROVE_REQUIRES_SIGNATURE_20261210_AR.md
begin;

CREATE OR REPLACE FUNCTION qarar_minutes.respond_meeting_minutes_approval(p_approval_id uuid, p_decision text, p_notes text, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_decision not in('approve','return') then raise exception 'قرار المصادقة غير صحيح.' using errcode='22023'; end if;
  if p_decision='return' then
    return qarar_minutes.request_minutes_return(p_approval_id,p_notes,p_expected_updated_at)
      || jsonb_build_object('approval_id',p_approval_id,'decision','return');
  end if;
  -- A signature is a drawing bound to the final text; an approval without one is not accepted (closed 10 December 2026).
  raise exception 'المصادقة على المحضر تكون برسم توقيعك في مربع التوقيع.' using errcode='22023', detail='minutes.approval.approve_requires_signature';
end $function$;

CREATE OR REPLACE FUNCTION qarar_minutes.request_minutes_return(p_approval_id uuid, p_reason text, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_a qarar_minutes.minute_approvals%rowtype;
  v_min qarar_minutes.meeting_minutes%rowtype;
  v_m qarar_meetings.meetings%rowtype;
  v_request_id uuid;
  v_leaders uuid[];
begin
  if char_length(btrim(coalesce(p_reason,''))) < 5 then
    raise exception 'أدخل سبب الإعادة بما لا يقل عن 5 أحرف.' using errcode='22023';
  end if;
  select * into v_a from qarar_minutes.minute_approvals
  where id=p_approval_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_a.id is null or v_a.user_id <> auth.uid() then
    raise exception 'طلب المصادقة غير متاح لهذا المستخدم.' using errcode='42501';
  end if;
  if p_expected_updated_at is not null and p_expected_updated_at <> v_a.updated_at then
    raise exception 'تم تحديث طلب المصادقة؛ أعد التحميل.' using errcode='PT409';
  end if;
  select * into v_min from qarar_minutes.meeting_minutes where id=v_a.minute_id for update;
  if v_min.status <> 'ready_for_approval' then
    raise exception 'المحضر ليس بانتظار المصادقة.' using errcode='23514';
  end if;
  if exists (select 1 from qarar_minutes.minute_return_requests
             where minute_id=v_min.id and requested_by_user_id=auth.uid() and status='pending') then
    raise exception 'لديك طلب إعادة قيد نظر رئيس المجلس.' using errcode='23514';
  end if;
  select * into v_m from qarar_meetings.meetings where id=v_min.meeting_id;
  -- The chair and rapporteur withdraw the minutes themselves; a request to themselves means nothing.
  if qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur']) then
    raise exception 'رئيس المجلس ومقرره يسحبان المحضر للتعديل مباشرة، دون طلب إعادة.' using errcode='42501', detail='minutes.return.leader_withdraws_directly';
  end if;

  insert into qarar_minutes.minute_return_requests(organization_id,minute_id,meeting_id,approval_id,requested_by_user_id,reason,content_hash)
  values(v_a.organization_id,v_min.id,v_m.id,v_a.id,auth.uid(),btrim(p_reason),v_min.final_content_hash)
  returning id into v_request_id;

  select array_agg(distinct ms.user_id) into v_leaders
  from qarar_iam.memberships ms
  join qarar_iam.roles r on r.id=ms.role_id and r.organization_id=ms.organization_id
  where ms.organization_id=v_m.organization_id and ms.governance_unit_id=v_m.governance_unit_id
    and ms.membership_status='active' and r.is_active
    and ms.start_date <= current_date and (ms.end_date is null or ms.end_date >= current_date)
    and r.code in ('council_chair','council_rapporteur') and ms.user_id <> auth.uid();
  perform qarar_minutes.notify_minutes_users(v_m.organization_id, v_m.id, v_leaders,
    'طلب إعادة المحضر',
    coalesce((select full_name_ar from qarar_iam.users where id=auth.uid()),'عضو')||': '||btrim(p_reason),
    'minute_return_request', v_request_id, 'minutes-return-request:'||v_request_id);
  perform qarar_audit.append_audit_log(v_a.organization_id,'minutes.return.request','minute_return_requests',v_request_id,
    jsonb_build_object('minute_id',v_min.id,'approval_id',v_a.id,'reason',btrim(p_reason)));
  return jsonb_build_object('request_id',v_request_id,'status','pending','minute_id',v_min.id,'meeting_id',v_m.id);
end;
$function$;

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
    'id', d.id, 'decision_no', d.decision_no, 'agenda_item_id', d.agenda_item_id, 'decision_text', d.decision_text
  ) order by d.created_at), '[]'::jsonb) into v_decisions
  from qarar_decisions.decisions d
  where d.meeting_id = v_m.id and d.organization_id = v_m.organization_id;

  return coalesce((
    select to_jsonb(mm) - 'organization_id' || jsonb_build_object(
      'viewer_can_edit', v_can_edit,
      'viewer_can_decide_returns', v_is_chair,
      'viewer_can_withdraw', v_is_leader and mm.status = 'ready_for_approval',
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

notify pgrst,'reload schema';
commit;
