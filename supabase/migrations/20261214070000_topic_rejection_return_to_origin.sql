-- Every rejection of a governed topic waits for its council chair, who chooses: end the topic, or return it to the lower
-- council. The return goes down every earlier council to the first one at once; each earlier council's approved minutes
-- receive a note of the return for its chair and rapporteur to sign; the topic closes, and its submitter submits it again
-- as a new topic linked to it. The one-step return and the substantive return to the submitter are retired.
-- Owner decisions (14 December 2026), following the regulations of Yemeni private universities.
-- Impact map: docs/engineering/impact/TOPIC_REJECTION_RETURN_TO_ORIGIN_20261214_AR.md
begin;

create table qarar_governance.topic_origin_returns (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  topic_id uuid not null unique references qarar_topics.topics(id) on delete restrict,
  workflow_instance_id uuid not null references qarar_governance.workflow_instances(id) on delete restrict,
  returned_from_step_id uuid not null references qarar_governance.workflow_instance_steps(id) on delete restrict,
  returned_from_unit_id uuid not null references qarar_core.governance_units(id) on delete restrict,
  origin_unit_id uuid not null references qarar_core.governance_units(id) on delete restrict,
  passed_unit_ids uuid[] not null default '{}',
  reason text not null check (char_length(btrim(reason)) >= 10),
  minutes_noted integer not null default 0 check (minutes_noted >= 0),
  returned_by_user_id uuid not null references qarar_iam.users(id) on delete restrict,
  idempotency_key uuid not null,
  replaced_by_topic_id uuid unique references qarar_topics.topics(id) on delete restrict,
  replaced_by_user_id uuid references qarar_iam.users(id) on delete restrict,
  replaced_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint topic_origin_returns_replacement_check check (replaced_by_topic_id is null
    or (replaced_by_topic_id <> topic_id and replaced_by_user_id is not null and replaced_at is not null))
);
create trigger set_topic_origin_returns_updated_at before update on qarar_governance.topic_origin_returns
  for each row execute function qarar_core.set_updated_at();
alter table qarar_governance.topic_origin_returns owner to qarar_governance_executor;
alter table qarar_governance.topic_origin_returns enable row level security;
revoke all on qarar_governance.topic_origin_returns from public, anon, authenticated, service_role;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('topic_origin_returns', 'governance', false) on conflict do nothing;

-- A return note is an amendment the system opens on an earlier council's approved minutes.
alter table qarar_minutes.minute_amendments drop constraint minute_amendments_amendment_kind_check;
alter table qarar_minutes.minute_amendments add constraint minute_amendments_amendment_kind_check
  check (amendment_kind in ('spelling','wording','language','return_note'));
alter table qarar_voting.rejected_vote_resolutions drop constraint rejected_vote_resolutions_resolution_check;
alter table qarar_voting.rejected_vote_resolutions add constraint rejected_vote_resolutions_resolution_check
  check (resolution is null or resolution in ('final_reject','return_previous','return_to_origin'));

