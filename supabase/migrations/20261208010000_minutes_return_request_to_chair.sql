-- A signer's «إعادة» no longer sends the minutes back by itself and no longer deletes the signatures given.
-- It files a reasoned request that the council chair accepts or rejects. The chair or the rapporteur may
-- withdraw the minutes for editing directly. A withdrawn version keeps its text, its hash and every signature
-- request (drawn strokes included) in minute_versions / minute_version_approvals. The withdrawn final text
-- becomes the draft, so the editor shows what is being corrected.
-- Owner decision (8 December 2026). Impact map: docs/engineering/impact/MINUTES_RETURN_REQUEST_TO_CHAIR_20261208_AR.md
begin;

create table qarar_minutes.minute_return_requests (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  minute_id uuid not null references qarar_minutes.meeting_minutes(id) on delete restrict,
  meeting_id uuid not null references qarar_meetings.meetings(id) on delete restrict,
  approval_id uuid not null,
  requested_by_user_id uuid not null references qarar_iam.users(id) on delete restrict,
  reason text not null check (char_length(btrim(reason)) >= 5),
  content_hash text not null,
  status text not null default 'pending' check (status in ('pending','accepted','rejected','superseded')),
  decided_by_user_id uuid references qarar_iam.users(id) on delete restrict,
  decision_note text,
  decided_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint minute_return_requests_decision_check check (
    (status = 'pending' and decided_at is null and decided_by_user_id is null)
    or (status <> 'pending' and decided_at is not null)),
  constraint minute_return_requests_rejection_note_check check (
    status <> 'rejected' or char_length(btrim(coalesce(decision_note,''))) >= 5)
);
create unique index minute_return_requests_one_pending_per_signer
  on qarar_minutes.minute_return_requests(minute_id, requested_by_user_id) where status = 'pending';
create index minute_return_requests_minute_idx on qarar_minutes.minute_return_requests(minute_id, created_at desc);
create trigger set_minute_return_requests_updated_at before update on qarar_minutes.minute_return_requests
  for each row execute function qarar_core.set_updated_at();

create table qarar_minutes.minute_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  minute_id uuid not null references qarar_minutes.meeting_minutes(id) on delete restrict,
  version_no integer not null check (version_no > 0),
  content_final text not null,
  final_content_hash text not null,
  submitted_at timestamptz,
  submitted_by_user_id uuid references qarar_iam.users(id) on delete restrict,
  withdrawn_at timestamptz not null default clock_timestamp(),
  withdrawn_by_user_id uuid not null references qarar_iam.users(id) on delete restrict,
  withdrawal_reason text not null check (char_length(btrim(withdrawal_reason)) >= 5),
  withdrawal_kind text not null check (withdrawal_kind in ('chair_accepted_request','withdrawn_for_edit')),
  return_request_id uuid references qarar_minutes.minute_return_requests(id) on delete restrict,
  unique (minute_id, version_no)
);

-- One row per signature request of a withdrawn version, with its original id.
create table qarar_minutes.minute_version_approvals (
  id uuid primary key,
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  version_id uuid not null references qarar_minutes.minute_versions(id) on delete restrict,
  minute_id uuid not null references qarar_minutes.meeting_minutes(id) on delete restrict,
  user_id uuid not null references qarar_iam.users(id) on delete restrict,
  membership_id uuid,
  approval_status text not null,
  notes text,
  resolved_at timestamptz,
  signed_at timestamptz,
  signature_strokes jsonb,
  signature_hash text,
  signed_content_hash text,
  requested_at timestamptz not null,
  archived_at timestamptz not null default clock_timestamp()
);
create index minute_version_approvals_version_idx on qarar_minutes.minute_version_approvals(version_id);

alter table qarar_minutes.minute_return_requests enable row level security;
alter table qarar_minutes.minute_versions enable row level security;
alter table qarar_minutes.minute_version_approvals enable row level security;
revoke all on qarar_minutes.minute_return_requests, qarar_minutes.minute_versions, qarar_minutes.minute_version_approvals
  from public, anon, authenticated, service_role;
