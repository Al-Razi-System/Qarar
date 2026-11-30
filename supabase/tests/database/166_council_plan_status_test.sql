-- A draft plan generates no meetings; both council reads must say which state the plan is in.
-- Impact map: docs/engineering/impact/COUNCIL_PLAN_STATUS_VISIBILITY_AR.md
begin;
create extension if not exists pgtap;
select plan(7);
insert into qarar_core.organizations(id,code,name_ar) values('66000000-0000-0000-0000-000000000001','ps166','حالة الخطة');
insert into auth.users(id,email) values('66000000-0000-0000-0000-000000000002','ps166@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('66000000-0000-0000-0000-000000000002','66000000-0000-0000-0000-000000000001','ps166@example.test','مدير',true);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values
('66000000-0000-0000-0000-000000000003','66000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values
('66000000-0000-0000-0000-000000000004','66000000-0000-0000-0000-000000000001','66000000-0000-0000-0000-000000000003','draft','مجلس بخطة مسودة','active'),
('66000000-0000-0000-0000-000000000005','66000000-0000-0000-0000-000000000001','66000000-0000-0000-0000-000000000003','active','مجلس بخطة نشطة','active'),
('66000000-0000-0000-0000-000000000006','66000000-0000-0000-0000-000000000001','66000000-0000-0000-0000-000000000003','none','مجلس بلا خطة','active');
insert into qarar_meetings.meeting_types(id,organization_id,code,name_ar) values
('66000000-0000-0000-0000-000000000007','66000000-0000-0000-0000-000000000001','regular','عادي');
set local "request.jwt.claims"='{"sub":"66000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}';
insert into qarar_meetings.council_meeting_plans_v2(organization_id,governance_unit_id,meeting_type_id,recurrence,status,first_meeting_date,created_by_user_id) values
('66000000-0000-0000-0000-000000000001','66000000-0000-0000-0000-000000000004','66000000-0000-0000-0000-000000000007','monthly','draft',current_date+10,'66000000-0000-0000-0000-000000000002'),
('66000000-0000-0000-0000-000000000001','66000000-0000-0000-0000-000000000005','66000000-0000-0000-0000-000000000007','monthly','draft',current_date+10,'66000000-0000-0000-0000-000000000002');
update qarar_meetings.council_meeting_plans_v2 set status='active' where governance_unit_id='66000000-0000-0000-0000-000000000005';
set local role authenticated;
create temporary table ov as select api_v2.get_council_overview_v2() p;
select is((select p->'66000000-0000-0000-0000-000000000004'->>'plan_status' from ov),'draft','a draft plan is reported as draft');
select is((select (p->'66000000-0000-0000-0000-000000000004'->>'has_plan')::boolean from ov),false,'and does not count as a working plan');
select is((select p->'66000000-0000-0000-0000-000000000005'->>'plan_status' from ov),'active','an active plan is reported as active');
select is((select (p->'66000000-0000-0000-0000-000000000005'->>'has_plan')::boolean from ov),true,'and counts as a working plan');
select is((select p->'66000000-0000-0000-0000-000000000006'->>'plan_status' from ov),null,'a council without a plan has no plan state');
select is(api_v2.admin_get_council_detail_v2('66000000-0000-0000-0000-000000000004')->'meeting_plan'->>'status','draft','council detail carries the draft state');
select is(api_v2.admin_get_council_detail_v2('66000000-0000-0000-0000-000000000005')->'meeting_plan'->>'status','active','council detail carries the active state');
select * from finish();
rollback;
