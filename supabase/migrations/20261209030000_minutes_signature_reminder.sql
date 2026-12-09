-- Attendees who have not signed minutes out for signature are reminded in-app and by WhatsApp.
-- Owner decision: 9 December 2026. Impact map: docs/engineering/impact/MINUTES_SIGNATURE_REMINDER_20261209_AR.md
-- Apply together with the notification worker that knows the minutes_signature_reminder template.
begin;

alter table qarar_governance.notification_template_settings drop constraint notification_template_settings_template_code_check;
alter table qarar_governance.notification_template_settings add constraint notification_template_settings_template_code_check
  check (template_code = any (array['meeting_invitation','meeting_reminder','meeting_cycle_due_soon','meeting_cycle_overdue','meeting_postponed',
    'meeting_cancelled','meeting_invitation_updated','task_created_assignee','task_created_follower','task_due_soon','task_overdue',
    'task_submitted','task_returned','task_completed','oversight_violation','oversight_escalation','oversight_digest',
    'minutes_signature_reminder']));

-- One reminder per pending signer per day: on days 1, 2 and 3 after the minutes were sent, then every third day.
create function qarar_meetings.generate_minutes_signature_reminders(p_as_of date)
returns integer language plpgsql security definer set search_path=pg_catalog
as $$
declare v_count integer := 0; v_rows integer;
begin
  if p_as_of is null then raise exception using errcode='22023', message='حدد تاريخ التشغيل'; end if;
  insert into qarar_governance.notification_outbox(organization_id,aggregate_type,aggregate_id,event_type,payload,deduplication_key)
  select m.organization_id,'meeting',m.id,'minutes.signature.reminder.due',jsonb_build_object(
      'meeting_id',m.id,'title_ar',m.title_ar,'meeting_no',m.meeting_no,'scheduled_date',m.scheduled_date,
      'governance_unit_name_ar',g.name_ar,'recipient_user_id',a.user_id,'recipient_role','signer',
      'waiting_since',w.sent_on,'days_waiting',p_as_of-w.sent_on,
      'signed_count',(select count(*) from qarar_minutes.minute_approvals x where x.minute_id=mm.id and x.approval_status='approved'),
      'total_count',(select count(*) from qarar_minutes.minute_approvals x where x.minute_id=mm.id)),
    'minutes.signature.reminder.due:'||a.id||':'||p_as_of
  from qarar_minutes.minute_approvals a
  join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id and mm.organization_id=a.organization_id
  join qarar_meetings.meetings m on m.id=mm.meeting_id and m.organization_id=mm.organization_id
  join qarar_core.governance_units g on g.id=m.governance_unit_id
  cross join lateral (select (a.created_at at time zone 'Asia/Riyadh')::date as sent_on) w
  where a.approval_status='pending' and mm.status='ready_for_approval'
    and p_as_of > w.sent_on
    and (p_as_of-w.sent_on <= 3 or (p_as_of-w.sent_on) % 3 = 0)
  on conflict(organization_id,deduplication_key) do nothing;
  get diagnostics v_rows = row_count;
  v_count := v_rows;
  return v_count;
end
$$;
alter function qarar_meetings.generate_minutes_signature_reminders(date) owner to qarar_meetings_executor;
revoke all on function qarar_meetings.generate_minutes_signature_reminders(date) from public, anon, authenticated, service_role;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'meetings','qarar_meetings',false
from pg_proc p where p.oid='qarar_meetings.generate_minutes_signature_reminders(date)'::regprocedure
on conflict(function_oid) do nothing;

