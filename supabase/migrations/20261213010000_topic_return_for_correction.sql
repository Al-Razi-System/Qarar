-- 13 December 2026: the council chair returns a topic to its submitter for correction, naming the kind (clerical or
-- substantive) and the places to correct. The submitter edits only those places; resubmission keeps a new version
-- of the topic. A clerical correction goes back to the same council, a substantive one to the first council of the
-- route. Earlier minutes and decisions never change.
-- Impact map: docs/engineering/impact/TOPIC_RETURN_FOR_CORRECTION_20261213_AR.md
begin;

create table qarar_governance.topic_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  topic_id uuid not null,
  version_no integer not null check (version_no >= 1),
  title_ar text not null,
  title_en text,
  description text,
  attachments jsonb not null default '[]'::jsonb,
  correction_id uuid,
  created_by_user_id uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  unique (id, organization_id),
  unique (topic_id, version_no),
  foreign key (topic_id, organization_id) references qarar_topics.topics(id, organization_id) on delete restrict,
  foreign key (created_by_user_id, organization_id) references qarar_iam.users(id, organization_id) on delete restrict
);

create table qarar_governance.topic_return_corrections (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  topic_id uuid not null,
  correction_kind text not null check (correction_kind in ('clerical','substantive')),
  locations text[] not null check (cardinality(locations) between 1 and 3 and locations <@ array['title_ar','description','attachments']),
  reason text not null check (char_length(btrim(reason)) between 10 and 2000),
  status text not null default 'open' check (status in ('open','resubmitted')),
  returned_from_step_id uuid not null,
  returned_from_unit_id uuid not null,
  from_version_no integer not null,
  to_version_no integer,
  requested_by_user_id uuid not null,
  requested_at timestamptz not null default clock_timestamp(),
  resubmitted_by_user_id uuid,
  resubmitted_at timestamptz,
  idempotency_key uuid not null,
  unique (id, organization_id),
  unique (topic_id, idempotency_key),
  foreign key (topic_id, organization_id) references qarar_topics.topics(id, organization_id) on delete restrict,
  foreign key (returned_from_step_id, organization_id) references qarar_governance.workflow_instance_steps(id, organization_id) on delete restrict,
  foreign key (requested_by_user_id, organization_id) references qarar_iam.users(id, organization_id) on delete restrict,
  check ((status = 'resubmitted') = (resubmitted_at is not null and to_version_no is not null))
);
create unique index topic_return_corrections_one_open on qarar_governance.topic_return_corrections(topic_id) where status = 'open';
alter table qarar_governance.topic_versions
  add foreign key (correction_id, organization_id) references qarar_governance.topic_return_corrections(id, organization_id) on delete restrict;

alter table qarar_governance.topic_versions owner to qarar_governance_executor;
alter table qarar_governance.topic_return_corrections owner to qarar_governance_executor;
alter table qarar_governance.topic_versions enable row level security;
alter table qarar_governance.topic_versions force row level security;
alter table qarar_governance.topic_return_corrections enable row level security;
alter table qarar_governance.topic_return_corrections force row level security;
revoke all on qarar_governance.topic_versions, qarar_governance.topic_return_corrections from public, anon, authenticated, service_role;

-- The topic as it stands: what a version records.
create function qarar_governance.topic_snapshot(p_topic_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$
  select jsonb_build_object(
    'title_ar', t.title_ar, 'title_en', t.title_en, 'description', t.description,
    'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'file_name', a.file_name) order by a.created_at, a.id)
      from qarar_topics.topic_attachments a where a.topic_id = t.id and a.organization_id = t.organization_id), '[]'::jsonb))
  from qarar_topics.topics t where t.id = p_topic_id
$$;

create function qarar_governance.record_topic_version(p_topic_id uuid, p_correction_id uuid)
returns integer language plpgsql security definer set search_path = pg_catalog as $$
declare v_snap jsonb := qarar_governance.topic_snapshot(p_topic_id); v_no integer; v_org uuid;
begin
  select organization_id into v_org from qarar_topics.topics where id = p_topic_id;
  select coalesce(max(version_no), 0) + 1 into v_no from qarar_governance.topic_versions where topic_id = p_topic_id;
  insert into qarar_governance.topic_versions(organization_id, topic_id, version_no, title_ar, title_en, description, attachments, correction_id, created_by_user_id)
  values (v_org, p_topic_id, v_no, v_snap->>'title_ar', v_snap->>'title_en', v_snap->>'description', v_snap->'attachments', p_correction_id,
    coalesce(auth.uid(), (select submitted_by_user_id from qarar_topics.topics where id = p_topic_id)));
  return v_no;
