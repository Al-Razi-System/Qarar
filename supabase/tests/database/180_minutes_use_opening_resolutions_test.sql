-- The minutes draft writes the resolution the chair confirmed for each opening item, not a stock sentence.
-- Follow-up of docs/engineering/impact/MEETING_OPENING_SCREENS_20261206_AR.md
begin;
create extension if not exists pgtap;
select plan(5);
insert into public.organizations(id,code,name_ar) values('74000000-0000-0000-0000-000000000001','s180','محضر المقرر');
insert into auth.users(id,email) values
('74000000-0000-0000-0000-000000000011','chair@s180.test'),
('74000000-0000-0000-0000-000000000012','rapporteur@s180.test'),
('74000000-0000-0000-0000-000000000013','member@s180.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('74000000-0000-0000-0000-000000000011','74000000-0000-0000-0000-000000000001','chair@s180.test','الرئيس'),
('74000000-0000-0000-0000-000000000012','74000000-0000-0000-0000-000000000001','rapporteur@s180.test','المقرر'),
('74000000-0000-0000-0000-000000000013','74000000-0000-0000-0000-000000000001','member@s180.test','العضو');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('74000000-0000-0000-0000-000000000021','74000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='chair_and_rapporteur' where id='74000000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='74000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('74000000-0000-0000-0000-000000000031','74000000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('74000000-0000-0000-0000-000000000032','74000000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('74000000-0000-0000-0000-000000000033','74000000-0000-0000-0000-000000000001','s180_member','عضو','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('74000000-0000-0000-0000-000000000041','74000000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','إدارة الاجتماع')
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='74000000-0000-0000-0000-000000000001' and code='meetings.manage';
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('74000000-0000-0000-0000-000000000061','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000011','74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000031'),
('74000000-0000-0000-0000-000000000062','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000012','74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000032'),
('74000000-0000-0000-0000-000000000063','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000013','74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000033');
select qarar_governance.seed_topic_domains_v2('74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000011');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('74000000-0000-0000-0000-000000000081','74000000-0000-0000-0000-000000000001','M180','74000000-0000-0000-0000-000000000022','اجتماع المحضر',current_date,'74000000-0000-0000-0000-000000000011','waiting_for_minutes');


update qarar_meetings.meeting_opening_items set status='done', completed_at=now(), completed_by_user_id='74000000-0000-0000-0000-000000000011',
  resolution_text='أقرّ المجلس جدول الأعمال بعد حذف البند الثالث منه.', resolution_edited=true
where meeting_id='74000000-0000-0000-0000-000000000081' and item_key='agenda_approval';
update qarar_meetings.meeting_opening_items set status='done', completed_at=now(), completed_by_user_id='74000000-0000-0000-0000-000000000011'
where meeting_id='74000000-0000-0000-0000-000000000081' and item_key='previous_minutes_approval';

set local role authenticated;
set local "request.jwt.claims"='{"sub":"74000000-0000-0000-0000-000000000012","role":"authenticated"}';
create temp table draft as select api_v1.generate_meeting_minutes_draft('74000000-0000-0000-0000-000000000081')->>'content_draft' as t;
grant select on draft to public;
select ok((select t from draft) like '%أقرّ المجلس جدول الأعمال بعد حذف البند الثالث منه.%','a confirmed resolution is written into the minutes as the decision');
select ok((select t from draft) not like '%الموافقة على جدول الأعمال.%','the stock sentence is not written when a resolution was recorded');
select ok((select t from draft) like '%لا يوجد محضر سابق لهذا المجلس في النظام.%','an item confirmed before resolutions were stored keeps its old wording');
select ok((select t from draft) like '%لم تُسجَّل متابعة تنفيذ القرارات السابقة أثناء الاجتماع.%','an unconfirmed item is still reported as not recorded');
select ok((select t from draft) not like '%أقرّ المجلس جدول الأعمال بعد حذف البند الثالث منه.%أقرّ المجلس جدول الأعمال بعد حذف%','the resolution is written once');
select * from finish();
rollback;