-- Every rejection of a governed step waits for the council chair; the route setting only suggests the choice.
create or replace function qarar_governance.rejected_vote_requires_chair_decision(p_workflow_instance_step_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog as $$
  select exists (select 1 from qarar_governance.workflow_instance_steps s
    where s.id = p_workflow_instance_step_id and s.organization_id = qarar_iam.current_organization_id())
$$;

-- Where a return from this step ends, and what the route suggests on rejection.
create function qarar_governance.topic_origin_route(p_workflow_instance_step_id uuid)
returns table(origin_unit_id uuid, origin_unit_name_ar text, has_lower_councils boolean, suggested_resolution text)
language sql stable security definer set search_path = pg_catalog as $$
  select first_step.assigned_unit_id, u.name_ar,
    exists (select 1 from qarar_governance.workflow_instance_steps e where e.workflow_instance_id = s.workflow_instance_id
      and e.sequence_no < s.sequence_no and e.status = 'completed'),
    case when exists (select 1 from qarar_governance.workflow_template_transitions tr
      where tr.from_step_id = s.template_step_id and tr.outcome_code = 'rejected' and tr.transition_type = 'return')
      then 'return_to_origin' else 'final_reject' end
  from qarar_governance.workflow_instance_steps s
  cross join lateral (select f.assigned_unit_id from qarar_governance.workflow_instance_steps f
    where f.workflow_instance_id = s.workflow_instance_id order by f.sequence_no limit 1) first_step
  left join qarar_core.governance_units u on u.id = first_step.assigned_unit_id
  where s.id = p_workflow_instance_step_id and s.organization_id = qarar_iam.current_organization_id()
$$;

-- Adds the return note to every approved minutes of the given councils that discussed the topic. An open amendment
-- receives the note and loses its signatures, so its chair and rapporteur sign the text as it now stands.
create function qarar_minutes.add_topic_return_notes(p_org uuid, p_topic_id uuid, p_unit_ids uuid[], p_note text,
  p_reason text, p_idempotency_key uuid, p_actor uuid)
returns integer language plpgsql security definer set search_path = pg_catalog as $$
declare r record; v_open qarar_minutes.minute_amendments%rowtype; v_no integer; v_id uuid; v_count integer := 0;
begin
  for r in
    select mm.id as minute_id, mm.meeting_id, mm.content_final, mm.final_content_hash, m.governance_unit_id
    from qarar_minutes.meeting_minutes mm
    join qarar_meetings.meetings m on m.id = mm.meeting_id and m.organization_id = p_org
    where mm.organization_id = p_org and m.governance_unit_id = any(p_unit_ids) and mm.status = 'approved'
      and mm.content_final is not null and m.status in ('closed','archived')
      and exists (select 1 from qarar_meetings.agenda_items a where a.meeting_id = m.id and a.topic_id = p_topic_id)
    order by m.scheduled_date, m.id
    for update of mm
  loop
    v_open := null;
    select * into v_open from qarar_minutes.minute_amendments
    where minute_id = r.minute_id and status in ('draft','awaiting_signatures') for update;
    if v_open.id is not null then
      update qarar_minutes.minute_amendments
      set content_after = content_after || p_note, reason = left(reason || ' وأُضيفت إليه ملحوظة إعادة موضوع.', 1000),
          status = 'draft', chair_user_id = null, chair_signature_strokes = null, chair_signature_hash = null, chair_signed_at = null,
          rapporteur_user_id = null, rapporteur_signature_strokes = null, rapporteur_signature_hash = null, rapporteur_signed_at = null
      where id = v_open.id;
      v_id := v_open.id;
    else
      select coalesce(max(amendment_no), 0) + 1 into v_no from qarar_minutes.minute_amendments where minute_id = r.minute_id;
      insert into qarar_minutes.minute_amendments(organization_id, minute_id, meeting_id, amendment_no, amendment_kind, reason,
        content_before, content_before_hash, content_after, opened_by_user_id, idempotency_key)
      values (p_org, r.minute_id, r.meeting_id, v_no, 'return_note', p_reason, r.content_final, r.final_content_hash,
        r.content_final || p_note, p_actor, p_idempotency_key)
      returning id into v_id;
    end if;
    perform qarar_audit.append_audit_log(p_org, 'minutes.amendment.return_note_added', 'minute_amendments', v_id,
      jsonb_build_object('meeting_id', r.meeting_id, 'topic_id', p_topic_id, 'merged_into_open', v_open.id is not null));
    perform qarar_minutes.notify_minutes_users(p_org, r.meeting_id, qarar_minutes.minutes_amendment_signers(p_org, r.governance_unit_id),
      'ملحوظة إعادة بانتظار توقيعك', 'أُعيد موضوع ورد في محضر مجلسكم المعتمد. راجع الملحوظة المضافة إلى المحضر ووقّعها لتصبح جزءاً منه.',
      'minute_amendment', v_id, 'minute-amendment-return-note:' || v_id);
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

-- The chair's «return to the lower council»: every earlier council at once, down to the first one.
create function qarar_governance.return_topic_to_origin(p_topic_id uuid, p_reason text, p_idempotency_key uuid, p_expected_version integer)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid(); v_now timestamptz := clock_timestamp();
  v_topic qarar_topics.topics%rowtype; v_current qarar_governance.workflow_instance_steps%rowtype;
  v_from_name text; v_origin uuid; v_origin_name text; v_passed uuid[]; v_label text; v_note text; v_notes integer; v_id uuid;
begin
  if v_org is null or v_actor is null or coalesce(current_setting('qarar.rejected_vote_resolution', true), '') <> 'on' then
    raise exception using errcode='42501', message='تتم الإعادة للمجلس الأدنى بقرار رئيس المجلس بعد التصويت بالرفض.';
  end if;
  select * into v_topic from qarar_topics.topics where id = p_topic_id and organization_id = v_org for update;
  select * into v_current from qarar_governance.workflow_instance_steps
  where id = v_topic.current_workflow_step_id and organization_id = v_org and status = 'active' for update;
  if v_topic.id is null or v_current.id is null or v_current.action_version <> p_expected_version then
    raise exception using errcode='PT409', message='تغيرت مرحلة الموضوع؛ حدّث الصفحة.';
  end if;
  perform 1 from qarar_governance.workflow_instances where id = v_current.workflow_instance_id for update;
  select name_ar into v_from_name from qarar_core.governance_units where id = v_current.assigned_unit_id;
  select o.origin_unit_id, o.origin_unit_name_ar into v_origin, v_origin_name from qarar_governance.topic_origin_route(v_current.id) o;
  select coalesce(array_agg(x.unit order by x.seq desc), '{}') into v_passed
  from (select assigned_unit_id as unit, max(sequence_no) as seq from qarar_governance.workflow_instance_steps
        where workflow_instance_id = v_current.workflow_instance_id and sequence_no < v_current.sequence_no
          and status = 'completed' and assigned_unit_id is not null and assigned_unit_id <> v_current.assigned_unit_id
        group by assigned_unit_id) x;
  v_label := case when cardinality(v_passed) = 0 then 'مقدّم الموضوع' else coalesce(v_origin_name, 'المجلس الأول') end;

  -- Keep the history of each council before the steps change.
  insert into qarar_governance.workflow_step_cycles(organization_id, workflow_instance_id, workflow_instance_step_id, template_step_id,
    cycle_no, status, assigned_unit_id, opened_at, closed_at, acted_by_user_id, outcome_code, reason, action_idempotency_key, created_at)
  select s.organization_id, s.workflow_instance_id, s.id, s.template_step_id, 1, s.status, s.assigned_unit_id, s.opened_at, s.acted_at,
    s.acted_by_user_id, s.outcome_code, case when char_length(btrim(coalesce(s.comment, ''))) >= 10 then btrim(s.comment) end,
    s.action_idempotency_key, s.created_at
  from qarar_governance.workflow_instance_steps s where s.workflow_instance_id = v_current.workflow_instance_id
  on conflict (workflow_instance_id, template_step_id, cycle_no) do nothing;
  update qarar_governance.workflow_step_cycles
  set status = 'rejected', closed_at = v_now, acted_by_user_id = v_actor, outcome_code = 'rejected', reason = btrim(p_reason),
      action_idempotency_key = p_idempotency_key
  where workflow_instance_id = v_current.workflow_instance_id and template_step_id = v_current.template_step_id
    and cycle_no = (select max(cycle_no) from qarar_governance.workflow_step_cycles
                    where workflow_instance_id = v_current.workflow_instance_id and template_step_id = v_current.template_step_id);

  update qarar_governance.workflow_instance_steps
  set status = 'rejected', acted_by_user_id = v_actor, acted_at = v_now, outcome_code = 'rejected', comment = btrim(p_reason),
      action_idempotency_key = p_idempotency_key, action_version = action_version + 1, updated_at = v_now
  where id = v_current.id;
  update qarar_governance.workflow_instance_steps
  set status = 'returned', outcome_code = 'returned', comment = btrim(p_reason), action_version = action_version + 1, updated_at = v_now
  where workflow_instance_id = v_current.workflow_instance_id and sequence_no < v_current.sequence_no and status = 'completed';
  update qarar_governance.workflow_instance_steps set status = 'cancelled', action_version = action_version + 1, updated_at = v_now
  where workflow_instance_id = v_current.workflow_instance_id and sequence_no > v_current.sequence_no and status = 'pending';
  update qarar_governance.workflow_instances set current_step_id = null, status = 'rejected', completed_at = v_now, updated_at = v_now
  where id = v_current.workflow_instance_id;
  update qarar_topics.topics
  set status = 'rejected', routing_status = 'routing_blocked', current_workflow_step_id = null,
      current_unit_id = coalesce(v_origin, current_unit_id), updated_at = v_now
  where id = v_topic.id;

  v_note := format(E'\n\n**ملحوظة بعد الاعتماد:** أُعيد هذا الموضوع «%s» (%s) من %s بتاريخ %s، للسبب: %s. ويُقدَّم من جديد كموضوع جديد بعد استيفاء المتطلبات.',
    v_topic.title_ar, v_topic.topic_no, coalesce(v_from_name, 'المجلس الأعلى'), to_char(v_now at time zone 'Asia/Aden', 'YYYY/MM/DD'), btrim(p_reason));
  v_notes := qarar_minutes.add_topic_return_notes(v_org, v_topic.id, v_passed, v_note,
    left(format('إضافة ملحوظة إعادة الموضوع «%s» من %s', v_topic.title_ar, coalesce(v_from_name, 'المجلس الأعلى')), 1000),
    p_idempotency_key, v_actor);
  insert into qarar_governance.topic_origin_returns(organization_id, topic_id, workflow_instance_id, returned_from_step_id,
    returned_from_unit_id, origin_unit_id, passed_unit_ids, reason, minutes_noted, returned_by_user_id, idempotency_key)
  values (v_org, v_topic.id, v_current.workflow_instance_id, v_current.id, v_current.assigned_unit_id,
    coalesce(v_origin, v_current.assigned_unit_id), v_passed, btrim(p_reason), v_notes, v_actor, p_idempotency_key)
  returning id into v_id;
  if v_topic.submitted_by_user_id is not null then
    perform qarar_governance.push_user_notification(v_org, v_topic.submitted_by_user_id, 'other', 'أُعيد موضوعك',
      format('أعاد %s الموضوع «%s»، للسبب: %s. عدّله وقدّمه من جديد كموضوع جديد.', coalesce(v_from_name, 'المجلس'), v_topic.title_ar, btrim(p_reason)),
      '/admin/topics/' || v_topic.id, 'topic', v_topic.id, 'topic-origin-return:' || v_topic.id);
  end if;
  perform qarar_audit.append_audit_log(v_org, 'topic.returned_to_origin', 'topics', v_topic.id,
    jsonb_build_object('reason', btrim(p_reason), 'from_step_id', v_current.id, 'from_unit_id', v_current.assigned_unit_id,
      'origin_unit_id', v_origin, 'passed_unit_ids', to_jsonb(v_passed), 'minutes_noted', v_notes, 'idempotency_key', p_idempotency_key));
  return jsonb_build_object('origin_return_id', v_id, 'origin_label_ar', v_label, 'minutes_noted', v_notes);
end $$;

-- The submitter links the new topic that replaces the returned one, once.
create function qarar_governance.link_replacement_topic(p_returned_topic_id uuid, p_new_topic_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid();
  v qarar_governance.topic_origin_returns%rowtype; v_old_submitter uuid; v_new qarar_topics.topics%rowtype;
begin
  if v_org is null or v_actor is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول.'; end if;
  select * into v from qarar_governance.topic_origin_returns where topic_id = p_returned_topic_id and organization_id = v_org for update;
  if v.id is null then raise exception using errcode='P0002', message='هذا الموضوع لم يُعَد بقرار مجلس.'; end if;
  select submitted_by_user_id into v_old_submitter from qarar_topics.topics where id = p_returned_topic_id;
  select * into v_new from qarar_topics.topics where id = p_new_topic_id and organization_id = v_org;
  if v_old_submitter is distinct from v_actor or v_new.id is null or v_new.submitted_by_user_id is distinct from v_actor then
    raise exception using errcode='42501', message='يربط الموضوعَ الجديد مقدّمُ الموضوع المُعاد، بموضوع قدّمه هو.';
  end if;
  if v.replaced_by_topic_id is not null or p_new_topic_id = p_returned_topic_id
     or exists (select 1 from qarar_governance.topic_origin_returns where replaced_by_topic_id = p_new_topic_id) then
    raise exception using errcode='55000', message='رُبط بهذا الموضوع موضوع بديل من قبل.';
  end if;
  update qarar_governance.topic_origin_returns set replaced_by_topic_id = p_new_topic_id, replaced_by_user_id = v_actor,
    replaced_at = clock_timestamp() where id = v.id;
  perform qarar_audit.append_audit_log(v_org, 'topic.replacement_linked', 'topics', p_returned_topic_id,
    jsonb_build_object('new_topic_id', p_new_topic_id));
  return jsonb_build_object('returned_topic_id', p_returned_topic_id, 'new_topic_id', p_new_topic_id);
end $$;

-- What a topic page shows about a return: on the returned topic, and on the topic that replaces it.
create function qarar_governance.get_topic_origin_return(p_topic_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare v_org uuid := qarar_iam.current_organization_id(); v qarar_governance.topic_origin_returns%rowtype;
  v_prev qarar_governance.topic_origin_returns%rowtype; v_topic qarar_topics.topics%rowtype; v_can boolean;
begin
  if v_org is null or auth.uid() is null or not qarar_topics.can_read_topic(p_topic_id) then
    raise exception using errcode='42501', message='لا تملك صلاحية عرض هذا الموضوع.';
  end if;
  select * into v_topic from qarar_topics.topics where id = p_topic_id and organization_id = v_org;
  select * into v from qarar_governance.topic_origin_returns where topic_id = p_topic_id and organization_id = v_org;
  select * into v_prev from qarar_governance.topic_origin_returns where replaced_by_topic_id = p_topic_id and organization_id = v_org;
  v_can := v.id is not null and v.replaced_by_topic_id is null and v_topic.submitted_by_user_id = auth.uid();
  return jsonb_build_object(
    'returned', v.id is not null, 'reason', v.reason, 'returned_at', v.created_at,
    'returned_from_unit_name_ar', (select name_ar from qarar_core.governance_units where id = v.returned_from_unit_id),
    'origin_unit_name_ar', (select name_ar from qarar_core.governance_units where id = v.origin_unit_id),
    'passed_unit_names', coalesce((select jsonb_agg(u.name_ar order by x.ord) from unnest(v.passed_unit_ids) with ordinality x(id, ord)
      join qarar_core.governance_units u on u.id = x.id), '[]'::jsonb),
    'replaced_by_topic_id', v.replaced_by_topic_id,
    'replaced_by_topic_no', (select topic_no from qarar_topics.topics where id = v.replaced_by_topic_id),
    'can_resubmit', v_can,
    'prefill', case when v_can then jsonb_build_object('title', v_topic.title_ar, 'description', v_topic.description,
      'unit_id', v.origin_unit_id, 'topic_type_version_id', v_topic.topic_type_version_id) end,
    'replaces_topic_id', v_prev.topic_id,
    'replaces_topic_no', (select topic_no from qarar_topics.topics where id = v_prev.topic_id),
    'replaces_reason', v_prev.reason);
end $$;

-- part:rtfc
CREATE OR REPLACE FUNCTION qarar_governance.return_topic_for_correction(p_topic_id uuid, p_kind text, p_reason text, p_locations text[], p_idempotency_key uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
  -- A substantive change goes back through every council by the chair's rejection (return_topic_to_origin), not here.
  if p_kind = 'substantive' then
    raise exception using errcode='22023', message='التعديل الجوهري يتم برفض المجلس للموضوع وإعادته للمجلس الأدنى، ثم تقديمه من جديد. هنا التصحيح الشكلي فقط.';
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
end $function$;

-- part:rrv
CREATE OR REPLACE FUNCTION qarar_voting.resolve_rejected_vote(p_voting_round_id uuid, p_resolution text, p_reason text, p_idempotency_key uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid:=qarar_iam.current_organization_id(); v_actor uuid:=auth.uid();
  v_resolution qarar_voting.rejected_vote_resolutions%rowtype;
  v_round qarar_voting.voting_rounds%rowtype; v_meeting qarar_meetings.meetings%rowtype;
  v_topic_title text;
  v_destination text;
  v_decision_text text; v_decision_id uuid; v_outcome text;
begin
  if p_resolution = 'return_previous' then
    raise exception using errcode='22023',message='أصبحت الإعادة تنزل عبر المجالس السابقة حتى المجلس الأول؛ اختر «إعادته للمجلس الأدنى».';
  end if;
  if p_resolution is null or p_resolution not in ('final_reject','return_to_origin') then
    raise exception using errcode='22023',message='اختر إنهاء الموضوع بالرفض أو إعادته للمجلس الأدنى.';
  end if;
  if p_idempotency_key is null then raise exception using errcode='22023',message='تعذر تأكيد العملية؛ أعد المحاولة.'; end if;
  select * into v_resolution from qarar_voting.rejected_vote_resolutions
  where voting_round_id=p_voting_round_id and organization_id=v_org for update;
  if v_resolution.id is null then raise exception using errcode='P0002',message='لا يوجد قرار معلق لهذه الجولة.'; end if;
  if v_resolution.status='resolved' and v_resolution.idempotency_key=p_idempotency_key then
    return jsonb_build_object('resolution_id',v_resolution.id,'idempotent_replay',true);
  end if;
  if v_resolution.status<>'pending' or p_expected_version<>v_resolution.action_version then
    raise exception using errcode='PT409',message='حُسمت هذه النتيجة أو تغيرت؛ حدّث الغرفة.';
  end if;
  select * into v_round from qarar_voting.voting_rounds where id=p_voting_round_id and organization_id=v_org for update;
  select * into v_meeting from qarar_meetings.meetings where id=v_round.meeting_id and organization_id=v_org;
  if not qarar_iam.has_unit_role_code(v_meeting.governance_unit_id,array['council_chair']) then
    raise exception using errcode='42501',message='حسم نتيجة الرفض من اختصاص رئيس المجلس الحالي.';
  end if;
  if v_round.status<>'closed' or v_round.result<>'rejected' or v_round.workflow_instance_step_id<>v_resolution.workflow_instance_step_id then
    raise exception using errcode='55000',message='الجولة ليست نتيجة رفض مغلقة صالحة لهذه المرحلة.';
  end if;
  v_topic_title:=qarar_governance.current_active_topic_title(v_resolution.topic_id,v_resolution.workflow_instance_step_id,v_resolution.expected_step_version);
  if v_topic_title is null then
    raise exception using errcode='PT409',message='تغيرت مرحلة الموضوع منذ إغلاق التصويت؛ حدّث الغرفة.';
  end if;
  if p_resolution='return_to_origin' then
    if char_length(btrim(coalesce(p_reason,'')))<10 then
      raise exception using errcode='22023',message='اكتب سبب الإعادة بوضوح في عشرة أحرف على الأقل.';
    end if;
    perform set_config('qarar.rejected_vote_resolution','on',true);
    v_destination:=qarar_governance.return_topic_to_origin(v_resolution.topic_id,btrim(p_reason),p_idempotency_key,v_resolution.expected_step_version)->>'origin_label_ar';
    v_outcome:='return';
    v_decision_text:=format('قرر المجلس عدم الموافقة على «%s» وإعادته إلى %s، للسبب: %s. ويُقدَّم من جديد كموضوع جديد بعد استيفاء المتطلبات.',v_topic_title,v_destination,btrim(p_reason));
  else
    v_destination:=null;
    perform set_config('qarar.voting_transition','on',true);
    perform set_config('qarar.voting_round_id',v_round.id::text,true);
    perform qarar_governance.act_topic_workflow_step(v_resolution.topic_id,'rejected','حسم الرئيس نتيجة التصويت بالرفض',p_idempotency_key,v_resolution.expected_step_version);
    v_outcome:='rejection';
    v_decision_text:=format('قرر المجلس عدم الموافقة على «%s» وإنهاء مساره.',v_topic_title);
  end if;
  v_decision_id:=qarar_decisions.record_rejected_vote_resolution_decision(v_round.id,v_outcome,v_decision_text);
  update qarar_voting.rejected_vote_resolutions set status='resolved',resolution=p_resolution,
    reason=case when p_resolution='return_to_origin' then btrim(p_reason) end,
    resolved_by_user_id=v_actor,resolved_at=clock_timestamp(),idempotency_key=p_idempotency_key,
    action_version=action_version+1,updated_at=clock_timestamp()
  where id=v_resolution.id;
  perform qarar_audit.append_audit_log(v_org,'voting.rejection_resolved','voting_rounds',v_round.id,
    jsonb_build_object('resolution',p_resolution,'reason',case when p_resolution='return_to_origin' then btrim(p_reason) end,
      'decision_id',v_decision_id,'destination',v_destination,'idempotency_key',p_idempotency_key));
  return jsonb_build_object('resolution_id',v_resolution.id,'decision_id',v_decision_id,
    'resolution',p_resolution,'idempotent_replay',false);
end;
$function$;

-- part:lp
CREATE OR REPLACE FUNCTION qarar_voting.list_pending_rejected_vote_resolutions(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare v_org uuid:=qarar_iam.current_organization_id(); v_unit uuid; v_items jsonb;
begin
  select governance_unit_id into v_unit from qarar_meetings.meetings where id=p_meeting_id and organization_id=v_org;
  if v_unit is null then raise exception using errcode='P0002',message='الاجتماع غير موجود.'; end if;
  if not qarar_iam.has_unit_role_code(v_unit,array['council_chair']) then
    return jsonb_build_object('items','[]'::jsonb,'can_resolve',false);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'voting_round_id',r.voting_round_id,'agenda_item_id',r.agenda_item_id,
    'topic_id',r.topic_id,'topic_title',t.title_ar,'expected_version',r.action_version,
    'step_expected_version',r.expected_step_version,
    'destination_unit_name_ar',qarar_governance.previous_step_destination_name(r.workflow_instance_step_id),
    'origin_unit_name_ar',o.origin_unit_name_ar,'has_lower_councils',o.has_lower_councils,
    'suggested_resolution',o.suggested_resolution
  ) order by r.created_at),'[]'::jsonb) into v_items
  from qarar_voting.rejected_vote_resolutions r
  join qarar_topics.topics t on t.id=r.topic_id and t.organization_id=r.organization_id
  cross join lateral qarar_governance.topic_origin_route(r.workflow_instance_step_id) o
  where r.meeting_id=p_meeting_id and r.organization_id=v_org and r.status='pending';
  return jsonb_build_object('items',v_items,'can_resolve',true);
end;
$function$;

do $$
declare f text;
begin
  foreach f in array array['qarar_governance.topic_origin_route(uuid)', 'qarar_governance.return_topic_to_origin(uuid,text,uuid,integer)',
    'qarar_governance.link_replacement_topic(uuid,uuid)', 'qarar_governance.get_topic_origin_return(uuid)'] loop
    execute format('alter function %s owner to qarar_governance_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
end $$;
alter function qarar_minutes.add_topic_return_notes(uuid,uuid,uuid[],text,text,uuid,uuid) owner to qarar_minutes_executor;
revoke all on function qarar_minutes.add_topic_return_notes(uuid,uuid,uuid[],text,text,uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function qarar_minutes.add_topic_return_notes(uuid,uuid,uuid[],text,text,uuid,uuid) to qarar_governance_executor;
grant execute on function qarar_governance.return_topic_to_origin(uuid,text,uuid,integer) to qarar_voting_executor;
grant execute on function qarar_governance.topic_origin_route(uuid) to qarar_voting_executor;
grant execute on function qarar_governance.link_replacement_topic(uuid,uuid), qarar_governance.get_topic_origin_return(uuid) to qarar_api_executor;
grant execute on function qarar_voting.resolve_rejected_vote(uuid,text,text,uuid,integer) to qarar_api_executor;

create function api_v2.return_rejected_topic_to_origin_v2(p_voting_round_id uuid, p_reason text, p_idempotency_key uuid, p_expected_version integer)
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_voting.resolve_rejected_vote($1, 'return_to_origin', $2, $3, $4)$$;
create function api_v2.get_topic_origin_return_v2(p_topic_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$select qarar_governance.get_topic_origin_return($1)$$;
create function api_v2.link_replacement_topic_v2(p_returned_topic_id uuid, p_new_topic_id uuid)
returns jsonb language sql security definer set search_path = pg_catalog as $$select qarar_governance.link_replacement_topic($1, $2)$$;
do $$
declare f text;
begin
  foreach f in array array['api_v2.return_rejected_topic_to_origin_v2(uuid,text,uuid,integer)', 'api_v2.get_topic_origin_return_v2(uuid)',
    'api_v2.link_replacement_topic_v2(uuid,uuid)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), m.module, n.nspname, false
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
join (values ('qarar_governance','topic_origin_route','governance'), ('qarar_governance','return_topic_to_origin','governance'),
  ('qarar_governance','link_replacement_topic','governance'), ('qarar_governance','get_topic_origin_return','governance'),
  ('qarar_minutes','add_topic_return_notes','minutes')) m(sch, fn, module) on m.sch = n.nspname and m.fn = p.proname
on conflict (function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
  ('v2','return_rejected_topic_to_origin_v2','qarar_voting','resolve_rejected_vote','p_voting_round_id uuid, p_reason text, p_idempotency_key uuid, p_expected_version integer','voting','authenticated'),
  ('v2','get_topic_origin_return_v2','qarar_governance','get_topic_origin_return','p_topic_id uuid','governance','authenticated'),
  ('v2','link_replacement_topic_v2','qarar_governance','link_replacement_topic','p_returned_topic_id uuid, p_new_topic_id uuid','governance','authenticated')
on conflict (api_version,contract_name,identity_arguments) do nothing;
insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values
  ('voting','qarar_governance','return_topic_to_origin','p_topic_id uuid, p_reason text, p_idempotency_key uuid, p_expected_version integer','Return a rejected topic down to its first council only after the chair''s decision'),
  ('voting','qarar_governance','topic_origin_route','p_workflow_instance_step_id uuid','Show the chair where a return ends'),
  ('governance','qarar_minutes','add_topic_return_notes','p_org uuid, p_topic_id uuid, p_unit_ids uuid[], p_note text, p_reason text, p_idempotency_key uuid, p_actor uuid','Note the return on earlier councils'' approved minutes')
on conflict do nothing;

notify pgrst,'reload schema';
commit;