end $$;

create function qarar_governance.return_topic_for_correction(p_topic_id uuid, p_kind text, p_reason text, p_locations text[],
  p_idempotency_key uuid, p_expected_version integer)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_actor uuid := auth.uid();
  v_topic qarar_topics.topics%rowtype;
  v_instance qarar_governance.workflow_instances%rowtype;
  v_current qarar_governance.workflow_instance_steps%rowtype;
  v_existing qarar_governance.topic_return_corrections%rowtype;
  v_from integer;
  v_id uuid;
  v_now timestamptz := clock_timestamp();
begin
  if v_org is null or v_actor is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول لإعادة الموضوع.'; end if;
  if p_idempotency_key is null then raise exception using errcode='22023', message='تعذر تأكيد العملية؛ أعد المحاولة.'; end if;
  select * into v_existing from qarar_governance.topic_return_corrections where topic_id = p_topic_id and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('correction_id', v_existing.id, 'topic_id', p_topic_id, 'idempotent_replay', true);
  end if;
  if p_kind is null or p_kind not in ('clerical','substantive') then
    raise exception using errcode='22023', message='اختر نوع الإعادة: تصحيح شكلي أو تعديل جوهري.';
  end if;
  if p_locations is null or cardinality(p_locations) = 0 or not (p_locations <@ array['title_ar','description','attachments']) then
    raise exception using errcode='22023', message='حدد ما يُصحَّح: العنوان أو الوصف أو المرفقات.';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception using errcode='22023', message='اكتب المطلوب تصحيحه بوضوح في عشرة أحرف على الأقل.';
  end if;

  select * into v_topic from qarar_topics.topics where id = p_topic_id and organization_id = v_org for update;
  if v_topic.id is null then raise exception using errcode='P0002', message='الموضوع غير موجود.'; end if;
  if v_topic.meeting_scope_id is not null or v_topic.workflow_instance_id is null then
    raise exception using errcode='55000', message='هذا موضوع مباشر بلا مسار، فلا يُعاد للتصحيح؛ يُقدَّم من جديد بعد تصحيحه.';
  end if;
  if exists (select 1 from qarar_governance.topic_return_corrections where topic_id = p_topic_id and status = 'open') then
    raise exception using errcode='55000', message='الموضوع معاد للتصحيح بالفعل، وينتظر مقدّمه.';
  end if;
  select * into v_instance from qarar_governance.workflow_instances
  where id = v_topic.workflow_instance_id and organization_id = v_org and status = 'active' for update;
  if v_instance.id is null then raise exception using errcode='55000', message='لا يوجد مسار نشط يمكن إعادة الموضوع منه.'; end if;
  select * into v_current from qarar_governance.workflow_instance_steps
  where id = v_instance.current_step_id and workflow_instance_id = v_instance.id for update;
  if v_current.id is null or v_current.status <> 'active' then
    raise exception using errcode='55000', message='لا توجد مرحلة مجلس نشطة للموضوع.';
  end if;
  if not qarar_iam.has_unit_role_code(v_current.assigned_unit_id, array['council_chair']) then
    raise exception using errcode='42501', message='إعادة الموضوع للتصحيح من اختصاص رئيس المجلس الذي عنده الموضوع.';
  end if;
  if p_expected_version is null or p_expected_version <> v_current.action_version then
    raise exception using errcode='PT409', message='تغيّرت حالة الموضوع؛ حدّث الصفحة ثم أعد المحاولة.';
  end if;
  if exists (
    select 1 from qarar_meetings.agenda_items ai join qarar_meetings.meetings m on m.id = ai.meeting_id
    where ai.topic_id = p_topic_id and ai.organization_id = v_org
      and m.status not in ('closed','archived','cancelled') and ai.agenda_status not in ('discussed','postponed')
  ) then
    raise exception using errcode='55000', message='الموضوع مدرج في اجتماع لم يُناقَش فيه بعد؛ ناقشه أو أزله من جدول الأعمال أولاً.';
  end if;

  if not exists (select 1 from qarar_governance.topic_versions where topic_id = p_topic_id) then
    perform qarar_governance.record_topic_version(p_topic_id, null);
  end if;
  select max(version_no) into v_from from qarar_governance.topic_versions where topic_id = p_topic_id;

  -- The cycles keep each council's pass; the current one closes as returned.
  insert into qarar_governance.workflow_step_cycles(organization_id, workflow_instance_id, workflow_instance_step_id, template_step_id,
    cycle_no, status, assigned_unit_id, opened_at, closed_at, acted_by_user_id, outcome_code, reason, action_idempotency_key, created_at)
  select s.organization_id, s.workflow_instance_id, s.id, s.template_step_id, 1, s.status, s.assigned_unit_id, s.opened_at, s.acted_at,
    s.acted_by_user_id, s.outcome_code, case when char_length(btrim(coalesce(s.comment,''))) >= 10 then btrim(s.comment) end,
    s.action_idempotency_key, s.created_at
  from qarar_governance.workflow_instance_steps s where s.workflow_instance_id = v_instance.id
  on conflict (workflow_instance_id, template_step_id, cycle_no) do nothing;
  update qarar_governance.workflow_step_cycles
  set status = 'returned', closed_at = v_now, acted_by_user_id = v_actor, outcome_code = 'returned', reason = btrim(p_reason)
  where workflow_instance_id = v_instance.id and template_step_id = v_current.template_step_id
    and cycle_no = (select max(cycle_no) from qarar_governance.workflow_step_cycles
                    where workflow_instance_id = v_instance.id and template_step_id = v_current.template_step_id);

  -- Resubmission activates the lowest returned step: the same council for a clerical correction, the first
  -- council for a substantive one, whose earlier approvals covered a version that no longer stands.
  update qarar_governance.workflow_instance_steps
  set status = 'returned', acted_by_user_id = v_actor, acted_at = v_now, outcome_code = 'returned',
      comment = btrim(p_reason), action_version = action_version + 1, updated_at = v_now
  where workflow_instance_id = v_instance.id
    and (id = v_current.id or (p_kind = 'substantive' and sequence_no < v_current.sequence_no));
  update qarar_governance.workflow_instances
  set current_step_id = null, status = 'blocked', completed_at = null, updated_at = v_now where id = v_instance.id;
  update qarar_topics.topics
  set current_workflow_step_id = null, current_unit_id = null, status = 'returned', routing_status = 'routing_blocked', updated_at = v_now
  where id = v_topic.id;

  insert into qarar_governance.topic_return_corrections(organization_id, topic_id, correction_kind, locations, reason,
    returned_from_step_id, returned_from_unit_id, from_version_no, requested_by_user_id, idempotency_key)
  values (v_org, p_topic_id, p_kind, (select array_agg(distinct x order by x) from unnest(p_locations) x), btrim(p_reason),
    v_current.id, v_current.assigned_unit_id, v_from, v_actor, p_idempotency_key)
  returning id into v_id;

  perform qarar_audit.append_audit_log(v_org, 'topic.returned_for_correction', 'topics', p_topic_id,
    jsonb_build_object('correction_id', v_id, 'kind', p_kind, 'locations', p_locations, 'reason', btrim(p_reason),
      'from_step_id', v_current.id, 'from_unit_id', v_current.assigned_unit_id, 'from_version_no', v_from));
  perform qarar_governance.push_user_notification(v_org, v_topic.submitted_by_user_id, 'other',
    case p_kind when 'clerical' then 'أُعيد موضوعك لتصحيح شكلي' else 'أُعيد موضوعك لتعديل جوهري' end,
    v_topic.title_ar || ' — ' || btrim(p_reason), '/admin/topics/' || p_topic_id, 'topic', p_topic_id, 'topic-correction:' || v_id);
  return jsonb_build_object('correction_id', v_id, 'topic_id', p_topic_id, 'kind', p_kind, 'from_version_no', v_from, 'idempotent_replay', false);
