-- Owner's decision (21 December 2026): «ألغِ ميزة اعتماد استكمال المسار لأي موضوع … نريد مرونة الآن لتقبّل النظام،
-- وعند استقراره سنفرض عليهم كل شيء» — and every such passage is to be recorded so reports can show it later.
--
-- Until now, a topic submitted with «استكمال مسار سابق» waited until a second person (not the submitter) approved
-- the evidence of its earlier councils. This makes that review a per-organisation policy:
--   * qarar_governance.prior_route_review_policy: review_required, with who changed it, when and why.
--     No row means review is required, so every other organisation keeps today's behaviour.
--   * Review off: the earlier stages complete the moment the evidence is submitted (typed submission or the
--     legacy request), through the same approval step a reviewer runs, marked approval_mode = 'automatic'
--     with no reviewer, and audited as governance.prior_route.auto_approved.
--   * Review on: unchanged; a reviewed approval is marked approval_mode = 'reviewed'.
-- The university (organisation 00000000-…-0001) gets review off, and its requests still waiting for review are
-- completed now in the same way. Switching review back on is one row update; nothing else changes.
begin;

create table qarar_governance.prior_route_review_policy (
  organization_id uuid primary key references qarar_core.organizations(id) on delete restrict,
  review_required boolean not null,
  reason text not null check (char_length(btrim(reason)) >= 5),
  changed_by_user_id uuid references qarar_iam.users(id) on delete set null,
  changed_at timestamptz not null default clock_timestamp()
);
alter table qarar_governance.prior_route_review_policy owner to qarar_governance_executor;
alter table qarar_governance.prior_route_review_policy enable row level security;
revoke all on qarar_governance.prior_route_review_policy from public, anon, authenticated, service_role;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('prior_route_review_policy', 'governance', false) on conflict do nothing;

alter table qarar_governance.topic_prior_route_requests
  add column approval_mode text check (approval_mode in ('reviewed', 'automatic'));
update qarar_governance.topic_prior_route_requests set approval_mode = 'reviewed' where status = 'approved' and approval_mode is null;
-- An approved request names its reviewer, except an automatic approval, which has none by definition.
-- The rule that a reviewer is never the submitter (topic_prior_route_requests_check) is unchanged.
alter table qarar_governance.topic_prior_route_requests drop constraint topic_prior_route_requests_check1;
alter table qarar_governance.topic_prior_route_requests add constraint topic_prior_route_requests_check1 check (
  (status in ('draft', 'submitted', 'cancelled') and reviewed_by_user_id is null and reviewed_at is null)
  or (status in ('approved', 'rejected') and reviewed_at is not null
      and (reviewed_by_user_id is not null or (status = 'approved' and approval_mode = 'automatic'))));

