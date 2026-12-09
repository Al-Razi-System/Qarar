-- The council chair approves the minutes before every attendee has signed; a signer cancels their own return request.
-- Owner decisions: 8 and 9 December 2026.
-- Impact map: docs/engineering/impact/MINUTES_CHAIR_APPROVAL_BEFORE_ALL_SIGNATURES_20261209_AR.md
begin;

alter table qarar_minutes.meeting_minutes
  add column approval_basis text not null default 'all_signatures'
    check (approval_basis in ('all_signatures','chair_before_all_signatures')),
  add column chair_approved_by_user_id uuid references qarar_iam.users(id) on delete restrict,
  add column chair_approval_reason text,
  add column chair_approval_signed_count integer,
  add column chair_approval_total_count integer,
  add constraint meeting_minutes_chair_approval_check check (
    (approval_basis = 'all_signatures' and chair_approved_by_user_id is null and chair_approval_reason is null
      and chair_approval_signed_count is null and chair_approval_total_count is null)
    or (approval_basis = 'chair_before_all_signatures' and status = 'approved' and chair_approved_by_user_id is not null
      and char_length(btrim(chair_approval_reason)) >= 5
      and chair_approval_signed_count * 2 >= chair_approval_total_count and chair_approval_signed_count < chair_approval_total_count));

alter table qarar_minutes.minute_return_requests drop constraint minute_return_requests_status_check;
alter table qarar_minutes.minute_return_requests add constraint minute_return_requests_status_check
  check (status in ('pending','accepted','rejected','superseded','cancelled'));

