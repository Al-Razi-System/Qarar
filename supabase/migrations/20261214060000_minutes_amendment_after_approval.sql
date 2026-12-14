-- Approved minutes may be rewritten for a spelling, wording or language error, months after approval: the council
-- chair and rapporteur both sign the amendment, which the official file states on its first page. The original text,
-- every attendee signature and the fingerprint each signed are kept; each amendment keeps the text before and after.
-- Owner decision (14 December 2026), following the regulations of Yemeni private universities.
-- Impact map: docs/engineering/impact/MINUTES_AMENDMENT_AFTER_APPROVAL_20261214_AR.md
begin;

create table qarar_minutes.minute_amendments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  minute_id uuid not null references qarar_minutes.meeting_minutes(id) on delete restrict,
  meeting_id uuid not null references qarar_meetings.meetings(id) on delete restrict,
  amendment_no integer not null check (amendment_no > 0),
  amendment_kind text not null check (amendment_kind in ('spelling','wording','language')),
  reason text not null check (char_length(btrim(reason)) >= 10),
  content_before text not null,
  content_before_hash text not null,
  content_after text not null,
  status text not null default 'draft' check (status in ('draft','awaiting_signatures','applied','cancelled')),
  opened_by_user_id uuid not null references qarar_iam.users(id) on delete restrict,
  idempotency_key uuid not null,
  chair_user_id uuid references qarar_iam.users(id) on delete restrict,
  chair_signature_strokes jsonb,
  chair_signature_hash text,
  chair_signed_at timestamptz,
  rapporteur_user_id uuid references qarar_iam.users(id) on delete restrict,
  rapporteur_signature_strokes jsonb,
  rapporteur_signature_hash text,
  rapporteur_signed_at timestamptz,
  content_after_hash text,
  applied_at timestamptz,
  cancelled_by_user_id uuid references qarar_iam.users(id) on delete restrict,
  cancel_reason text,
  cancelled_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  unique (minute_id, amendment_no),
  unique (minute_id, idempotency_key),
  constraint minute_amendments_two_signers check (chair_user_id is null or rapporteur_user_id is null or chair_user_id <> rapporteur_user_id),
  constraint minute_amendments_applied_check check (status <> 'applied' or (applied_at is not null and chair_signed_at is not null
    and rapporteur_signed_at is not null and content_after_hash is not null)),
  constraint minute_amendments_cancelled_check check (status <> 'cancelled' or (cancelled_at is not null and char_length(btrim(coalesce(cancel_reason,''))) >= 5))
);
create unique index minute_amendments_one_open on qarar_minutes.minute_amendments(minute_id) where status in ('draft','awaiting_signatures');
create index minute_amendments_meeting_idx on qarar_minutes.minute_amendments(meeting_id, amendment_no);
create trigger set_minute_amendments_updated_at before update on qarar_minutes.minute_amendments
  for each row execute function qarar_core.set_updated_at();
alter table qarar_minutes.minute_amendments enable row level security;
revoke all on qarar_minutes.minute_amendments from public, anon, authenticated, service_role;
grant select, insert, update on qarar_minutes.minute_amendments to qarar_minutes_executor;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('minute_amendments', 'minutes', false) on conflict do nothing;

create function qarar_minutes.minutes_text_hash(p_text text) returns text
language sql immutable security definer set search_path = pg_catalog
as $$select encode(extensions.digest(convert_to(btrim(p_text), 'UTF8'), 'sha256'), 'hex')$$;

-- The chair or the rapporteur of the meeting's council. A role in another council gives nothing here.
create function qarar_minutes.minutes_amendment_role(p_unit_id uuid) returns text
language sql stable security definer set search_path = pg_catalog
as $$select case when qarar_iam.has_unit_role_code(p_unit_id, array['council_chair']) then 'chair'
                 when qarar_iam.has_unit_role_code(p_unit_id, array['council_rapporteur']) then 'rapporteur' end$$;

-- The chair and rapporteur of a council, to tell one that the other is waiting.
create function qarar_minutes.minutes_amendment_signers(p_org uuid, p_unit_id uuid) returns uuid[]
language sql stable security definer set search_path = pg_catalog
as $$select coalesce(array_agg(distinct m.user_id), '{}') from qarar_iam.memberships m join qarar_iam.roles r on r.id = m.role_id
  where m.organization_id = p_org and m.governance_unit_id = p_unit_id and m.membership_status = 'active' and r.is_active
    and r.code in ('council_chair','council_rapporteur') and (m.end_date is null or m.end_date >= current_date)$$;