create function qarar_governance.prior_route_review_required(p_organization_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog as $$
  select coalesce((select review_required from qarar_governance.prior_route_review_policy where organization_id = p_organization_id), true)
$$;

-- The approval step itself, shared by a reviewer's approval and the automatic one.
create function qarar_governance.apply_prior_route_approval(p_request_id uuid, p_actor uuid, p_comment text, p_mode text)
returns uuid language plpgsql volatile security definer set search_path = pg_catalog as $$
declare v_request qarar_governance.topic_prior_route_requests%rowtype; v_next uuid; v_next_sequence integer;
begin
  if p_mode not in ('reviewed', 'automatic') then raise exception using errcode = '22023', message = 'طريقة الاعتماد غير صالحة'; end if;
  select * into v_request from qarar_governance.topic_prior_route_requests where id = p_request_id for update;
  if v_request.id is null then raise exception using errcode = 'P0002', message = 'طلب استكمال المسار غير موجود'; end if;
  if v_request.status <> 'submitted' then raise exception using errcode = '55000', message = 'الطلب ليس بانتظار المراجعة'; end if;
  select max(sequence_no) + 1 into v_next_sequence from qarar_governance.topic_prior_route_step_evidence where request_id = v_request.id;
  if exists (select 1 from qarar_governance.topic_prior_route_step_evidence e where e.request_id = v_request.id
    and not exists (select 1 from qarar_governance.topic_prior_route_evidence_attachments a where a.step_evidence_id = e.id)) then
    raise exception using errcode = '23514', message = 'يوجد مجلس سابق بلا محضر أو دليل'; end if;
  update qarar_governance.workflow_instance_steps step_instance set status = 'completed', acted_by_user_id = p_actor,
    acted_at = clock_timestamp(), outcome_code = case when 'approved' = any(template_step.allowed_outcomes) then 'approved' else 'completed' end,
    comment = 'مرحلة منفذة خارج النظام ومعتمدة: ' || btrim(p_comment),
    snapshot = step_instance.snapshot || jsonb_build_object('completion_source', 'prior_external_meeting', 'prior_route_request_id', v_request.id,
      'evidence_id', evidence.id, 'meeting_date', evidence.meeting_date, 'decision_type', evidence.decision_type, 'approval_mode', p_mode)
  from qarar_governance.topic_prior_route_step_evidence evidence
  join qarar_governance.workflow_template_steps template_step on template_step.id = evidence.template_step_id
  where evidence.request_id = v_request.id and step_instance.id = evidence.workflow_instance_step_id;
  select id into v_next from qarar_governance.workflow_instance_steps where workflow_instance_id = v_request.workflow_instance_id
    and sequence_no = v_next_sequence for update;
  if v_next is null then raise exception using errcode = '23514', message = 'لا توجد مرحلة متبقية يمكن تفعيلها'; end if;
  update qarar_governance.workflow_instance_steps set status = 'active', opened_at = clock_timestamp() where id = v_next;
  update qarar_governance.workflow_instances set status = 'active', current_step_id = v_next, updated_at = clock_timestamp()
    where id = v_request.workflow_instance_id;
  update qarar_governance.topic_prior_route_requests set status = 'approved', approval_mode = p_mode,
    reviewed_by_user_id = case when p_mode = 'reviewed' then p_actor end,
    reviewed_at = clock_timestamp(), review_comment = btrim(p_comment), updated_at = clock_timestamp() where id = v_request.id;
  update qarar_governance.topic_governance_mappings set routing_status = 'routing_ready',
    snapshot = snapshot || jsonb_build_object('prior_route_status', 'approved', 'prior_route_approved_at', clock_timestamp(), 'prior_route_approval_mode', p_mode)
    where topic_id = v_request.topic_id and organization_id = v_request.organization_id;
  update qarar_topics.topics set routing_status = 'routing_ready', current_workflow_step_id = v_next,
    current_unit_id = case when topic_type_version_id is not null then (select assigned_unit_id from qarar_governance.workflow_instance_steps where id = v_next) else current_unit_id end,
    updated_at = clock_timestamp()
    where id = v_request.topic_id and organization_id = v_request.organization_id;
  if p_mode = 'automatic' then
    perform qarar_audit.append_audit_log(v_request.organization_id, 'governance.prior_route.auto_approved', 'topic_prior_route_requests', v_request.id,
      jsonb_build_object('topic_id', v_request.topic_id, 'requested_by_user_id', v_request.requested_by_user_id, 'next_step_id', v_next,
        'policy', 'review_not_required'));
  end if;
  return v_next;
end $$;

create or replace function qarar_governance.review_topic_prior_route_request(p_request_id uuid, p_action text, p_comment text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, qarar_governance as $$
declare v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid(); v_request record; v_next uuid;
begin
  perform qarar_iam.assert_permission('governance.prior_route.approve', null);
  if p_action not in ('approve', 'reject') then raise exception using errcode = '22023', message = 'الإجراء غير صالح'; end if;
  if char_length(btrim(coalesce(p_comment, ''))) < 5 then raise exception using errcode = '22023', message = 'اكتب ملاحظة المراجعة'; end if;
  select * into v_request from qarar_governance.topic_prior_route_requests where id = p_request_id and organization_id = v_org for update;
  if v_request.id is null then raise exception using errcode = 'P0002', message = 'طلب استكمال المسار غير موجود'; end if;
  if v_request.status <> 'submitted' then raise exception using errcode = '55000', message = 'الطلب ليس بانتظار المراجعة'; end if;
  if v_request.requested_by_user_id = v_actor then raise exception using errcode = '42501', message = 'لا يجوز لمقدم الطلب اعتماد أدلته بنفسه'; end if;
  if p_action = 'reject' then
    update qarar_governance.topic_prior_route_requests set status = 'rejected', reviewed_by_user_id = v_actor,
      reviewed_at = clock_timestamp(), review_comment = btrim(p_comment), updated_at = clock_timestamp() where id = v_request.id;
    update qarar_governance.topic_governance_mappings set routing_status = 'routing_blocked',
      snapshot = snapshot || jsonb_build_object('prior_route_status', 'rejected') where topic_id = v_request.topic_id and organization_id = v_org;
    update qarar_topics.topics set routing_status = 'routing_blocked', updated_at = clock_timestamp() where id = v_request.topic_id and organization_id = v_org;
  else
    v_next := qarar_governance.apply_prior_route_approval(v_request.id, v_actor, p_comment, 'reviewed');
  end if;
  perform qarar_audit.append_audit_log(v_org, 'governance.prior_route.' || p_action, 'topic_prior_route_requests', v_request.id,
    jsonb_build_object('topic_id', v_request.topic_id, 'comment', btrim(p_comment), 'next_step_id', v_next));
  return jsonb_build_object('request_id', v_request.id, 'topic_id', v_request.topic_id,
    'status', case when p_action = 'approve' then 'approved' else 'rejected' end, 'current_workflow_step_id', v_next);
end $$;

-- Typed submission: when review is off, the request is approved as soon as its evidence is attached.
do $$
declare d text;
begin
  d := pg_get_functiondef('qarar_governance.attach_typed_prior_route_v2(uuid,jsonb)'::regprocedure);
  if position('prior_route_review_required' in d) > 0 then return; end if;
  if position(' return jsonb_build_object(''request_id'',request,''prior_route_status'',''submitted''' in d) = 0 then
    raise exception 'attach_typed_prior_route_v2 changed; review this migration';
  end if;
  d := replace(d, ' return jsonb_build_object(''request_id'',request,''prior_route_status'',''submitted''',
    ' if not qarar_governance.prior_route_review_required(o) then
  perform qarar_governance.apply_prior_route_approval(request,auth.uid(),''اعتماد تلقائي: مراجعة أدلة استكمال المسار غير مطلوبة بقرار إدارة الجامعة'',''automatic'');
  return jsonb_build_object(''request_id'',request,''prior_route_status'',''approved'',''routing_status'',''routing_ready'',''approval_mode'',''automatic'',''current_workflow_step_id'',(select current_workflow_step_id from qarar_topics.topics where id=t.id));
 end if;
 return jsonb_build_object(''request_id'',request,''prior_route_status'',''submitted''');
  execute d;
end $$;

-- Legacy request flow: the same rule when the request is submitted.
do $$
declare d text;
begin
  d := pg_get_functiondef('qarar_governance.submit_topic_prior_route_request(uuid)'::regprocedure);
  if position('prior_route_review_required' in d) > 0 then return; end if;
  if position('  return jsonb_build_object(''request_id'',v_request.id,''topic_id'',v_request.topic_id,''status'',''submitted'');' in d) = 0 then
    raise exception 'submit_topic_prior_route_request changed; review this migration';
  end if;
  d := replace(d, '  return jsonb_build_object(''request_id'',v_request.id,''topic_id'',v_request.topic_id,''status'',''submitted'');',
    '  if not qarar_governance.prior_route_review_required(v_org) then
    perform qarar_governance.apply_prior_route_approval(v_request.id,auth.uid(),''اعتماد تلقائي: مراجعة أدلة استكمال المسار غير مطلوبة بقرار إدارة الجامعة'',''automatic'');
    return jsonb_build_object(''request_id'',v_request.id,''topic_id'',v_request.topic_id,''status'',''approved'',''approval_mode'',''automatic'');
  end if;
  return jsonb_build_object(''request_id'',v_request.id,''topic_id'',v_request.topic_id,''status'',''submitted'');');
  execute d;
end $$;

do $$
declare f text;
begin
  foreach f in array array['qarar_governance.prior_route_review_required(uuid)', 'qarar_governance.apply_prior_route_approval(uuid,uuid,text,text)'] loop
    execute format('alter function %s owner to qarar_governance_executor', f);
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
end $$;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'governance', 'qarar_governance', false
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'qarar_governance' and p.proname in ('prior_route_review_required', 'apply_prior_route_approval')
on conflict (function_oid) do nothing;

-- The university: review off, and its requests still waiting are completed now.
insert into qarar_governance.prior_route_review_policy(organization_id, review_required, reason)
select id, false, 'قرار مالك النظام في 21/12/2026م: مرونة مؤقتة حتى تعتاد المجالس على النظام؛ تُسجَّل كل حالة لتُعرض في التقارير.'
from qarar_core.organizations where id = '00000000-0000-0000-0000-000000000001'
on conflict (organization_id) do nothing;

do $$
declare r record;
begin
  for r in select q.id, q.requested_by_user_id from qarar_governance.topic_prior_route_requests q
    where q.status = 'submitted' and not qarar_governance.prior_route_review_required(q.organization_id)
    order by q.created_at
  loop
    perform qarar_governance.apply_prior_route_approval(r.id, r.requested_by_user_id,
      'اعتماد تلقائي: مراجعة أدلة استكمال المسار غير مطلوبة بقرار إدارة الجامعة', 'automatic');
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;
