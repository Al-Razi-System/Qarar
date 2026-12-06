-- A council member whose role holds topics.create but not topics.read submits a topic and then reads it:
-- its requirements, workflow, attachments, references, meeting history, prior route and schedule.
-- Another member of the same role, who did not submit it, may not. This follows the topics row policy.
-- Owner decision: 1 December 2026. Impact map: docs/engineering/impact/TOPIC_SUBMITTER_READS_OWN_TOPIC_AR.md
begin;
create extension if not exists pgtap;
select plan(10);
insert into public.organizations(id,code,name_ar) values('74000000-0000-0000-0000-000000000001','s174','قراءة المقدّم');
insert into auth.users(id,email) values
('74000000-0000-0000-0000-000000000011','submitter@s174.test'),
('74000000-0000-0000-0000-000000000012','other@s174.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('74000000-0000-0000-0000-000000000011','74000000-0000-0000-0000-000000000001','submitter@s174.test','المقدّم'),
('74000000-0000-0000-0000-000000000012','74000000-0000-0000-0000-000000000001','other@s174.test','عضو آخر');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('74000000-0000-0000-0000-000000000021','74000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000021','board','مجلس الأمناء');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('74000000-0000-0000-0000-000000000031','74000000-0000-0000-0000-000000000001','s174_member','عضو مجلس','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('74000000-0000-0000-0000-000000000041','74000000-0000-0000-0000-000000000001','topics.create','topics','create','governance_unit','إنشاء موضوع')
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='74000000-0000-0000-0000-000000000001' and code='topics.create';
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('74000000-0000-0000-0000-000000000061','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000011','74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000031'),
('74000000-0000-0000-0000-000000000062','74000000-0000-0000-0000-000000000001','74000000-0000-0000-0000-000000000012','74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000031');
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('74000000-0000-0000-0000-000000000071','74000000-0000-0000-0000-000000000001','T174','موضوع المقدّم',
 '74000000-0000-0000-0000-000000000022','74000000-0000-0000-0000-000000000011','under_review');

set local role authenticated;
set local "request.jwt.claims"='{"sub":"74000000-0000-0000-0000-000000000011","role":"authenticated"}';
select ok(not qarar_iam.has_permission('topics.read','74000000-0000-0000-0000-000000000022'),'the submitter holds no topics.read on the council');
select lives_ok($$select api_v1.get_topic_requirements_status('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s requirements');
select lives_ok($$select api_v1.get_topic_workflow('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s workflow');
select lives_ok($$select api_v1.list_topic_attachments('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s attachments');
select lives_ok($$select api_v1.list_topic_regulation_references('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s references');
select lives_ok($$select api_v1.get_topic_meeting_history('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s meeting history');
select lives_ok($$select api_v1.get_topic_prior_route_request('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s prior route');
select lives_ok($$select api_v2.get_topic_schedule_occurrences_v2('74000000-0000-0000-0000-000000000071')$$,'the submitter reads his topic''s schedule');

set local "request.jwt.claims"='{"sub":"74000000-0000-0000-0000-000000000012","role":"authenticated"}';
select throws_ok($$select api_v1.get_topic_requirements_status('74000000-0000-0000-0000-000000000071')$$,'42501',null,'another member without topics.read does not read the requirements');
select throws_ok($$select api_v1.get_topic_workflow('74000000-0000-0000-0000-000000000071')$$,'42501',null,'another member without topics.read does not read the workflow');
select * from finish();
rollback;