-- The facts the chair's early approval depends on, for the caller.
create function qarar_minutes.early_approval_state(p_minute_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog
as $$
  with mm as (
    select mm.id, mm.organization_id, m.governance_unit_id
    from qarar_minutes.meeting_minutes mm join qarar_meetings.meetings m on m.id = mm.meeting_id
    where mm.id = p_minute_id and mm.organization_id = qarar_iam.current_organization_id()
  ), leaders as (
    select ms.user_id, r.code
    from mm
    join qarar_iam.memberships ms on ms.organization_id = mm.organization_id and ms.governance_unit_id = mm.governance_unit_id
    join qarar_iam.roles r on r.id = ms.role_id and r.organization_id = ms.organization_id
    where ms.membership_status = 'active' and r.is_active
      and ms.start_date <= current_date and (ms.end_date is null or ms.end_date >= current_date)
      and r.code in ('council_chair','council_rapporteur')
  ), a as (
    select ma.user_id, ma.approval_status = 'approved' as signed
    from qarar_minutes.minute_approvals ma join mm on mm.id = ma.minute_id
  ), s as (
    select (select count(*) from a)::int as total,
      (select count(*) from a where signed)::int as signed,
      exists (select 1 from a where signed and user_id = auth.uid()) as viewer_signed,
      exists (select 1 from a join leaders l on l.user_id = a.user_id and l.code = 'council_rapporteur' where a.signed) as rapporteur_signed,
      (select count(distinct a.user_id) from a join leaders l on l.user_id = a.user_id where not a.signed)::int as leaders_pending,
      (select count(*) from qarar_minutes.minute_return_requests rr where rr.minute_id = p_minute_id and rr.status = 'pending')::int as pending_returns
  )
  select jsonb_build_object('total', total, 'signed', signed, 'needed', ceil(total / 2.0)::int,
    'viewer_signed', viewer_signed, 'rapporteur_signed', rapporteur_signed, 'leaders_pending', leaders_pending,
    'pending_returns', pending_returns,
    'can_approve', exists (select 1 from mm) and qarar_iam.has_unit_role_code((select governance_unit_id from mm), array['council_chair'])
      and viewer_signed and rapporteur_signed and leaders_pending = 0 and total > signed and signed * 2 >= total and pending_returns = 0)
  from s
$$;

create function qarar_minutes.approve_minutes_before_all_signatures(p_meeting_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_min qarar_minutes.meeting_minutes%rowtype;
  v_s jsonb;
  v_release jsonb;
  v_unsigned uuid[];
begin
  select * into v_m from qarar_meetings.meetings
  where id=p_meeting_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception 'الاجتماع غير موجود.' using errcode='P0002'; end if;
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair']) then
    raise exception 'اعتماد المحضر قبل اكتمال التوقيعات صلاحية رئيس المجلس.' using errcode='42501', detail='minutes.approve.before_all_signatures denied';
  end if;
  if char_length(btrim(coalesce(p_reason,''))) < 5 then
    raise exception 'اكتب سبب الاعتماد قبل اكتمال التوقيعات بما لا يقل عن 5 أحرف.' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('meeting-minutes-sync:' || v_m.id::text, 0));
  select * into v_min from qarar_minutes.meeting_minutes where meeting_id=v_m.id for update;
  if v_min.id is null then raise exception 'لا يوجد محضر لهذا الاجتماع.' using errcode='P0002'; end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_min.updated_at then
    raise exception 'تم تحديث المحضر؛ أعد تحميله.' using errcode='PT409';
  end if;
  if v_min.status <> 'ready_for_approval' or v_min.final_content_hash is null then
    raise exception 'المحضر ليس بانتظار المصادقة.' using errcode='23514';
  end if;
  perform 1 from qarar_minutes.minute_approvals where minute_id=v_min.id for update;
  v_s := qarar_minutes.early_approval_state(v_min.id);
  if not (v_s->>'viewer_signed')::boolean then
    raise exception 'وقّع المحضر أولاً ثم اعتمده.' using errcode='23514';
  end if;
  if not (v_s->>'rapporteur_signed')::boolean or (v_s->>'leaders_pending')::int > 0 then
    raise exception 'لا يُعتمد المحضر قبل توقيع مقرر المجلس.' using errcode='23514';
  end if;
  if (v_s->>'signed')::int * 2 < (v_s->>'total')::int then
    raise exception 'وقّع % من % حاضراً؛ يلزم توقيع % على الأقل قبل الاعتماد.', v_s->>'signed', v_s->>'total', v_s->>'needed' using errcode='23514';
  end if;
  if (v_s->>'signed')::int >= (v_s->>'total')::int then
    raise exception 'اكتملت التوقيعات؛ المحضر يُعتمد بها.' using errcode='23514';
  end if;
  if (v_s->>'pending_returns')::int > 0 then
    raise exception 'يوجد طلب إعادة قيد النظر؛ ابتّ فيه قبل اعتماد المحضر.' using errcode='23514';
  end if;

  update qarar_minutes.meeting_minutes
  set status='approved', approved_at=clock_timestamp(), approval_basis='chair_before_all_signatures',
      chair_approved_by_user_id=auth.uid(), chair_approval_reason=btrim(p_reason),
      chair_approval_signed_count=(v_s->>'signed')::int, chair_approval_total_count=(v_s->>'total')::int
  where id=v_min.id;
  update qarar_meetings.meetings set status='closed' where id=v_m.id;
  insert into qarar_meetings.meeting_status_history(organization_id,meeting_id,from_status,to_status,changed_by_user_id,change_reason)
  values(v_m.organization_id,v_m.id,v_m.status,'closed',auth.uid(),
    'اعتماد رئيس المجلس للمحضر قبل اكتمال التوقيعات ('||(v_s->>'signed')||' من '||(v_s->>'total')||'): '||btrim(p_reason));
  v_release := qarar_meetings.release_approved_agenda_topics_after_minutes(v_m.id, auth.uid());

  select array_agg(user_id) into v_unsigned from qarar_minutes.minute_approvals where minute_id=v_min.id and approval_status<>'approved';
  perform qarar_minutes.notify_minutes_users(v_m.organization_id, v_m.id, v_unsigned,
    'اعتُمد المحضر قبل اكتمال التوقيعات',
    'اعتمد رئيس المجلس محضر «'||v_m.title_ar||'». ما زال بإمكانك توقيعه.',
    'minutes_chair_approval', v_min.id, 'minutes-chair-approval:'||v_min.id);
  perform qarar_audit.append_audit_log(v_m.organization_id,'minutes.approve.before_all_signatures','meeting_minutes',v_min.id,
    jsonb_build_object('meeting_id',v_m.id,'reason',btrim(p_reason),'signed',(v_s->>'signed')::int,'total',(v_s->>'total')::int,
      'unsigned_user_ids',to_jsonb(v_unsigned),'content_hash',v_min.final_content_hash,'topic_release',v_release));
  return jsonb_build_object('minute_id',v_min.id,'meeting_id',v_m.id,'status','approved','meeting_closed',true,
    'signed',(v_s->>'signed')::int,'total',(v_s->>'total')::int,'topic_release',v_release);
end;
$$;

create function qarar_minutes.cancel_minutes_return_request(p_request_id uuid, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_r qarar_minutes.minute_return_requests%rowtype;
  v_m qarar_meetings.meetings%rowtype;
  v_leaders uuid[];
begin
  select * into v_r from qarar_minutes.minute_return_requests
  where id=p_request_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_r.id is null then raise exception 'طلب الإعادة غير موجود.' using errcode='P0002'; end if;
  if v_r.requested_by_user_id <> auth.uid() then
    raise exception 'يسحب طلب الإعادة مقدّمه فقط.' using errcode='42501', detail='minutes.return.cancel denied';
  end if;
  if v_r.status <> 'pending' then raise exception 'حُسم طلب الإعادة مسبقًا.' using errcode='23514'; end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_r.updated_at then
    raise exception 'تم تحديث طلب الإعادة؛ أعد التحميل.' using errcode='PT409';
  end if;
  update qarar_minutes.minute_return_requests
  set status='cancelled', decided_by_user_id=auth.uid(), decided_at=clock_timestamp() where id=v_r.id;
  select * into v_m from qarar_meetings.meetings where id=v_r.meeting_id;
  select array_agg(distinct ms.user_id) into v_leaders
  from qarar_iam.memberships ms
  join qarar_iam.roles r on r.id=ms.role_id and r.organization_id=ms.organization_id
  where ms.organization_id=v_m.organization_id and ms.governance_unit_id=v_m.governance_unit_id
    and ms.membership_status='active' and r.is_active
    and ms.start_date <= current_date and (ms.end_date is null or ms.end_date >= current_date)
    and r.code in ('council_chair','council_rapporteur') and ms.user_id <> auth.uid();
  perform qarar_minutes.notify_minutes_users(v_m.organization_id, v_m.id, v_leaders,
    'سُحب طلب إعادة المحضر',
    coalesce((select full_name_ar from qarar_iam.users where id=auth.uid()),'عضو')||' سحب طلبه لإعادة المحضر.',
    'minute_return_request', v_r.id, 'minutes-return-cancel:'||v_r.id);
  perform qarar_audit.append_audit_log(v_r.organization_id,'minutes.return.cancel','minute_return_requests',v_r.id,
    jsonb_build_object('minute_id',v_r.minute_id));
  return jsonb_build_object('request_id',v_r.id,'status','cancelled','meeting_id',v_r.meeting_id);
end;
$$;

-- Signing: unchanged, except that a pending attendee may sign after the chair's approval before all signatures.
CREATE OR REPLACE FUNCTION qarar_minutes.sign_meeting_minutes_approval(p_approval_id uuid, p_signature_strokes jsonb, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_a qarar_minutes.minute_approvals%rowtype;
  v_min qarar_minutes.meeting_minutes%rowtype;
  v_pending int;
  v_signature_hash text;
  v_release_result jsonb := null;
  v_late boolean;
begin
  if p_signature_strokes is null or jsonb_typeof(p_signature_strokes) <> 'array' or jsonb_array_length(p_signature_strokes) < 1 then
    raise exception 'ارسم توقيعك داخل المربع قبل المصادقة.' using errcode = '22023';
  end if;
  if length(p_signature_strokes::text) > 150000 then
    raise exception 'بيانات التوقيع أكبر من الحد المسموح.' using errcode = '22023';
  end if;

  select *
    into v_a
  from qarar_minutes.minute_approvals
  where id = p_approval_id
    and organization_id = qarar_iam.current_organization_id()
  for update;

  if v_a.id is null or v_a.user_id <> auth.uid() then
    raise exception 'طلب المصادقة غير متاح لهذا المستخدم.' using errcode = '42501';
  end if;
  if v_a.approval_status <> 'pending' then
    raise exception 'تم حسم طلب المصادقة مسبقًا.' using errcode = '23514';
  end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_a.updated_at then
    raise exception 'تم تحديث طلب المصادقة؛ أعد التحميل.' using errcode = 'PT409';
  end if;

  select *
    into v_min
  from qarar_minutes.meeting_minutes
  where id = v_a.minute_id
  for update;

  -- After the chair approved before all signatures, an attendee who had not signed may still sign; the approval stands as it is.
  v_late := v_min.status = 'approved' and v_min.approval_basis = 'chair_before_all_signatures';
  if v_min.final_content_hash is null or not (v_min.status = 'ready_for_approval' or v_late) then
    raise exception 'نسخة المحضر النهائية غير متاحة للمصادقة.' using errcode = '23514';
  end if;

  v_signature_hash := encode(extensions.digest(convert_to(p_signature_strokes::text || v_min.final_content_hash || auth.uid()::text, 'UTF8'), 'sha256'), 'hex');

  update qarar_minutes.minute_approvals
     set approval_status = 'approved',
         signature_strokes = p_signature_strokes,
         signature_hash = v_signature_hash,
         signed_content_hash = v_min.final_content_hash,
         signed_at = clock_timestamp(),
         resolved_at = clock_timestamp(),
         notes = null
   where id = v_a.id;

  select count(*)
    into v_pending
  from qarar_minutes.minute_approvals
  where minute_id = v_min.id
    and approval_status <> 'approved';

  if v_pending = 0 and not v_late then
    update qarar_minutes.meeting_minutes
       set status = 'approved',
           approved_at = clock_timestamp()
     where id = v_min.id;

    update qarar_meetings.meetings
       set status = 'closed'
     where id = v_min.meeting_id;

    insert into qarar_meetings.meeting_status_history(
      organization_id,
      meeting_id,
      from_status,
      to_status,
      changed_by_user_id,
      change_reason
    ) values (
      v_a.organization_id,
      v_min.meeting_id,
      'waiting_for_approval',
      'closed',
      auth.uid(),
      'اكتمال توقيعات جميع الحاضرين على المحضر النهائي'
    );

    v_release_result := qarar_meetings.release_approved_agenda_topics_after_minutes(v_min.meeting_id, auth.uid());
  end if;

  perform qarar_audit.append_audit_log(
    v_a.organization_id,
    case when v_late then 'minutes.approval.sign_late' else 'minutes.approval.sign' end,
    'minute_approvals',
    v_a.id,
    jsonb_build_object(
      'minute_id', v_min.id,
      'content_hash', v_min.final_content_hash,
      'signature_hash', v_signature_hash,
      'topic_release', v_release_result
    )
  );

  return jsonb_build_object(
    'approval_id', v_a.id,
    'decision', 'approve',
    'remaining', v_pending,
    'meeting_closed', v_pending = 0 and not v_late,
    'late', v_late,
    'topic_release', v_release_result
  );
end
$function$;

-- Same reader, plus the early-approval facts, the approving chair's name and whether a request can be cancelled.
create or replace function qarar_minutes.get_meeting_minutes(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog'
as $function$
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
          'can_request_return', ma.user_id = auth.uid() and mm.status = 'ready_for_approval'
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

create function api_v2.approve_minutes_before_all_signatures_v2(p_meeting_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_minutes.approve_minutes_before_all_signatures($1,$2,$3)$$;
create function api_v2.cancel_minutes_return_request_v2(p_request_id uuid, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_minutes.cancel_minutes_return_request($1,$2)$$;

do $owners$
declare f text;
begin
  foreach f in array array[
    'qarar_minutes.early_approval_state(uuid)',
    'qarar_minutes.approve_minutes_before_all_signatures(uuid,text,timestamptz)',
    'qarar_minutes.cancel_minutes_return_request(uuid,timestamptz)'] loop
    execute format('alter function %s owner to qarar_minutes_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'api_v2.approve_minutes_before_all_signatures_v2(uuid,text,timestamptz)',
    'api_v2.cancel_minutes_return_request_v2(uuid,timestamptz)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end
$owners$;
grant execute on function qarar_minutes.approve_minutes_before_all_signatures(uuid,text,timestamptz),
  qarar_minutes.cancel_minutes_return_request(uuid,timestamptz) to qarar_api_executor;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'minutes','qarar_minutes',false
from pg_proc p
where p.oid in (
  'qarar_minutes.early_approval_state(uuid)'::regprocedure,
  'qarar_minutes.approve_minutes_before_all_signatures(uuid,text,timestamptz)'::regprocedure,
  'qarar_minutes.cancel_minutes_return_request(uuid,timestamptz)'::regprocedure)
on conflict(function_oid) do nothing;

insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
  ('v2','approve_minutes_before_all_signatures_v2','qarar_minutes','approve_minutes_before_all_signatures','p_meeting_id uuid, p_reason text, p_expected_updated_at timestamp with time zone','minutes','authenticated'),
  ('v2','cancel_minutes_return_request_v2','qarar_minutes','cancel_minutes_return_request','p_request_id uuid, p_expected_updated_at timestamp with time zone','minutes','authenticated')
on conflict(api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