grant select, insert, update on qarar_minutes.minute_return_requests to qarar_minutes_executor;
grant select, insert on qarar_minutes.minute_versions, qarar_minutes.minute_version_approvals to qarar_minutes_executor;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view) values
  ('minute_return_requests','minutes',false), ('minute_versions','minutes',false), ('minute_version_approvals','minutes',false)
on conflict do nothing;

-- In-app notice for each recipient, linked to the minutes screen.
create function qarar_minutes.notify_minutes_users(p_org uuid, p_meeting_id uuid, p_users uuid[], p_title text, p_body text,
  p_source_type text, p_source_id uuid, p_dedupe text)
returns void language plpgsql security definer set search_path=pg_catalog
as $$
declare v_user uuid;
begin
  foreach v_user in array coalesce(p_users, '{}'::uuid[]) loop
    perform qarar_governance.push_user_notification(p_org, v_user, 'meeting', p_title, p_body,
      '/admin/meetings/'||p_meeting_id||'/minutes', p_source_type, p_source_id, p_dedupe||':'||v_user);
  end loop;
end;
$$;

-- Archive the version under signature with every signature request, and return the minutes to drafting.
-- Callers hold the meeting and minutes row locks and have checked the actor.
create function qarar_minutes.withdraw_minutes_version(p_minute_id uuid, p_reason text, p_kind text, p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_min qarar_minutes.meeting_minutes%rowtype;
  v_m qarar_meetings.meetings%rowtype;
  v_version_id uuid;
  v_version_no integer;
  v_recipients uuid[];
begin
  select * into v_min from qarar_minutes.meeting_minutes where id=p_minute_id for update;
  select * into v_m from qarar_meetings.meetings where id=v_min.meeting_id for update;
  perform pg_advisory_xact_lock(hashtextextended('meeting-minutes-sync:' || v_m.id::text, 0));
  if v_min.status <> 'ready_for_approval' or v_m.status <> 'waiting_for_approval' or v_min.final_content_hash is null then
    raise exception 'المحضر ليس بانتظار المصادقة، فلا يُسحب.' using errcode='23514';
  end if;

  select coalesce(max(version_no),0)+1 into v_version_no from qarar_minutes.minute_versions where minute_id=v_min.id;
  insert into qarar_minutes.minute_versions(organization_id,minute_id,version_no,content_final,final_content_hash,
    submitted_at,submitted_by_user_id,withdrawn_by_user_id,withdrawal_reason,withdrawal_kind,return_request_id)
  values(v_min.organization_id,v_min.id,v_version_no,v_min.content_final,v_min.final_content_hash,
    v_min.reviewed_at,v_min.reviewed_by_user_id,auth.uid(),btrim(p_reason),p_kind,p_request_id)
  returning id into v_version_id;

  insert into qarar_minutes.minute_version_approvals(id,organization_id,version_id,minute_id,user_id,membership_id,
    approval_status,notes,resolved_at,signed_at,signature_strokes,signature_hash,signed_content_hash,requested_at)
  select a.id,a.organization_id,v_version_id,a.minute_id,a.user_id,a.membership_id,
    a.approval_status,a.notes,a.resolved_at,a.signed_at,a.signature_strokes,a.signature_hash,a.signed_content_hash,a.created_at
  from qarar_minutes.minute_approvals a where a.minute_id=v_min.id;

  select array_agg(a.user_id) into v_recipients from qarar_minutes.minute_approvals a
  where a.minute_id=v_min.id and a.user_id <> auth.uid();
  -- The archived rows above are the record; the live requests belong to a text no longer under signature.
  delete from qarar_minutes.minute_approvals where minute_id=v_min.id;

  update qarar_minutes.meeting_minutes
  set status='draft', content_draft=v_min.content_final, content_final=null
  where id=v_min.id;

  update qarar_meetings.meetings set status='waiting_for_minutes' where id=v_m.id;
  insert into qarar_meetings.meeting_status_history(organization_id,meeting_id,from_status,to_status,changed_by_user_id,change_reason)
  values(v_m.organization_id,v_m.id,'waiting_for_approval','waiting_for_minutes',auth.uid(),btrim(p_reason));

  update qarar_minutes.minute_return_requests
  set status='superseded', decided_by_user_id=auth.uid(), decided_at=clock_timestamp(), decision_note='سُحب المحضر للتعديل.'
  where minute_id=v_min.id and status='pending' and id is distinct from p_request_id;

  perform qarar_minutes.notify_minutes_users(v_m.organization_id, v_m.id, v_recipients,
    'سُحب المحضر للتعديل',
    coalesce(v_m.title_ar,'الاجتماع')||': '||btrim(p_reason)||' — سيصلك طلب توقيع على النسخة المعدلة.',
    'minute_version', v_version_id, 'minutes-withdrawn:'||v_version_id);
  perform qarar_audit.append_audit_log(v_m.organization_id,'minutes.withdraw','meeting_minutes',v_min.id,
    jsonb_build_object('version_no',v_version_no,'kind',p_kind,'return_request_id',p_request_id,'reason',btrim(p_reason),
      'signatures_archived',(select count(*) from qarar_minutes.minute_version_approvals where version_id=v_version_id and approval_status='approved')));
  return jsonb_build_object('minute_id',v_min.id,'meeting_id',v_m.id,'status','draft','version_no',v_version_no);
end;
$$;

create function qarar_minutes.request_minutes_return(p_approval_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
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
$$;

create function qarar_minutes.decide_minutes_return_request(p_request_id uuid, p_decision text, p_note text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_r qarar_minutes.minute_return_requests%rowtype;
  v_m qarar_meetings.meetings%rowtype;
  v_min qarar_minutes.meeting_minutes%rowtype;
begin
  if p_decision not in ('accept','reject') then raise exception 'قرار طلب الإعادة غير صحيح.' using errcode='22023'; end if;
  select * into v_r from qarar_minutes.minute_return_requests
  where id=p_request_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_r.id is null then raise exception 'طلب الإعادة غير موجود.' using errcode='P0002'; end if;
  select * into v_m from qarar_meetings.meetings where id=v_r.meeting_id for update;
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair']) then
    raise exception 'يقرر طلب إعادة المحضر رئيس المجلس.' using errcode='42501', detail='minutes.return.decide denied';
  end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_r.updated_at then
    raise exception 'تم تحديث طلب الإعادة؛ أعد التحميل.' using errcode='PT409';
  end if;
  if v_r.status <> 'pending' then raise exception 'حُسم طلب الإعادة مسبقًا.' using errcode='23514'; end if;

  if p_decision='reject' then
    if char_length(btrim(coalesce(p_note,''))) < 5 then
      raise exception 'اكتب سبب رفض الطلب بما لا يقل عن 5 أحرف.' using errcode='22023';
    end if;
    update qarar_minutes.minute_return_requests
    set status='rejected', decided_by_user_id=auth.uid(), decided_at=clock_timestamp(), decision_note=btrim(p_note)
    where id=v_r.id;
    perform qarar_minutes.notify_minutes_users(v_m.organization_id, v_m.id, array[v_r.requested_by_user_id],
      'رُفض طلب إعادة المحضر', btrim(p_note), 'minute_return_request', v_r.id, 'minutes-return-decision:'||v_r.id);
  else
    select * into v_min from qarar_minutes.meeting_minutes where id=v_r.minute_id for update;
    if v_min.status <> 'ready_for_approval' or v_min.final_content_hash is distinct from v_r.content_hash then
      raise exception 'تغيّرت نسخة المحضر بعد تقديم الطلب؛ أعد التحميل.' using errcode='23514';
    end if;
    update qarar_minutes.minute_return_requests
    set status='accepted', decided_by_user_id=auth.uid(), decided_at=clock_timestamp(), decision_note=nullif(btrim(coalesce(p_note,'')),'')
    where id=v_r.id;
    perform qarar_minutes.withdraw_minutes_version(v_r.minute_id, v_r.reason, 'chair_accepted_request', v_r.id);
    perform qarar_minutes.notify_minutes_users(v_m.organization_id, v_m.id, array[v_r.requested_by_user_id],
      'قُبل طلب إعادة المحضر', 'عاد المحضر إلى المقرر لاستكماله.', 'minute_return_request', v_r.id, 'minutes-return-decision:'||v_r.id);
  end if;
  perform qarar_audit.append_audit_log(v_r.organization_id,'minutes.return.decide','minute_return_requests',v_r.id,
    jsonb_build_object('decision',p_decision,'note',nullif(btrim(coalesce(p_note,'')),'')));
  return jsonb_build_object('request_id',v_r.id,'decision',p_decision,'meeting_id',v_m.id);
end;
$$;

create function qarar_minutes.withdraw_minutes_for_edit(p_meeting_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_min qarar_minutes.meeting_minutes%rowtype;
begin
  select * into v_m from qarar_meetings.meetings
  where id=p_meeting_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception 'الاجتماع غير موجود.' using errcode='P0002'; end if;
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair','council_rapporteur']) then
    raise exception 'يسحب المحضر للتعديل رئيس المجلس أو مقرره.' using errcode='42501', detail='minutes.withdraw denied';
  end if;
  if char_length(btrim(coalesce(p_reason,''))) < 5 then
    raise exception 'اكتب سبب سحب المحضر بما لا يقل عن 5 أحرف.' using errcode='22023';
  end if;
  select * into v_min from qarar_minutes.meeting_minutes where meeting_id=v_m.id for update;
  if v_min.id is null then raise exception 'لا يوجد محضر لهذا الاجتماع.' using errcode='P0002'; end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_min.updated_at then
    raise exception 'تم تحديث المحضر؛ أعد تحميله.' using errcode='PT409';
  end if;
  return qarar_minutes.withdraw_minutes_version(v_min.id, p_reason, 'withdrawn_for_edit', null);
end;
$$;

-- «إعادة» through the frozen v1 contract files a request; approval is unchanged.
create or replace function qarar_minutes.respond_meeting_minutes_approval(p_approval_id uuid, p_decision text, p_notes text, p_expected_updated_at timestamp with time zone)
returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare v_a qarar_minutes.minute_approvals%rowtype; v_min qarar_minutes.meeting_minutes%rowtype; v_pending int;
begin
  if p_decision not in('approve','return') then raise exception 'قرار المصادقة غير صحيح.' using errcode='22023'; end if;
  if p_decision='return' then
    return qarar_minutes.request_minutes_return(p_approval_id,p_notes,p_expected_updated_at)
      || jsonb_build_object('approval_id',p_approval_id,'decision','return');
  end if;
  select * into v_a from qarar_minutes.minute_approvals where id=p_approval_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_a.id is null or v_a.user_id<>auth.uid() then raise exception 'طلب المصادقة غير متاح لهذا المستخدم.' using errcode='42501'; end if;
  if v_a.approval_status<>'pending' then raise exception 'تم حسم طلب المصادقة مسبقًا.' using errcode='23514'; end if;
  if p_expected_updated_at is null or p_expected_updated_at<>v_a.updated_at then raise exception 'تم تحديث طلب المصادقة؛ أعد التحميل.' using errcode='PT409'; end if;
  select * into v_min from qarar_minutes.meeting_minutes where id=v_a.minute_id for update;
  update qarar_minutes.minute_approvals set approval_status='approved',
    notes=nullif(btrim(coalesce(p_notes,'')),''),resolved_at=clock_timestamp() where id=v_a.id;
  select count(*) into v_pending from qarar_minutes.minute_approvals where minute_id=v_min.id and approval_status<>'approved';
  if v_pending=0 then
    update qarar_minutes.meeting_minutes set status='approved',approved_at=clock_timestamp() where id=v_min.id;
    update qarar_meetings.meetings set status='closed' where id=v_min.meeting_id;
    insert into qarar_meetings.meeting_status_history(organization_id,meeting_id,from_status,to_status,changed_by_user_id,change_reason)
    values(v_a.organization_id,v_min.meeting_id,'waiting_for_approval','closed',auth.uid(),'اكتمال مصادقات المحضر');
  end if;
  perform qarar_audit.append_audit_log(v_a.organization_id,'minutes.approval.respond','minute_approvals',v_a.id,jsonb_build_object('decision',p_decision,'notes',p_notes));
  return jsonb_build_object('approval_id',v_a.id,'decision',p_decision);
end $function$;

-- Same reader, plus the return requests, the viewer's chair/withdraw rights and the withdrawn versions count.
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
          'can_decide', v_is_chair and rr.status = 'pending' and mm.status = 'ready_for_approval'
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

create function api_v2.request_minutes_return_v2(p_approval_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_minutes.request_minutes_return($1,$2,$3)$$;
create function api_v2.decide_minutes_return_request_v2(p_request_id uuid, p_decision text, p_note text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_minutes.decide_minutes_return_request($1,$2,$3,$4)$$;
create function api_v2.withdraw_minutes_for_edit_v2(p_meeting_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_minutes.withdraw_minutes_for_edit($1,$2,$3)$$;

do $owners$
declare f text;
begin
  foreach f in array array[
    'qarar_minutes.notify_minutes_users(uuid,uuid,uuid[],text,text,text,uuid,text)',
    'qarar_minutes.withdraw_minutes_version(uuid,text,text,uuid)',
    'qarar_minutes.request_minutes_return(uuid,text,timestamptz)',
    'qarar_minutes.decide_minutes_return_request(uuid,text,text,timestamptz)',
    'qarar_minutes.withdraw_minutes_for_edit(uuid,text,timestamptz)'] loop
    execute format('alter function %s owner to qarar_minutes_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'api_v2.request_minutes_return_v2(uuid,text,timestamptz)',
    'api_v2.decide_minutes_return_request_v2(uuid,text,text,timestamptz)',
    'api_v2.withdraw_minutes_for_edit_v2(uuid,text,timestamptz)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end
$owners$;
grant execute on function qarar_minutes.request_minutes_return(uuid,text,timestamptz),
  qarar_minutes.decide_minutes_return_request(uuid,text,text,timestamptz),
  qarar_minutes.withdraw_minutes_for_edit(uuid,text,timestamptz) to qarar_api_executor;
grant execute on function qarar_iam.has_unit_role_code(uuid,text[]) to qarar_minutes_executor;
grant execute on function qarar_governance.push_user_notification(uuid,uuid,text,text,text,text,text,uuid,text) to qarar_minutes_executor;
grant select on qarar_meetings.meeting_status_history to qarar_minutes_executor;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'minutes','qarar_minutes',false
from pg_proc p
where p.oid in (
  'qarar_minutes.notify_minutes_users(uuid,uuid,uuid[],text,text,text,uuid,text)'::regprocedure,
  'qarar_minutes.withdraw_minutes_version(uuid,text,text,uuid)'::regprocedure,
  'qarar_minutes.request_minutes_return(uuid,text,timestamptz)'::regprocedure,
  'qarar_minutes.decide_minutes_return_request(uuid,text,text,timestamptz)'::regprocedure,
  'qarar_minutes.withdraw_minutes_for_edit(uuid,text,timestamptz)'::regprocedure)
on conflict(function_oid) do nothing;

insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
select 'minutes', n.nspname, p.proname, pg_get_function_identity_arguments(p.oid), v.rationale
from (values
  ('qarar_iam.has_unit_role_code(uuid,text[])'::regprocedure, 'The council chair decides return requests; the chair or rapporteur withdraws the minutes'),
  ('qarar_governance.push_user_notification(uuid,uuid,text,text,text,text,text,uuid,text)'::regprocedure, 'Return requests, their decisions and withdrawals notify the people concerned in-app')
) v(fn, rationale)
join pg_proc p on p.oid = v.fn
join pg_namespace n on n.oid = p.pronamespace
on conflict do nothing;
insert into qarar_architecture.module_table_read_allowlist(source_module,target_schema,table_name,rationale)
values ('minutes','qarar_meetings','meeting_status_history','Withdrawing the minutes records the meeting status change')
on conflict do nothing;

insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
  ('v2','request_minutes_return_v2','qarar_minutes','request_minutes_return','p_approval_id uuid, p_reason text, p_expected_updated_at timestamp with time zone','minutes','authenticated'),
  ('v2','decide_minutes_return_request_v2','qarar_minutes','decide_minutes_return_request','p_request_id uuid, p_decision text, p_note text, p_expected_updated_at timestamp with time zone','minutes','authenticated'),
  ('v2','withdraw_minutes_for_edit_v2','qarar_minutes','withdraw_minutes_for_edit','p_meeting_id uuid, p_reason text, p_expected_updated_at timestamp with time zone','minutes','authenticated')
on conflict(api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
