-- The meeting-types screen sets a type's kind; the follow-up centre keeps extraordinary meetings out of the cycle.
-- Impact map: docs/engineering/impact/MEETING_KIND_REGULAR_EXTRAORDINARY_AR.md
begin;
create extension if not exists pgtap;
select plan(7);
insert into public.organizations(id,code,name_ar) values
('b7100000-0000-0000-0000-000000000001','s171-prod','Decision Edit Production'),
('b7100000-0000-0000-0000-000000000002','s171-foreign','Decision Edit Foreign');
insert into auth.users(id,email) values
('b7100000-0000-0000-0000-000000000011','chair@s171.test'),
('b7100000-0000-0000-0000-000000000012','rapporteur@s171.test'),
('b7100000-0000-0000-0000-000000000013','member@s171.test'),
('b7100000-0000-0000-0000-000000000014','foreign@s171.test'),
('b7100000-0000-0000-0000-000000000015','sysadmin@s171.test'),
('b7100000-0000-0000-0000-000000000016','secretary@s171.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('b7100000-0000-0000-0000-000000000011','b7100000-0000-0000-0000-000000000001','chair@s171.test','Council Chair'),
('b7100000-0000-0000-0000-000000000012','b7100000-0000-0000-0000-000000000001','rapporteur@s171.test','Council Rapporteur'),
('b7100000-0000-0000-0000-000000000013','b7100000-0000-0000-0000-000000000001','member@s171.test','Council Member'),
('b7100000-0000-0000-0000-000000000014','b7100000-0000-0000-0000-000000000002','foreign@s171.test','Foreign'),
('b7100000-0000-0000-0000-000000000016','b7100000-0000-0000-0000-000000000001','secretary@s171.test','Council Secretary');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('b7100000-0000-0000-0000-000000000015','b7100000-0000-0000-0000-000000000001','sysadmin@s171.test','System Admin',true);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('b7100000-0000-0000-0000-000000000021','b7100000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('b7100000-0000-0000-0000-000000000022','b7100000-0000-0000-0000-000000000001',
 'b7100000-0000-0000-0000-000000000021','main','Main Council',60);
update qarar_core.governance_units set minute_approval_rule='all_present_members'
where id='b7100000-0000-0000-0000-000000000022';
-- Organizations are seeded with empty council leadership roles; use fixed ids instead.
delete from public.roles where organization_id='b7100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('b7100000-0000-0000-0000-000000000031','b7100000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('b7100000-0000-0000-0000-000000000032','b7100000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('b7100000-0000-0000-0000-000000000033','b7100000-0000-0000-0000-000000000001','s171_member','Member','governance_unit'),
('b7100000-0000-0000-0000-000000000034','b7100000-0000-0000-0000-000000000001','s171_secretary','Secretary','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('b7100000-0000-0000-0000-000000000041','b7100000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','Manage meeting'),
('b7100000-0000-0000-0000-000000000042','b7100000-0000-0000-0000-000000000001','attendance.read','attendance','read','governance_unit','Read attendance'),
('b7100000-0000-0000-0000-000000000043','b7100000-0000-0000-0000-000000000001','attendance.manage','attendance','manage','governance_unit','Manage attendance'),
('b7100000-0000-0000-0000-000000000044','b7100000-0000-0000-0000-000000000001','quorum.read','quorum','read','governance_unit','Read quorum'),
('b7100000-0000-0000-0000-000000000045','b7100000-0000-0000-0000-000000000001','quorum.manage','quorum','manage','governance_unit','Manage quorum'),
('b7100000-0000-0000-0000-000000000046','b7100000-0000-0000-0000-000000000001','voting.read','voting','read','governance_unit','Read voting'),
('b7100000-0000-0000-0000-000000000047','b7100000-0000-0000-0000-000000000001','voting.manage','voting','manage','governance_unit','Manage voting'),
('b7100000-0000-0000-0000-000000000048','b7100000-0000-0000-0000-000000000001','voting.cast','voting','cast','governance_unit','Cast vote'),
('b7100000-0000-0000-0000-000000000049','b7100000-0000-0000-0000-000000000001','attendance.check_in','attendance','check_in','governance_unit','Self check-in'),
('b7100000-0000-0000-0000-000000000050','b7100000-0000-0000-0000-000000000001','attendance.verify','attendance','verify','governance_unit','Verify attendance'),
('b7100000-0000-0000-0000-000000000051','b7100000-0000-0000-0000-000000000001','attendance.override','attendance','override','governance_unit','Override attendance'),
('b7100000-0000-0000-0000-000000000052','b7100000-0000-0000-0000-000000000001','attendance.lock','attendance','lock','governance_unit','Lock attendance'),
('b7100000-0000-0000-0000-000000000053','b7100000-0000-0000-0000-000000000001','topics.read','topics','read','governance_unit','Read governed topics'),
('b7100000-0000-0000-0000-000000000054','b7100000-0000-0000-0000-000000000001','agenda.manage','agenda','manage','governance_unit','Manage agenda'),
('b7100000-0000-0000-0000-000000000055','b7100000-0000-0000-0000-000000000001','decisions.read','decisions','read','governance_unit','Read decisions'),
('b7100000-0000-0000-0000-000000000056','b7100000-0000-0000-0000-000000000001','meetings.create','meetings','create','governance_unit','Create meeting')
on conflict (organization_id,code) do nothing;
-- The chair, and an administrative secretary who is not council leadership,
-- hold every permission of the council.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b7100000-0000-0000-0000-000000000001',role_id,p.id
from public.permissions p
cross join (values ('b7100000-0000-0000-0000-000000000031'::uuid),('b7100000-0000-0000-0000-000000000034'::uuid)) r(role_id)
where p.organization_id='b7100000-0000-0000-0000-000000000001'
  and p.code in ('meetings.manage','attendance.read','attendance.manage','quorum.read','quorum.manage','voting.read','voting.manage','voting.cast','attendance.check_in','attendance.verify','attendance.override','attendance.lock','topics.read','agenda.manage','decisions.read','meetings.create');
-- The rapporteur is contextual council leadership without a copied agenda permission.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b7100000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000032',id
from public.permissions where organization_id='b7100000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','topics.read','decisions.read');
-- A member reads decisions and votes, nothing more.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b7100000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000033',id
from public.permissions where organization_id='b7100000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','decisions.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('b7100000-0000-0000-0000-000000000061','b7100000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000011','b7100000-0000-0000-0000-000000000022','b7100000-0000-0000-0000-000000000031'),
('b7100000-0000-0000-0000-000000000062','b7100000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000012','b7100000-0000-0000-0000-000000000022','b7100000-0000-0000-0000-000000000032'),
('b7100000-0000-0000-0000-000000000063','b7100000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000013','b7100000-0000-0000-0000-000000000022','b7100000-0000-0000-0000-000000000033');


insert into qarar_meetings.meeting_types(id,organization_id,code,name_ar,kind) values
('b7100000-0000-0000-0000-0000000000a1','b7100000-0000-0000-0000-000000000001','regular','اجتماع حوكمي','regular'),
('b7100000-0000-0000-0000-0000000000a2','b7100000-0000-0000-0000-000000000001','extraordinary','اجتماع استثنائي','extraordinary');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,meeting_type_id,title_ar,scheduled_date,created_by_user_id,status) values
('b7100000-0000-0000-0000-0000000000b1','b7100000-0000-0000-0000-000000000001','M171-R','b7100000-0000-0000-0000-000000000022','b7100000-0000-0000-0000-0000000000a1','اجتماع الدورة',current_date-20,'b7100000-0000-0000-0000-000000000011','closed'),
('b7100000-0000-0000-0000-0000000000b2','b7100000-0000-0000-0000-000000000001','M171-X','b7100000-0000-0000-0000-000000000022','b7100000-0000-0000-0000-0000000000a2','اجتماع طارئ',current_date-10,'b7100000-0000-0000-0000-000000000011','closed');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"b7100000-0000-0000-0000-000000000015","role":"authenticated"}';
select is(api_v2.admin_create_meeting_type_v2('اجتماع طارئ عاجل','لحالات الطوارئ','extraordinary')->>'kind','extraordinary','an administrator creates a type with its kind');
select is(api_v2.admin_create_meeting_type_v2('اجتماع اعتيادي')->>'kind','regular','a type is regular unless said otherwise');
select throws_ok($$select api_v2.admin_create_meeting_type_v2('نوع غريب',null,'weekly')$$,'22023',null,'an unknown kind is refused');
select is((select count(*)::int from jsonb_array_elements(api_v1.admin_list_meeting_types(null,null)->'items') i where i->>'kind'='extraordinary'),2,'the list carries each type kind');
set local "request.jwt.claims"='{"sub":"b7100000-0000-0000-0000-000000000011","role":"authenticated"}';
select throws_ok($$select api_v2.admin_create_meeting_type_v2('نوع من رئيس',null,'regular')$$,'42501',null,'a council chair does not manage meeting types');
reset role;
select is((select outcome from qarar_meetings.council_sessions_v2('b7100000-0000-0000-0000-000000000001',array['b7100000-0000-0000-0000-000000000022'::uuid],(select academic_year_start from qarar_meetings.meetings where id='b7100000-0000-0000-0000-0000000000b2')) where meeting_id='b7100000-0000-0000-0000-0000000000b2'),'extraordinary','an extraordinary meeting is not measured against the plan');
select isnt((select outcome from qarar_meetings.council_sessions_v2('b7100000-0000-0000-0000-000000000001',array['b7100000-0000-0000-0000-000000000022'::uuid],(select academic_year_start from qarar_meetings.meetings where id='b7100000-0000-0000-0000-0000000000b1')) where meeting_id='b7100000-0000-0000-0000-0000000000b1'),'extraordinary','a regular meeting keeps its cycle outcome');
select * from finish();
rollback;
