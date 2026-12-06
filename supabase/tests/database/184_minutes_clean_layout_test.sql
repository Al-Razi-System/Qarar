-- The minutes draft carries no system identifiers, writes Arabic dates and a closing line.
-- Follow-up of docs/engineering/impact/MEETING_OPENING_SCREENS_20261206_AR.md
begin;
create extension if not exists pgtap;
select plan(10);
insert into public.organizations(id,code,name_ar) values('75000000-0000-0000-0000-000000000001','s184','محضر المقرر');
insert into auth.users(id,email) values
('75000000-0000-0000-0000-000000000011','chair@s184.test'),
('75000000-0000-0000-0000-000000000012','rapporteur@s184.test'),
('75000000-0000-0000-0000-000000000013','member@s184.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('75000000-0000-0000-0000-000000000011','75000000-0000-0000-0000-000000000001','chair@s184.test','الرئيس'),
('75000000-0000-0000-0000-000000000012','75000000-0000-0000-0000-000000000001','rapporteur@s184.test','المقرر'),
('75000000-0000-0000-0000-000000000013','75000000-0000-0000-0000-000000000001','member@s184.test','العضو');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('75000000-0000-0000-0000-000000000021','75000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='chair_and_rapporteur' where id='75000000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='75000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('75000000-0000-0000-0000-000000000031','75000000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('75000000-0000-0000-0000-000000000032','75000000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('75000000-0000-0000-0000-000000000033','75000000-0000-0000-0000-000000000001','s184_member','عضو','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('75000000-0000-0000-0000-000000000041','75000000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','إدارة الاجتماع')
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='75000000-0000-0000-0000-000000000001' and code='meetings.manage';
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('75000000-0000-0000-0000-000000000061','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000011','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000031'),
('75000000-0000-0000-0000-000000000062','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000012','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000032'),
('75000000-0000-0000-0000-000000000063','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000013','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000033');
select qarar_governance.seed_topic_domains_v2('75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000011');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,start_time,end_time,created_by_user_id,status) values
('75000000-0000-0000-0000-000000000081','75000000-0000-0000-0000-000000000001','M184','75000000-0000-0000-0000-000000000022','اجتماع المحضر',current_date,'10:00','11:00','75000000-0000-0000-0000-000000000011','waiting_for_minutes');


update qarar_meetings.meeting_opening_items set status='done', completed_at=now(), completed_by_user_id='75000000-0000-0000-0000-000000000011',
  resolution_text='أقرّ المجلس جدول الأعمال بعد حذف البند الثالث منه.', resolution_edited=true
where meeting_id='75000000-0000-0000-0000-000000000081' and item_key='agenda_approval';
update qarar_meetings.meeting_opening_items set status='done', completed_at=now(), completed_by_user_id='75000000-0000-0000-0000-000000000011'
where meeting_id='75000000-0000-0000-0000-000000000081' and item_key='previous_minutes_approval';

select is(qarar_minutes.arabic_long_date('2026-07-27'),'يوم الإثنين 27 يوليو 2026م','the date is written as a long Arabic date');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('75000000-0000-0000-0000-000000000064','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000011','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000033');
update qarar_iam.users set full_name_ar='أ العضو' where id='75000000-0000-0000-0000-000000000013';
set local session_replication_role = replica;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status) values
('75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000081','75000000-0000-0000-0000-000000000013','75000000-0000-0000-0000-000000000063','present'),
('75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000081','75000000-0000-0000-0000-000000000011','75000000-0000-0000-0000-000000000064','present');
set local session_replication_role = origin;
update qarar_iam.users set full_name_ar='أ.د الرئيس', job_title='رئيس الجامعة' where id='75000000-0000-0000-0000-000000000011';
set local role authenticated;
set local "request.jwt.claims"='{"sub":"75000000-0000-0000-0000-000000000012","role":"authenticated"}';
create temp table draft as select api_v1.generate_meeting_minutes_draft('75000000-0000-0000-0000-000000000081')->>'content_draft' as t;
grant select on draft to public;
select ok((select t from draft) !~ '[0-9]{4}-[0-9]{2}-[0-9]{2}','no ISO date is written in the minutes');
select ok((select t from draft) not like '%M184%' and (select t from draft) not like '%DEC-%' and (select t from draft) not like '%TSK-%','no meeting, decision or task identifier is written');
select ok((select t from draft) like '%**الزمان:**%' and (select t from draft) like '%**المكان:**%','time and place are written as in the council minutes');
select ok((select t from draft) like '%هذا وقد أنهى المجلس اجتماعه%','the minutes close with the adjournment sentence');
select ok((select t from draft) not like '%رقم القرار في النظام%','the system decision number line is gone');
select ok((select t from draft) like '%برئاسة الأخ أ.د الرئيس رئيس الجامعة – الرئيس وبحضور الأعضاء%','the opening sentence names the chair with title, job title and council role');
select ok((select t from draft) not like '%الرئيس الرئيس%','the council role is not repeated');
select ok((select t from draft) like '%| 1 | أ.د الرئيس | رئيس الجامعة – الرئيس |%' and (select t from draft) like '%| 2 | أ العضو | عضو |%','the chair is listed first with the council capacity, even when attendance was recorded under a member membership');
select ok((select t from draft) like '%وقد استهل الأخ رئيس المجلس الاجتماع%','the opening sentence follows the university wording');
select * from finish();
rollback;