-- The event joins the template map, the WhatsApp worker's claim list, the in-app mirror and the settings page.
CREATE OR REPLACE FUNCTION qarar_governance.notification_template_code(p_event_type text, p_payload jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case p_event_type
    when 'meeting.invitation.requested' then 'meeting_invitation'
    when 'meeting.reminder.due' then 'meeting_reminder'
    when 'meeting.cycle.due_soon' then 'meeting_cycle_due_soon'
    when 'meeting.cycle.overdue' then 'meeting_cycle_overdue'
    when 'meeting.postponed' then 'meeting_postponed'
    when 'meeting.cancelled' then 'meeting_cancelled'
    when 'meeting.invitation.updated' then 'meeting_invitation_updated'
    when 'execution.task.due_soon' then 'task_due_soon'
    when 'execution.task.overdue' then 'task_overdue'
    when 'execution.task.submitted' then 'task_submitted'
    when 'execution.task.returned' then 'task_returned'
    when 'execution.task.completed' then 'task_completed'
    when 'execution.task.created' then case when p_payload->>'recipient_role'='follower' then 'task_created_follower' else 'task_created_assignee' end
    when 'oversight.violation.detected' then 'oversight_violation'
    when 'oversight.violation.escalated' then 'oversight_escalation'
    when 'oversight.digest' then 'oversight_digest'
    when 'minutes.signature.reminder.due' then 'minutes_signature_reminder'
  end
$function$;

CREATE OR REPLACE FUNCTION qarar_governance.claim_whatsapp_notification_outbox(p_worker_id uuid, p_lock_token uuid, p_limit integer DEFAULT 25, p_lease_seconds integer DEFAULT 60)
 RETURNS TABLE(id uuid, organization_id uuid, aggregate_type text, aggregate_id uuid, event_type text, payload jsonb, deduplication_key text, attempts integer, lock_token uuid, lease_expires_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auth', 'qarar_governance'
AS $function$
declare v_now timestamptz:=clock_timestamp();
begin
  if auth.role()<>'service_role' then raise exception using errcode='42501',message='service role required';end if;
  if p_worker_id is null or p_lock_token is null then raise exception using errcode='22023',message='worker id and lock token are required';end if;
  if p_limit is null or p_limit not between 1 and 100 then raise exception using errcode='22023',message='claim limit must be between 1 and 100';end if;
  if p_lease_seconds is null or p_lease_seconds not between 30 and 3600 then raise exception using errcode='22023',message='lease duration must be between 30 and 3600 seconds';end if;
  perform qarar_governance.recover_stale_notification_outbox();
  return query
  with candidates as (
    select o.id from qarar_governance.notification_outbox o
    where o.status in('pending','failed') and o.attempts<8 and o.available_at<=v_now
      and o.event_type in(
        'meeting.invitation.requested','meeting.reminder.due','meeting.cycle.due_soon','meeting.cycle.overdue',
        'meeting.postponed','meeting.cancelled','meeting.invitation.updated',
        'execution.task.created','execution.task.due_soon','execution.task.overdue',
        'execution.task.submitted','execution.task.returned','execution.task.completed',
        'oversight.violation.detected','oversight.violation.escalated','oversight.digest',
        'minutes.signature.reminder.due')
    order by o.available_at,o.created_at,o.id for update skip locked limit p_limit
  ),claimed as (
    update qarar_governance.notification_outbox o set
      status='processing',attempts=o.attempts+1,locked_at=v_now,locked_by_worker_id=p_worker_id,
      lock_token=p_lock_token,lease_expires_at=v_now+make_interval(secs=>p_lease_seconds),last_attempt_at=v_now
    from candidates where o.id=candidates.id returning o.*
  )
  select c.id,c.organization_id,c.aggregate_type,c.aggregate_id,c.event_type,c.payload,
         c.deduplication_key,c.attempts,c.lock_token,c.lease_expires_at
  from claimed c order by c.available_at,c.created_at,c.id;
end
$function$;

CREATE OR REPLACE FUNCTION qarar_governance.mirror_outbox_to_inbox()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare v_user uuid; v_title text; v_category text; v_link text;
begin
  if NEW.event_type like 'oversight.%' then return NEW; end if;
  v_user := qarar_audit.safe_uuid(NEW.payload->>'recipient_user_id');
  if v_user is null or not exists (select 1 from qarar_iam.users u where u.id=v_user and u.organization_id=NEW.organization_id) then return NEW; end if;
  v_title := case NEW.event_type
    when 'meeting.invitation.requested' then 'دعوة إلى اجتماع'
    when 'meeting.invitation.updated' then 'تحديث على دعوة اجتماع'
    when 'meeting.reminder.due' then 'تذكير باجتماع قادم'
    when 'meeting.cycle.due_soon' then 'اقترب موعد اجتماع دوري'
    when 'meeting.cycle.overdue' then 'انتهت فترة اجتماع دوري دون موعد'
    when 'meeting.postponed' then 'تأجيل اجتماع'
    when 'meeting.cancelled' then 'إلغاء اجتماع'
    when 'minutes.signature.reminder.due' then 'محضر بانتظار توقيعك'
    when 'execution.task.created' then 'تكليف جديد'
    when 'execution.task.due_soon' then 'اقترب موعد تكليف'
    when 'execution.task.overdue' then 'تكليف متأخر'
    when 'execution.task.submitted' then 'تكليف بانتظار المراجعة'
    when 'execution.task.returned' then 'أُعيد تكليف للاستكمال'
    when 'execution.task.completed' then 'اكتمل تكليف'
    else null end;
  if v_title is null then return NEW; end if;
  v_category := case when NEW.aggregate_type='meeting' then 'meeting' when NEW.aggregate_type='action_item' then 'task' else 'other' end;
  v_link := case when NEW.event_type='minutes.signature.reminder.due' then '/admin/meetings/'||NEW.aggregate_id||'/minutes'
                 when NEW.aggregate_type='meeting' then '/admin/meetings/'||NEW.aggregate_id
                 when NEW.aggregate_type='action_item' then '/admin/tasks?task='||NEW.aggregate_id end;
  perform qarar_governance.push_user_notification(NEW.organization_id, v_user, v_category, v_title,
    nullif(NEW.payload->>'title_ar',''), v_link, NEW.aggregate_type, NEW.aggregate_id, 'outbox:'||NEW.deduplication_key);
  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION qarar_governance.admin_get_notification_workspace(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  o uuid := qarar_iam.current_organization_id();
  base jsonb;
  templates jsonb;
  added_templates jsonb;
  oversight_templates jsonb;
  deliveries jsonb;
begin
  if not qarar_iam.is_system_admin() then
    raise exception using errcode='42501',message='هذه الصفحة متاحة لمسؤول النظام فقط';
  end if;

  base := qarar_governance.admin_get_notification_workspace_delivery_reason_base(p_limit);

  select jsonb_agg(jsonb_build_object(
    'code',v.code,'label',v.label,'description',v.description,
    'enabled',coalesce(t.enabled,true),'custom_intro',t.custom_intro,'custom_action',t.custom_action
  ) order by v.ord) into added_templates
  from (values
    (1,'meeting_postponed','تأجيل أو تعديل موعد اجتماع','إبلاغ المدعوين بالموعد المحدّث.'),
    (2,'meeting_cancelled','إلغاء اجتماع','إبلاغ المدعوين بإلغاء الاجتماع.'),
    (3,'meeting_invitation_updated','تحديث دعوة اجتماع','إبلاغ المدعوين بتغيير جدول الأعمال.'),
    (4,'minutes_signature_reminder','تذكير بتوقيع المحضر','تذكير من لم يوقّع محضراً بانتظار المصادقة: ثلاثة أيام متتالية ثم كل ثلاثة أيام.')
  ) v(ord,code,label,description)
  left join qarar_governance.notification_template_settings t
    on t.organization_id=o and t.template_code=v.code;

  select jsonb_agg(jsonb_build_object(
    'code',v.code,'label',v.label,'description',v.description,
    'enabled',qarar_governance.notification_template_enabled(o, v.code),'custom_intro',t.custom_intro,'custom_action',t.custom_action
  ) order by v.ord) into oversight_templates
  from (values
    (1,'oversight_violation','تجاوز في المجلس','إبلاغ رئيس المجلس ومقرره بتأخر يحتاج إلى معالجة. معطّل حتى تفعّله.'),
    (2,'oversight_escalation','تصعيد تجاوز','إبلاغ المتابع الأعلى بتجاوز لم يُعالَج في المهلة. معطّل حتى تفعّله.'),
    (3,'oversight_digest','ملخص المتابعة اليومي','ملخص صباحي لكل متابع بالتجاوزات المفتوحة في نطاقه. معطّل حتى تفعّله.')
  ) v(ord,code,label,description)
  left join qarar_governance.notification_template_settings t
    on t.organization_id=o and t.template_code=v.code;
  templates := coalesce(base->'templates','[]'::jsonb)||coalesce(added_templates,'[]'::jsonb)||coalesce(oversight_templates,'[]'::jsonb);

  select coalesce(jsonb_agg(item || jsonb_build_object(
    'template_label',case item->>'template_code'
      when 'meeting_postponed' then 'تأجيل أو تعديل موعد اجتماع'
      when 'meeting_cancelled' then 'إلغاء اجتماع'
      when 'meeting_invitation_updated' then 'تحديث دعوة اجتماع'
      when 'minutes_signature_reminder' then 'تذكير بتوقيع المحضر'
      when 'oversight_violation' then 'تجاوز في المجلس'
      when 'oversight_escalation' then 'تصعيد تجاوز'
      when 'oversight_digest' then 'ملخص المتابعة اليومي'
      else item->>'template_label' end,
    'error_message',case
      when d.status='skipped' and d.last_error_code='DESTINATION_INVALID'
        then 'لم يُرسل الإشعار لأن المستخدم لا يملك رقم جوال صالحًا.'
      when d.status='skipped' and d.last_error_code='EVENT_DISABLED'
        then 'لم يُرسل لأن هذا النوع من الرسائل معطّل في الإعدادات.'
      when d.status in('failed','dead_letter') and d.last_error_code='OPENWA_HTTP_400'
        then 'رفض واتساب رقم المستلم؛ تحقق من الرقم وأنه مرتبط بحساب واتساب.'
      else item->>'error_message' end
  ) order by ordinal),'[]'::jsonb) into deliveries
  from jsonb_array_elements(coalesce(base->'deliveries','[]'::jsonb)) with ordinality source(item,ordinal)
  left join qarar_governance.notification_deliveries d on d.id=(item->>'id')::uuid;

  return base||jsonb_build_object('templates',templates,'deliveries',deliveries);
end
$function$;

-- Every morning at 09:00 Riyadh (06:00 UTC).
select cron.schedule('qarar-minutes-signature-reminders', '0 6 * * *',
  $cron$select qarar_meetings.generate_minutes_signature_reminders((clock_timestamp() at time zone 'Asia/Riyadh')::date)$cron$);

notify pgrst,'reload schema';
commit;