create function qarar_minutes.start_minutes_amendment(p_meeting_id uuid, p_kind text, p_reason text, p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_actor uuid := auth.uid();
  v_m qarar_meetings.meetings%rowtype;
  v_min qarar_minutes.meeting_minutes%rowtype;
  v_existing qarar_minutes.minute_amendments%rowtype;
  v_id uuid;
  v_no integer;
begin
  if v_org is null or v_actor is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول لتعديل المحضر.'; end if;
  if p_idempotency_key is null then raise exception using errcode='22023', message='تعذر تأكيد العملية؛ أعد المحاولة.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = v_org;
  if v_m.id is null then raise exception using errcode='P0002', message='الاجتماع غير موجود.'; end if;
  if qarar_minutes.minutes_amendment_role(v_m.governance_unit_id) is null then
    raise exception using errcode='42501', message='تعديل المحضر المعتمد من اختصاص رئيس المجلس ومقرره.';
  end if;
  select * into v_min from qarar_minutes.meeting_minutes where meeting_id = v_m.id and organization_id = v_org for update;
  select * into v_existing from qarar_minutes.minute_amendments where minute_id = v_min.id and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then return jsonb_build_object('amendment_id', v_existing.id, 'idempotent_replay', true); end if;
  if v_min.id is null or v_min.status <> 'approved' or v_m.status not in ('closed','archived') or v_min.content_final is null then
    raise exception using errcode='55000', message='يُعدَّل المحضر بهذه الطريقة بعد اعتماده وإغلاق الاجتماع فقط.';
  end if;
  if p_kind is null or p_kind not in ('spelling','wording','language') then
    raise exception using errcode='22023', message='اختر نوع التعديل: إملائي أو صياغي أو لغوي.';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception using errcode='22023', message='اكتب سبب التعديل بوضوح في عشرة أحرف على الأقل.';
  end if;
  if exists (select 1 from qarar_minutes.minute_amendments where minute_id = v_min.id and status in ('draft','awaiting_signatures')) then
    raise exception using errcode='55000', message='على هذا المحضر تعديل مفتوح لم يُوقَّع بعد؛ أكمله أو ألغه أولاً.';
  end if;
  select coalesce(max(amendment_no), 0) + 1 into v_no from qarar_minutes.minute_amendments where minute_id = v_min.id;
  insert into qarar_minutes.minute_amendments(organization_id, minute_id, meeting_id, amendment_no, amendment_kind, reason,
    content_before, content_before_hash, content_after, opened_by_user_id, idempotency_key)
  values (v_org, v_min.id, v_m.id, v_no, p_kind, btrim(p_reason), v_min.content_final, v_min.final_content_hash,
    v_min.content_final, v_actor, p_idempotency_key)
  returning id into v_id;
  perform qarar_audit.append_audit_log(v_org, 'minutes.amendment.opened', 'minute_amendments', v_id,
    jsonb_build_object('meeting_id', v_m.id, 'minute_id', v_min.id, 'amendment_no', v_no, 'kind', p_kind, 'reason', btrim(p_reason)));
  return jsonb_build_object('amendment_id', v_id, 'amendment_no', v_no, 'idempotent_replay', false);
end $$;

-- Locks an open amendment the caller (the council chair or rapporteur) may act on.
create function qarar_minutes.lock_minutes_amendment(p_amendment_id uuid, p_expected_updated_at timestamptz)
returns qarar_minutes.minute_amendments language plpgsql security definer set search_path = pg_catalog as $$
declare v qarar_minutes.minute_amendments%rowtype;
begin
  select * into v from qarar_minutes.minute_amendments
  where id = p_amendment_id and organization_id = qarar_iam.current_organization_id() for update;
  if v.id is null then raise exception using errcode='P0002', message='التعديل غير موجود.'; end if;
  if qarar_minutes.minutes_amendment_role((select governance_unit_id from qarar_meetings.meetings where id = v.meeting_id)) is null then
    raise exception using errcode='42501', message='تعديل المحضر المعتمد من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v.status not in ('draft','awaiting_signatures') then
    raise exception using errcode='23514', message='هذا التعديل طُبّق أو أُلغي، فلا يُغيَّر.';
  end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v.updated_at then
    raise exception using errcode='PT409', message='تغيّر التعديل منذ فتحته؛ حدّث الصفحة ثم أعد المحاولة.';
  end if;
  return v;
end $$;

-- Any edit after a signature drops the signatures given: each signer signs the text as it finally stands.
create function qarar_minutes.save_minutes_amendment(p_amendment_id uuid, p_content text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v qarar_minutes.minute_amendments%rowtype; v_unit uuid; v_role text;
begin
  if qarar_iam.current_organization_id() is null or auth.uid() is null then
    raise exception using errcode='42501', message='يلزم تسجيل الدخول لتعديل المحضر.';
  end if;
  v := qarar_minutes.lock_minutes_amendment(p_amendment_id, p_expected_updated_at);
  v_unit := (select governance_unit_id from qarar_meetings.meetings where id = v.meeting_id);
  v_role := qarar_minutes.minutes_amendment_role(v_unit);
  if char_length(qarar_minutes.plain_minutes_text(coalesce(p_content, ''))) < 20 then
    raise exception using errcode='22023', message='نص المحضر المعدّل قصير جداً؛ لا يُفرَّغ المحضر.';
  end if;
  update qarar_minutes.minute_amendments
  set content_after = p_content, status = 'draft',
      chair_user_id = null, chair_signature_strokes = null, chair_signature_hash = null, chair_signed_at = null,
      rapporteur_user_id = null, rapporteur_signature_strokes = null, rapporteur_signature_hash = null, rapporteur_signed_at = null
  where id = v.id returning * into v;
  return jsonb_build_object('id', v.id, 'status', v.status, 'updated_at', v.updated_at);
end $$;

create function qarar_minutes.sign_minutes_amendment(p_amendment_id uuid, p_signature_strokes jsonb, p_confirm_no_substance boolean,
  p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_actor uuid := auth.uid();
  v qarar_minutes.minute_amendments%rowtype; v_unit uuid; v_role text;
  v_min qarar_minutes.meeting_minutes%rowtype;
  v_hash text; v_sig text; v_now timestamptz := clock_timestamp(); v_waiting uuid[];
begin
  if p_signature_strokes is null or jsonb_typeof(p_signature_strokes) <> 'array' or jsonb_array_length(p_signature_strokes) < 1 then
    raise exception using errcode='22023', message='ارسم توقيعك داخل المربع قبل التوقيع على التعديل.';
  end if;
  if length(p_signature_strokes::text) > 150000 then raise exception using errcode='22023', message='بيانات التوقيع أكبر من الحد المسموح.'; end if;
  if p_confirm_no_substance is distinct from true then
    raise exception using errcode='22023', message='أكّد أن التعديل إملائي أو صياغي أو لغوي ولا يغيّر ما أقرّه المجلس.';
  end if;
  v := qarar_minutes.lock_minutes_amendment(p_amendment_id, p_expected_updated_at);
  v_unit := (select governance_unit_id from qarar_meetings.meetings where id = v.meeting_id);
  v_role := qarar_minutes.minutes_amendment_role(v_unit);
  if btrim(v.content_after) = btrim(v.content_before) then
    raise exception using errcode='22023', message='لم يتغيّر نص المحضر بعد؛ عدّله قبل التوقيع.';
  end if;
  if (v_role = 'chair' and v.chair_signed_at is not null) or (v_role = 'rapporteur' and v.rapporteur_signed_at is not null)
     or v_actor in (v.chair_user_id, v.rapporteur_user_id) then
    raise exception using errcode='23514', message='وقّعت على هذا التعديل من قبل.';
  end if;
  v_hash := qarar_minutes.minutes_text_hash(v.content_after);
  v_sig := encode(extensions.digest(convert_to(p_signature_strokes::text || v_hash || v_actor::text, 'UTF8'), 'sha256'), 'hex');
  if v_role = 'chair' then
    update qarar_minutes.minute_amendments set chair_user_id = v_actor, chair_signature_strokes = p_signature_strokes,
      chair_signature_hash = v_sig, chair_signed_at = v_now, status = 'awaiting_signatures' where id = v.id returning * into v;
  else
    update qarar_minutes.minute_amendments set rapporteur_user_id = v_actor, rapporteur_signature_strokes = p_signature_strokes,
      rapporteur_signature_hash = v_sig, rapporteur_signed_at = v_now, status = 'awaiting_signatures' where id = v.id returning * into v;
  end if;

  if v.chair_signed_at is null or v.rapporteur_signed_at is null then
    v_waiting := array(select u from unnest(qarar_minutes.minutes_amendment_signers(v_org, v_unit)) u where u <> v_actor);
    perform qarar_minutes.notify_minutes_users(v_org, v.meeting_id, v_waiting, 'تعديل محضر بانتظار توقيعك',
      'وُقّع تعديل على محضر معتمد، وينتظر توقيعك ليصبح نافذاً.', 'minute_amendment', v.id, 'minute-amendment-sign:' || v.id);
    perform qarar_audit.append_audit_log(v_org, 'minutes.amendment.signed', 'minute_amendments', v.id,
      jsonb_build_object('role', v_role, 'content_hash', v_hash));
    return jsonb_build_object('id', v.id, 'status', v.status, 'updated_at', v.updated_at, 'applied', false);
  end if;

  -- Both signed: the amended text becomes the official text, if the minutes are still the ones it started from.
  select * into v_min from qarar_minutes.meeting_minutes where id = v.minute_id for update;
  if v_min.final_content_hash is distinct from v.content_before_hash then
    raise exception using errcode='PT409', message='تغيّر نص المحضر منذ فُتح التعديل؛ ألغِ التعديل وافتح غيره.';
  end if;
  update qarar_minutes.meeting_minutes set content_final = v.content_after where id = v_min.id;
  update qarar_minutes.minute_amendments set status = 'applied', applied_at = v_now, content_after_hash = v_hash
  where id = v.id returning * into v;
  perform qarar_audit.append_audit_log(v_org, 'minutes.amendment.applied', 'minute_amendments', v.id,
    jsonb_build_object('meeting_id', v.meeting_id, 'minute_id', v.minute_id, 'amendment_no', v.amendment_no, 'kind', v.amendment_kind,
      'reason', v.reason, 'content_before_hash', v.content_before_hash, 'content_after_hash', v_hash,
      'chair_user_id', v.chair_user_id, 'rapporteur_user_id', v.rapporteur_user_id));
  perform qarar_minutes.notify_minutes_users(v_org, v.meeting_id, array[v.chair_user_id, v.rapporteur_user_id, v.opened_by_user_id],
    'نُفِّذ تعديل المحضر', 'وقّع رئيس المجلس ومقرره التعديل، وأصبح نص المحضر المعدّل هو النص الرسمي.', 'minute_amendment', v.id,
    'minute-amendment-applied:' || v.id);
  return jsonb_build_object('id', v.id, 'status', v.status, 'updated_at', v.updated_at, 'applied', true);
end $$;

create function qarar_minutes.cancel_minutes_amendment(p_amendment_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v qarar_minutes.minute_amendments%rowtype; v_unit uuid; v_role text;
begin
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception using errcode='22023', message='اكتب سبب إلغاء التعديل.'; end if;
  v := qarar_minutes.lock_minutes_amendment(p_amendment_id, p_expected_updated_at);
  v_unit := (select governance_unit_id from qarar_meetings.meetings where id = v.meeting_id);
  v_role := qarar_minutes.minutes_amendment_role(v_unit);
  update qarar_minutes.minute_amendments set status = 'cancelled', cancelled_by_user_id = auth.uid(), cancel_reason = btrim(p_reason),
    cancelled_at = clock_timestamp() where id = v.id returning * into v;
  perform qarar_audit.append_audit_log(v.organization_id, 'minutes.amendment.cancelled', 'minute_amendments', v.id,
    jsonb_build_object('reason', btrim(p_reason)));
  return jsonb_build_object('id', v.id, 'status', v.status, 'updated_at', v.updated_at);
end $$;

-- Applied amendments are part of the official record: every reader of the minutes sees them. The open draft,
-- its text and its signatures, is for the chair and the rapporteur only.
create function qarar_minutes.get_minutes_amendments(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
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
        'chair_name_ar', cu.full_name_ar, 'chair_signed_at', a.chair_signed_at,
        'rapporteur_name_ar', ru.full_name_ar, 'rapporteur_signed_at', a.rapporteur_signed_at,
        'viewer_signed', auth.uid() in (a.chair_user_id, a.rapporteur_user_id),
        'viewer_slot_taken', (v_role = 'chair' and a.chair_signed_at is not null) or (v_role = 'rapporteur' and a.rapporteur_signed_at is not null))
      from qarar_minutes.minute_amendments a
      left join qarar_iam.users cu on cu.id = a.chair_user_id left join qarar_iam.users ru on ru.id = a.rapporteur_user_id
      where a.minute_id = v_min.id and a.status in ('draft','awaiting_signatures')) end,
    'applied', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'amendment_no', a.amendment_no, 'kind', a.amendment_kind, 'reason', a.reason,
        'applied_at', a.applied_at, 'chair_name_ar', cu.full_name_ar, 'chair_signed_at', a.chair_signed_at,
        'chair_signature_strokes', a.chair_signature_strokes, 'rapporteur_name_ar', ru.full_name_ar,
        'rapporteur_signed_at', a.rapporteur_signed_at, 'rapporteur_signature_strokes', a.rapporteur_signature_strokes,
        'content_after_hash', a.content_after_hash) order by a.amendment_no)
      from qarar_minutes.minute_amendments a
      join qarar_iam.users cu on cu.id = a.chair_user_id join qarar_iam.users ru on ru.id = a.rapporteur_user_id
      where a.minute_id = v_min.id and a.status = 'applied'), '[]'::jsonb));
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'qarar_minutes.minutes_text_hash(text)', 'qarar_minutes.minutes_amendment_role(uuid)', 'qarar_minutes.minutes_amendment_signers(uuid,uuid)',
    'qarar_minutes.start_minutes_amendment(uuid,text,text,uuid)', 'qarar_minutes.lock_minutes_amendment(uuid,timestamptz)',
    'qarar_minutes.save_minutes_amendment(uuid,text,timestamptz)', 'qarar_minutes.sign_minutes_amendment(uuid,jsonb,boolean,timestamptz)',
    'qarar_minutes.cancel_minutes_amendment(uuid,text,timestamptz)', 'qarar_minutes.get_minutes_amendments(uuid)'] loop
    execute format('alter function %s owner to qarar_minutes_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
end $$;
grant execute on function qarar_minutes.start_minutes_amendment(uuid,text,text,uuid), qarar_minutes.save_minutes_amendment(uuid,text,timestamptz),
  qarar_minutes.sign_minutes_amendment(uuid,jsonb,boolean,timestamptz), qarar_minutes.cancel_minutes_amendment(uuid,text,timestamptz),
  qarar_minutes.get_minutes_amendments(uuid) to qarar_api_executor;

create function api_v2.start_minutes_amendment_v2(p_meeting_id uuid, p_kind text, p_reason text, p_idempotency_key uuid)
returns jsonb language sql security definer set search_path = pg_catalog as $$select qarar_minutes.start_minutes_amendment($1,$2,$3,$4)$$;
create function api_v2.save_minutes_amendment_v2(p_amendment_id uuid, p_content text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path = pg_catalog as $$select qarar_minutes.save_minutes_amendment($1,$2,$3)$$;
create function api_v2.sign_minutes_amendment_v2(p_amendment_id uuid, p_signature_strokes jsonb, p_confirm_no_substance boolean, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path = pg_catalog as $$select qarar_minutes.sign_minutes_amendment($1,$2,$3,$4)$$;
create function api_v2.cancel_minutes_amendment_v2(p_amendment_id uuid, p_reason text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path = pg_catalog as $$select qarar_minutes.cancel_minutes_amendment($1,$2,$3)$$;
create function api_v2.get_minutes_amendments_v2(p_meeting_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$select qarar_minutes.get_minutes_amendments($1)$$;
do $$
declare f text;
begin
  foreach f in array array['api_v2.start_minutes_amendment_v2(uuid,text,text,uuid)', 'api_v2.save_minutes_amendment_v2(uuid,text,timestamptz)',
    'api_v2.sign_minutes_amendment_v2(uuid,jsonb,boolean,timestamptz)', 'api_v2.cancel_minutes_amendment_v2(uuid,text,timestamptz)',
    'api_v2.get_minutes_amendments_v2(uuid)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'minutes', 'qarar_minutes', false
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'qarar_minutes' and p.proname in ('minutes_text_hash','minutes_amendment_role','minutes_amendment_signers',
  'start_minutes_amendment','lock_minutes_amendment','save_minutes_amendment','sign_minutes_amendment','cancel_minutes_amendment','get_minutes_amendments')
on conflict (function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
  ('v2','start_minutes_amendment_v2','qarar_minutes','start_minutes_amendment','p_meeting_id uuid, p_kind text, p_reason text, p_idempotency_key uuid','minutes','authenticated'),
  ('v2','save_minutes_amendment_v2','qarar_minutes','save_minutes_amendment','p_amendment_id uuid, p_content text, p_expected_updated_at timestamp with time zone','minutes','authenticated'),
  ('v2','sign_minutes_amendment_v2','qarar_minutes','sign_minutes_amendment','p_amendment_id uuid, p_signature_strokes jsonb, p_confirm_no_substance boolean, p_expected_updated_at timestamp with time zone','minutes','authenticated'),
  ('v2','cancel_minutes_amendment_v2','qarar_minutes','cancel_minutes_amendment','p_amendment_id uuid, p_reason text, p_expected_updated_at timestamp with time zone','minutes','authenticated'),
  ('v2','get_minutes_amendments_v2','qarar_minutes','get_minutes_amendments','p_meeting_id uuid','minutes','authenticated')
on conflict (api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