end $$;

create function qarar_governance.save_topic_correction(p_correction_id uuid, p_title_ar text, p_description text, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_c qarar_governance.topic_return_corrections%rowtype;
  v_topic qarar_topics.topics%rowtype;
  v_title text := nullif(btrim(coalesce(p_title_ar, '')), '');
  v_description text := nullif(btrim(coalesce(p_description, '')), '');
begin
  select * into v_c from qarar_governance.topic_return_corrections where id = p_correction_id and organization_id = v_org for update;
  if v_c.id is null then raise exception using errcode='P0002', message='طلب التصحيح غير موجود.'; end if;
  select * into v_topic from qarar_topics.topics where id = v_c.topic_id and organization_id = v_org for update;
  if v_topic.submitted_by_user_id is distinct from auth.uid() then
    raise exception using errcode='42501', message='تصحيح الموضوع من اختصاص مقدّمه.';
  end if;
  if v_c.status <> 'open' or v_topic.status <> 'returned' then
    raise exception using errcode='55000', message='أُعيد إرسال الموضوع، فلم يعد قابلاً للتصحيح.';
  end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_topic.updated_at then
    raise exception using errcode='PT409', message='تغيّر الموضوع منذ فتحه؛ حدّث الصفحة ثم أعد المحاولة.';
  end if;
  if v_title is null then v_title := v_topic.title_ar; end if;
  -- A field left out (null) keeps its value; an empty description clears it.
  if p_description is null then v_description := nullif(btrim(coalesce(v_topic.description, '')), ''); end if;
  if v_title is distinct from v_topic.title_ar and not ('title_ar' = any(v_c.locations)) then
    raise exception using errcode='23514', message='العنوان ليس من المواضع التي طلب المجلس تصحيحها.';
  end if;
  if v_description is distinct from nullif(btrim(coalesce(v_topic.description, '')), '') and not ('description' = any(v_c.locations)) then
    raise exception using errcode='23514', message='الوصف ليس من المواضع التي طلب المجلس تصحيحها.';
  end if;
  if char_length(v_title) not between 5 and 300 then
    raise exception using errcode='22023', message='عنوان الموضوع يجب أن يكون بين 5 و300 حرف.';
  end if;
  if char_length(coalesce(v_description, '')) > 10000 then
    raise exception using errcode='22023', message='وصف الموضوع أطول من الحد المسموح.';
  end if;
  update qarar_topics.topics set title_ar = v_title, description = v_description, updated_at = clock_timestamp()
  where id = v_topic.id returning * into v_topic;
  perform qarar_audit.append_audit_log(v_org, 'topic.correction_saved', 'topics', v_topic.id,
    jsonb_build_object('correction_id', v_c.id, 'title_changed', v_title is distinct from (select title_ar from qarar_governance.topic_versions where topic_id = v_topic.id and version_no = v_c.from_version_no)));
  return jsonb_build_object('topic_id', v_topic.id, 'title_ar', v_topic.title_ar, 'description', v_topic.description, 'updated_at', v_topic.updated_at);
end $$;

-- An attachment is added or removed during a correction only when the council asked for the attachments.
create function qarar_governance.guard_topic_attachment_correction()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
declare v_topic uuid := coalesce(new.topic_id, old.topic_id);
begin
  if exists (select 1 from qarar_governance.topic_return_corrections c
             where c.topic_id = v_topic and c.status = 'open' and not ('attachments' = any(c.locations))) then
    raise exception using errcode='23514', message='المرفقات ليست من المواضع التي طلب المجلس تصحيحها.';
  end if;
  return coalesce(new, old);
end $$;
create trigger guard_topic_attachment_correction before insert or delete on qarar_topics.topic_attachments
  for each row execute function qarar_governance.guard_topic_attachment_correction();

create function qarar_governance.get_topic_return_correction(p_topic_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_topic qarar_topics.topics%rowtype;
  v_step qarar_governance.workflow_instance_steps%rowtype;
  v_can boolean := false;
  v_reason text;
begin
  select * into v_topic from qarar_topics.topics where id = p_topic_id and organization_id = v_org;
  if v_topic.id is null then raise exception using errcode='P0002', message='الموضوع غير موجود.'; end if;
  select * into v_step from qarar_governance.workflow_instance_steps where id = v_topic.current_workflow_step_id and status = 'active';
  -- Whoever reads the topic, plus the leadership of the council holding it or of a council that returned it
  -- (a returned topic has no current council, so topics.read in that council no longer applies).
  if not (qarar_topics.can_read_topic(p_topic_id)
      or (v_step.id is not null and qarar_iam.has_unit_role_code(v_step.assigned_unit_id, array['council_chair','council_rapporteur']))
      or exists (select 1 from qarar_governance.topic_return_corrections c where c.topic_id = p_topic_id
                 and qarar_iam.has_unit_role_code(c.returned_from_unit_id, array['council_chair','council_rapporteur']))) then
    raise exception using errcode='42501', message='لا تملك صلاحية عرض هذا الموضوع.';
  end if;
  if v_step.id is not null and qarar_iam.has_unit_role_code(v_step.assigned_unit_id, array['council_chair']) then
    if exists (select 1 from qarar_governance.topic_return_corrections where topic_id = p_topic_id and status = 'open') then
      v_reason := 'الموضوع معاد للتصحيح بالفعل.';
    elsif exists (select 1 from qarar_meetings.agenda_items ai join qarar_meetings.meetings m on m.id = ai.meeting_id
                  where ai.topic_id = p_topic_id and m.status not in ('closed','archived','cancelled') and ai.agenda_status not in ('discussed','postponed')) then
      v_reason := 'الموضوع مدرج في اجتماع لم يُناقَش فيه بعد.';
    else v_can := true; end if;
  end if;
  return jsonb_build_object(
    'can_return', v_can, 'return_unavailable_reason', v_reason,
    'expected_version', v_step.action_version,
    'is_submitter', v_topic.submitted_by_user_id = auth.uid(),
    'topic_updated_at', v_topic.updated_at,
    'current', qarar_governance.topic_snapshot(p_topic_id),
    'open_correction', (select jsonb_build_object('id', c.id, 'kind', c.correction_kind, 'locations', to_jsonb(c.locations), 'reason', c.reason,
        'requested_at', c.requested_at, 'requested_by_name_ar', u.full_name_ar, 'from_unit_name_ar', g.name_ar, 'from_version_no', c.from_version_no)
      from qarar_governance.topic_return_corrections c join qarar_iam.users u on u.id = c.requested_by_user_id
      join qarar_core.governance_units g on g.id = c.returned_from_unit_id
      where c.topic_id = p_topic_id and c.status = 'open'),
    'corrections', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.correction_kind, 'locations', to_jsonb(c.locations), 'reason', c.reason,
        'status', c.status, 'requested_at', c.requested_at, 'from_unit_name_ar', g.name_ar, 'from_version_no', c.from_version_no,
        'to_version_no', c.to_version_no, 'resubmitted_at', c.resubmitted_at) order by c.requested_at)
      from qarar_governance.topic_return_corrections c join qarar_core.governance_units g on g.id = c.returned_from_unit_id
      where c.topic_id = p_topic_id), '[]'::jsonb),
    'versions', coalesce((select jsonb_agg(jsonb_build_object('version_no', v.version_no, 'title_ar', v.title_ar, 'title_en', v.title_en,
        'description', v.description, 'attachments', v.attachments, 'created_at', v.created_at, 'created_by_name_ar', u.full_name_ar) order by v.version_no)
      from qarar_governance.topic_versions v join qarar_iam.users u on u.id = v.created_by_user_id
      where v.topic_id = p_topic_id), '[]'::jsonb));
