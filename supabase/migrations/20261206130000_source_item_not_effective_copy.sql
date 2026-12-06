-- A regulation item that is no longer in an effective version is named as such instead of the generic validation copy.
begin;

CREATE OR REPLACE FUNCTION api_v2.governance_error_envelope(p_sqlstate text, p_message text, p_trace_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
  elsif p_sqlstate='22023' and p_message like 'اختر بندًا نشطًا%' then v_code:='MODEL_SOURCE_ITEM_NOT_EFFECTIVE';v_copy:='أحد الأسانيد المحددة لم يعد ضمن لائحة نافذة. أزله من القائمة أو اختر ما يقابله ثم احفظ.';
  elsif p_sqlstate='22023' then v_code:='MODEL_VALIDATION_FAILED';v_copy:='تحقق من الحقول المطلوبة والقيم المدخلة.';
  elsif p_sqlstate='55000' and p_message like 'تم تقديم هذا الموضوع%' then v_code:='TOPIC_ALREADY_SUBMITTED';v_copy:='قُدّم هذا الموضوع بالفعل ولا يمكن تعديل طلبه. افتح الموضوع من قائمة موضوعاتك.';
  elsif p_sqlstate='55000' then v_code:='MODEL_BUNDLE_NOT_EDITABLE';v_copy:='لا يمكن تنفيذ الإجراء في الحالة الحالية للحزمة.';
  else v_code:='MODEL_SERVER_FAILURE';v_copy:='تعذر إتمام العملية حالياً. استخدم رقم التتبع عند التواصل مع الدعم.';
  end if;
  return jsonb_build_object('ok',false,'error_code',v_code,'message_ar',v_copy,'field_errors','[]'::jsonb,'trace_id',p_trace_id);
end $function$;

notify pgrst, 'reload schema';
commit;
