-- A classification whose route cannot start from a council is no longer offered for it, and a
-- route problem is explained as such. Before: a type allowed for a council by its origin scope but
-- whose route steps (by class) never reach that council was listed, and preparing it failed with the
-- generic "complete the requirements before sending the bundle" copy, a dead end with no explanation.
begin;

-- Whether every step of the effective route of a version resolves to a council from this origin.
create function qarar_governance.topic_route_reachable_from(p_version_id uuid, p_origin_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog as $$
  select coalesce((
    select bool_and(qarar_governance.resolve_step_unit(b.organization_id, p_origin_id, s.governance_unit_id, s.governance_class_id) is not null)
    from qarar_governance.topic_type_workflow_bindings_v2 b
    join qarar_governance.workflow_template_steps s
      on s.workflow_template_version_id = b.workflow_template_version_id and s.organization_id = b.organization_id
    where b.topic_type_version_id = p_version_id and b.organization_id = qarar_iam.current_organization_id() and b.status = 'effective'
  ), true)
$$;
alter function qarar_governance.topic_route_reachable_from(uuid, uuid) owner to qarar_governance_executor;
revoke all on function qarar_governance.topic_route_reachable_from(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function qarar_governance.list_effective_topic_types_v2(p_origin_governance_unit_id uuid, p_effective_on date default current_date)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare result jsonb;
begin
 result:=qarar_governance.list_effective_topic_types_before_availability_v2(p_origin_governance_unit_id,p_effective_on);
 return coalesce((select jsonb_agg(x) from jsonb_array_elements(result) x join qarar_governance.topic_type_versions_v2 v on v.id=(x->>'topic_type_version_id')::uuid and v.organization_id=qarar_iam.current_organization_id() join qarar_governance.topic_types_v2 t on t.id=v.topic_type_id and t.organization_id=v.organization_id
   where t.is_enabled and qarar_governance.topic_route_reachable_from(v.id,p_origin_governance_unit_id)),'[]'::jsonb);
end $$;

create or replace function api_v2.governance_error_envelope(p_sqlstate text, p_message text, p_trace_id uuid)
returns jsonb language plpgsql immutable security definer set search_path = pg_catalog as $$
declare v_code text;v_copy text;
begin
  if p_sqlstate='P0002' then v_code:='MODEL_BUNDLE_NOT_FOUND';v_copy:='تعذر العثور على حزمة الحوكمة المطلوبة.';
  elsif p_sqlstate in ('40001','PT409') then v_code:='MODEL_VERSION_CONFLICT';v_copy:='تم تعديل الحزمة في جلسة أخرى. حدّث البيانات ثم أعد المحاولة.';
  elsif p_sqlstate='23P01' then v_code:='MODEL_EFFECTIVE_OVERLAP';v_copy:='توجد نسخة فعالة متداخلة للفترة المحددة.';
  elsif p_sqlstate='42501' and p_message like 'لا يجوز لمعد الحزمة%' then v_code:='MODEL_REVIEW_SEPARATION_REQUIRED';v_copy:='لا يجوز لمن أعد الحزمة اعتمادها بنفسه.';
  elsif p_sqlstate='42501' then v_code:='MODEL_PERMISSION_DENIED';v_copy:='لا تملك الصلاحية المطلوبة لهذه العملية في هذا النطاق.';
  elsif p_sqlstate='23514' and p_message like 'لا يمكن التفعيل%' then v_code:='MODEL_ACTIVATION_BLOCKED';v_copy:='لا يمكن التفعيل قبل معالجة جميع الموانع.';
  elsif p_sqlstate='23514' and p_message like 'أكمل تفعيل المجالس%' then v_code:='TOPIC_ROUTE_NOT_READY';v_copy:='مسار هذا التصنيف يمر بمجلس غير مفعّل أو لا يرتبط بالمجلس الذي اخترته. اختر مجلس تقديم يناسب مسار التصنيف أو اطلب من مسؤول النظام تفعيل المجالس.';
  elsif p_sqlstate='23514' and (p_message like 'التصنيف غير متاح للتقديم%' or p_message like 'مسار التصنيف غير متاح%') then v_code:='TOPIC_ROUTE_NOT_READY';v_copy:='مسار هذا التصنيف غير متاح للتقديم من المجلس المحدد. اختر مجلساً آخر أو تصنيفاً آخر.';
  elsif p_sqlstate='23514' then v_code:='MODEL_VALIDATION_FAILED';v_copy:='أكمل المتطلبات الموضحة قبل إرسال الحزمة.';
  elsif p_sqlstate='22023' then v_code:='MODEL_VALIDATION_FAILED';v_copy:='تحقق من الحقول المطلوبة والقيم المدخلة.';
  elsif p_sqlstate='55000' then v_code:='MODEL_BUNDLE_NOT_EDITABLE';v_copy:='لا يمكن تنفيذ الإجراء في الحالة الحالية للحزمة.';
  else v_code:='MODEL_SERVER_FAILURE';v_copy:='تعذر إتمام العملية حالياً. استخدم رقم التتبع عند التواصل مع الدعم.';
  end if;
  return jsonb_build_object('ok',false,'error_code',v_code,'message_ar',v_copy,'field_errors','[]'::jsonb,'trace_id',p_trace_id);
end $$;

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'governance', 'qarar_governance', false
from pg_proc p where p.pronamespace = 'qarar_governance'::regnamespace and p.proname = 'topic_route_reachable_from'
on conflict (function_name, identity_arguments) do update set function_oid = excluded.function_oid;

notify pgrst, 'reload schema';
commit;
