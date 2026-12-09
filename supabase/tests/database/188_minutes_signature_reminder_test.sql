-- Attendees who have not signed minutes out for signature are reminded in-app and by WhatsApp: days 1-3, then every third day.
-- Owner decision: 9 December 2026. Impact map: docs/engineering/impact/MINUTES_SIGNATURE_REMINDER_20261209_AR.md
begin;
create extension if not exists pgtap;
select plan(15);
insert into public.organizations(id,code,name_ar) values('88100000-0000-0000-0000-000000000001','s188','تذكير التوقيع');
insert into auth.users(id,email) values
('88100000-0000-0000-0000-000000000011','chair@s188.test'),
('88100000-0000-0000-0000-000000000012','rapporteur@s188.test'),
('88100000-0000-0000-0000-000000000013','member-a@s188.test'),
('88100000-0000-0000-0000-000000000014','member-b@s188.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('88100000-0000-0000-0000-000000000011','88100000-0000-0000-0000-000000000001','chair@s188.test','الرئيس'),
('88100000-0000-0000-0000-000000000012','88100000-0000-0000-0000-000000000001','rapporteur@s188.test','المقرر'),
('88100000-0000-0000-0000-000000000013','88100000-0000-0000-0000-000000000001','member-a@s188.test','العضو أ'),
('88100000-0000-0000-0000-000000000014','88100000-0000-0000-0000-000000000001','member-b@s188.test','العضو ب');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('88100000-0000-0000-0000-000000000021','88100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('88100000-0000-0000-0000-000000000022','88100000-0000-0000-0000-000000000001','88100000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='all_present_members' where id='88100000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='88100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('88100000-0000-0000-0000-000000000031','88100000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('88100000-0000-0000-0000-000000000032','88100000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('88100000-0000-0000-0000-000000000033','88100000-0000-0000-0000-000000000001','s188_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('88100000-0000-0000-0000-000000000061','88100000-0000-0000-0000-000000000001','88100000-0000-0000-0000-000000000011','88100000-0000-0000-0000-000000000022','88100000-0000-0000-0000-000000000031'),
('88100000-0000-0000-0000-000000000062','88100000-0000-0000-0000-000000000001','88100000-0000-0000-0000-000000000012','88100000-0000-0000-0000-000000000022','88100000-0000-0000-0000-000000000032'),
('88100000-0000-0000-0000-000000000063','88100000-0000-0000-0000-000000000001','88100000-0000-0000-0000-000000000013','88100000-0000-0000-0000-000000000022','88100000-0000-0000-0000-000000000033'),
('88100000-0000-0000-0000-000000000064','88100000-0000-0000-0000-000000000001','88100000-0000-0000-0000-000000000014','88100000-0000-0000-0000-000000000022','88100000-0000-0000-0000-000000000033');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('88100000-0000-0000-0000-000000000081','88100000-0000-0000-0000-000000000001','M188','88100000-0000-0000-0000-000000000022','اجتماع طلب الإعادة',current_date,'88100000-0000-0000-0000-000000000011','waiting_for_minutes');
update qarar_meetings.meetings set quorum_status='met' where id='88100000-0000-0000-0000-000000000081';
-- The roster is the fixture here; quorum is not under test.
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '88100000-0000-0000-0000-000000000001','88100000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.governance_unit_id='88100000-0000-0000-0000-000000000022';
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

create temp table t188(k text primary key, v text) on commit drop;
grant all on t188 to authenticated;
create function pg_temp.events() returns integer language sql as $$select count(*)::int from qarar_governance.notification_outbox where event_type='minutes.signature.reminder.due' and organization_id='88100000-0000-0000-0000-000000000001'$$;
create function pg_temp.remind(p_day date) returns integer language plpgsql as $$
declare v_before integer := pg_temp.events();
begin perform qarar_meetings.generate_minutes_signature_reminders(p_day); return pg_temp.events() - v_before; end $$;
create function pg_temp.day(n integer) returns date language sql as $$select (clock_timestamp() at time zone 'Asia/Riyadh')::date + n$$;

select is(pg_temp.remind(pg_temp.day(1)),0,'no reminder before the minutes are sent for signature');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"88100000-0000-0000-0000-000000000012","role":"authenticated"}';
select api_v1.save_meeting_minutes_draft('88100000-0000-0000-0000-000000000081','نص محضر اجتماع تذكير التوقيع النهائي');
select api_v1.submit_meeting_minutes('88100000-0000-0000-0000-000000000081','نص محضر اجتماع تذكير التوقيع النهائي',(api_v1.get_meeting_minutes('88100000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz);
reset role;
select is(pg_temp.remind(pg_temp.day(0)),0,'no reminder on the day the minutes are sent');
select is(pg_temp.remind(pg_temp.day(1)),4,'the next day every attendee who has not signed is reminded');
select is(pg_temp.remind(pg_temp.day(1)),0,'running again the same day writes nothing');
select is((select payload->>'days_waiting'||'|'||(payload->>'signed_count')||'/'||(payload->>'total_count')||'|'||(payload->>'title_ar') from qarar_governance.notification_outbox
  where event_type='minutes.signature.reminder.due' and payload->>'recipient_user_id'='88100000-0000-0000-0000-000000000013'),'1|0/4|اجتماع طلب الإعادة','the reminder says how long and how many have signed');
select is((select link_path from qarar_governance.user_notifications where user_id='88100000-0000-0000-0000-000000000013' and title_ar='محضر بانتظار توقيعك'),
  '/admin/meetings/88100000-0000-0000-0000-000000000081/minutes','the in-app reminder opens the minutes page');

-- Member B signs: no more reminders for them.
set local role authenticated;
set local "request.jwt.claims"='{"sub":"88100000-0000-0000-0000-000000000014","role":"authenticated"}';
select api_v1.sign_meeting_minutes_approval((a->>'id')::uuid,'[[[0,0],[10,10]]]'::jsonb,(a->>'updated_at')::timestamptz)
from jsonb_array_elements(api_v1.get_meeting_minutes('88100000-0000-0000-0000-000000000081')->'approvals') a where (a->>'can_respond')::boolean;
reset role;
select is(pg_temp.remind(pg_temp.day(2)),3,'whoever signed is not reminded');
select is(pg_temp.remind(pg_temp.day(3)),3,'the third day still reminds');
select is(pg_temp.remind(pg_temp.day(4)),0,'the fourth day is silent');
select is(pg_temp.remind(pg_temp.day(6)),3,'then every third day');
select is((select count(*)::int from qarar_governance.notification_outbox where event_type='minutes.signature.reminder.due' and payload->>'recipient_user_id'='88100000-0000-0000-0000-000000000014'),1,'the signer got only the reminder before signing');

-- Once the minutes are approved nobody is reminded.
update qarar_minutes.minute_approvals set approval_status='approved' where minute_id=(select id from qarar_minutes.meeting_minutes where meeting_id='88100000-0000-0000-0000-000000000081') and user_id<>'88100000-0000-0000-0000-000000000013';
update qarar_minutes.meeting_minutes set status='approved' where meeting_id='88100000-0000-0000-0000-000000000081';
select is(pg_temp.remind(pg_temp.day(9)),0,'approved minutes send no reminder, even to someone who has not signed');

select is(qarar_governance.notification_template_code('minutes.signature.reminder.due','{}'),'minutes_signature_reminder','the event maps to its message');
select ok(qarar_governance.notification_template_enabled('88100000-0000-0000-0000-000000000001','minutes_signature_reminder')
  and (select prosrc like '%minutes.signature.reminder.due%' from pg_proc where oid='qarar_governance.claim_whatsapp_notification_outbox(uuid,uuid,integer,integer)'::regprocedure),
  'the message is on by default and the WhatsApp worker claims the event');
update qarar_iam.users set is_system_admin=true where id='88100000-0000-0000-0000-000000000011';
set local role authenticated;
set local "request.jwt.claims"='{"sub":"88100000-0000-0000-0000-000000000011","role":"authenticated"}';
select is((select t->>'label'||'='||(t->>'enabled') from jsonb_array_elements(api_v1.admin_get_notification_workspace()->'templates') t where t->>'code'='minutes_signature_reminder'),
  'تذكير بتوقيع المحضر=true','the administrator sees the message in the notification settings');
select * from finish(); rollback;