end $$;

-- Resubmission after a correction: something must have changed, and the corrected topic is kept as a new version.
create or replace function qarar_governance.close_topic_correction_on_resubmit(p_topic_id uuid)
returns integer language plpgsql security definer set search_path = pg_catalog as $$
declare v_c qarar_governance.topic_return_corrections%rowtype; v_last jsonb; v_now jsonb; v_no integer;
begin
  select * into v_c from qarar_governance.topic_return_corrections where topic_id = p_topic_id and status = 'open' for update;
  if v_c.id is null then return null; end if;
  select jsonb_build_object('title_ar', title_ar, 'title_en', title_en, 'description', description, 'attachments', attachments) into v_last
  from qarar_governance.topic_versions where topic_id = p_topic_id order by version_no desc limit 1;
  v_now := qarar_governance.topic_snapshot(p_topic_id);
  if v_now = v_last then
    raise exception using errcode='23514', message='لم يُجرَ أي تصحيح على المواضع المطلوبة بعد؛ صحّحها ثم أعد الإرسال.';
  end if;
  v_no := qarar_governance.record_topic_version(p_topic_id, v_c.id);
  update qarar_governance.topic_return_corrections
  set status = 'resubmitted', to_version_no = v_no, resubmitted_by_user_id = auth.uid(), resubmitted_at = clock_timestamp()
  where id = v_c.id;
  return v_no;
end $$;


CREATE OR REPLACE FUNCTION qarar_governance.resubmit_returned_topic(p_topic_id uuid, p_idempotency_key uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid:=qarar_iam.current_organization_id();
  v_actor uuid:=auth.uid();
  v_topic qarar_topics.topics%rowtype;
  v_instance qarar_governance.workflow_instances%rowtype;
  v_step qarar_governance.workflow_instance_steps%rowtype;
  v_cycle integer;
  v_now timestamptz:=clock_timestamp();
  v_version integer;
begin
  if v_org is null or v_actor is null then
    raise exception using errcode='42501',message='يلزم تسجيل الدخول لإعادة إرسال الموضوع.';
  end if;
  if p_idempotency_key is null then
    raise exception using errcode='22023',message='تعذر تأكيد العملية؛ أعد المحاولة.';
  end if;

  select t.* into v_topic from qarar_topics.topics t
  join qarar_governance.workflow_instances i on i.id=t.workflow_instance_id
  join qarar_governance.workflow_instance_steps s on s.workflow_instance_id=i.id
  where t.id=p_topic_id and t.organization_id=v_org
    and s.action_idempotency_key=p_idempotency_key and s.status='active';
  if v_topic.id is not null then
    return jsonb_build_object('topic_id',p_topic_id,'idempotent_replay',true);
  end if;

  select * into v_topic from qarar_topics.topics
  where id=p_topic_id and organization_id=v_org for update;
  if v_topic.id is null then
    raise exception using errcode='P0002',message='الموضوع غير موجود.';
  end if;
  if v_topic.submitted_by_user_id<>v_actor then
    raise exception using errcode='42501',message='إعادة إرسال الموضوع متاحة لمقدم الموضوع فقط.';
  end if;
  if v_topic.status<>'returned' or v_topic.routing_status<>'routing_blocked' then
    raise exception using errcode='55000',message='الموضوع ليس بانتظار استكمال من مقدمه.';
  end if;
  select * into v_instance from qarar_governance.workflow_instances
  where id=v_topic.workflow_instance_id and organization_id=v_org for update;
  if v_instance.id is null or v_instance.status<>'blocked' or v_instance.current_step_id is not null then
    raise exception using errcode='55000',message='تغيّرت حالة مسار الموضوع؛ حدّث الصفحة.';
  end if;
  select * into v_step from qarar_governance.workflow_instance_steps
  where workflow_instance_id=v_instance.id and status='returned'
  order by sequence_no limit 1 for update;
  if v_step.id is null then
    raise exception using errcode='55000',message='تعذر تحديد مرحلة المجلس التي سيعود إليها الموضوع.';
  end if;
  if p_expected_version is null or p_expected_version<>v_step.action_version then
    raise exception using errcode='PT409',message='تغيّرت حالة الموضوع؛ حدّث الصفحة ثم أعد المحاولة.';
  end if;

  if v_topic.topic_type_version_id is not null or v_topic.policy_item_id is not null then
    perform qarar_topics.assert_topic_requirements_ready(p_topic_id,'before_submission');
  end if;
  -- A correction the council asked for must have been made; the corrected topic is kept as a new version.
  v_version:=qarar_governance.close_topic_correction_on_resubmit(p_topic_id);
  select coalesce(max(cycle_no),0)+1 into v_cycle
  from qarar_governance.workflow_step_cycles
  where workflow_instance_id=v_instance.id and template_step_id=v_step.template_step_id;
  insert into qarar_governance.workflow_step_cycles(
    organization_id,workflow_instance_id,workflow_instance_step_id,template_step_id,
    cycle_no,status,assigned_unit_id,opened_at,action_idempotency_key
  ) values (
    v_org,v_instance.id,v_step.id,v_step.template_step_id,
    v_cycle,'active',v_step.assigned_unit_id,v_now,p_idempotency_key
  );
  update qarar_governance.workflow_instance_steps
  set status='active',opened_at=v_now,acted_by_user_id=null,acted_at=null,
      outcome_code=null,comment=null,action_idempotency_key=p_idempotency_key,
      action_version=action_version+1,updated_at=v_now
  where id=v_step.id;
  update qarar_governance.workflow_instances
  set status='active',current_step_id=v_step.id,completed_at=null,updated_at=v_now
  where id=v_instance.id;
  update qarar_topics.topics
  set status='approved',routing_status='routing_ready',current_unit_id=v_step.assigned_unit_id,
      current_workflow_step_id=v_step.id,updated_at=v_now
  where id=v_topic.id;
  perform qarar_audit.append_audit_log(
    v_org,'topic.resubmitted_after_return','topics',p_topic_id,
    jsonb_build_object('step_id',v_step.id,'unit_id',v_step.assigned_unit_id,
      'cycle_no',v_cycle,'idempotency_key',p_idempotency_key,'version_no',v_version)
  );
  return jsonb_build_object(
    'topic_id',p_topic_id,'step_id',v_step.id,'unit_id',v_step.assigned_unit_id,
    'cycle_no',v_cycle,'version_no',v_version,'idempotent_replay',false
  );
end;
$function$;

create function api_v2.return_topic_for_correction_v2(p_topic_id uuid, p_kind text, p_reason text, p_locations text[], p_idempotency_key uuid, p_expected_version integer)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_governance.return_topic_for_correction($1,$2,$3,$4,$5,$6)$$;
create function api_v2.save_topic_correction_v2(p_correction_id uuid, p_title_ar text, p_description text, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_governance.save_topic_correction($1,$2,$3,$4)$$;
create function api_v2.get_topic_return_correction_v2(p_topic_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog
as $$select qarar_governance.get_topic_return_correction($1)$$;

do $owners$
declare f text;
begin
  foreach f in array array[
    'qarar_governance.topic_snapshot(uuid)',
    'qarar_governance.record_topic_version(uuid,uuid)',
    'qarar_governance.return_topic_for_correction(uuid,text,text,text[],uuid,integer)',
    'qarar_governance.save_topic_correction(uuid,text,text,timestamptz)',
    'qarar_governance.guard_topic_attachment_correction()',
    'qarar_governance.get_topic_return_correction(uuid)',
    'qarar_governance.close_topic_correction_on_resubmit(uuid)'] loop
    execute format('alter function %s owner to qarar_governance_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'api_v2.return_topic_for_correction_v2(uuid,text,text,text[],uuid,integer)',
    'api_v2.save_topic_correction_v2(uuid,text,text,timestamptz)',
    'api_v2.get_topic_return_correction_v2(uuid)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end
$owners$;
grant execute on function qarar_governance.return_topic_for_correction(uuid,text,text,text[],uuid,integer),
  qarar_governance.save_topic_correction(uuid,text,text,timestamptz),
  qarar_governance.get_topic_return_correction(uuid) to qarar_api_executor;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'governance','qarar_governance',false
from pg_proc p
where p.oid in (
  'qarar_governance.topic_snapshot(uuid)'::regprocedure,
  'qarar_governance.record_topic_version(uuid,uuid)'::regprocedure,
  'qarar_governance.return_topic_for_correction(uuid,text,text,text[],uuid,integer)'::regprocedure,
  'qarar_governance.save_topic_correction(uuid,text,text,timestamptz)'::regprocedure,
  'qarar_governance.guard_topic_attachment_correction()'::regprocedure,
  'qarar_governance.get_topic_return_correction(uuid)'::regprocedure,
  'qarar_governance.close_topic_correction_on_resubmit(uuid)'::regprocedure)
on conflict(function_oid) do nothing;

notify pgrst, 'reload schema';
commit;
