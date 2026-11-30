-- A meeting is regular or extraordinary; the meeting-level governance choice is retired.
-- Impact map: docs/engineering/impact/MEETING_KIND_REGULAR_EXTRAORDINARY_AR.md
begin;
create extension if not exists pgtap;
select plan(9);
insert into public.organizations(id,code,name_ar) values
('b7000000-0000-0000-0000-000000000001','s170-prod','Decision Edit Production'),
('b7000000-0000-0000-0000-000000000002','s170-foreign','Decision Edit Foreign');
insert into auth.users(id,email) values
('b7000000-0000-0000-0000-000000000011','chair@s170.test'),
('b7000000-0000-0000-0000-000000000012','rapporteur@s170.test'),
('b7000000-0000-0000-0000-000000000013','member@s170.test'),
('b7000000-0000-0000-0000-000000000014','foreign@s170.test'),
('b7000000-0000-0000-0000-000000000015','sysadmin@s170.test'),
('b7000000-0000-0000-0000-000000000016','secretary@s170.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('b7000000-0000-0000-0000-000000000011','b7000000-0000-0000-0000-000000000001','chair@s170.test','Council Chair'),
('b7000000-0000-0000-0000-000000000012','b7000000-0000-0000-0000-000000000001','rapporteur@s170.test','Council Rapporteur'),
('b7000000-0000-0000-0000-000000000013','b7000000-0000-0000-0000-000000000001','member@s170.test','Council Member'),
('b7000000-0000-0000-0000-000000000014','b7000000-0000-0000-0000-000000000002','foreign@s170.test','Foreign'),
('b7000000-0000-0000-0000-000000000016','b7000000-0000-0000-0000-000000000001','secretary@s170.test','Council Secretary');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('b7000000-0000-0000-0000-000000000015','b7000000-0000-0000-0000-000000000001','sysadmin@s170.test','System Admin',true);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('b7000000-0000-0000-0000-000000000021','b7000000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('b7000000-0000-0000-0000-000000000022','b7000000-0000-0000-0000-000000000001',
 'b7000000-0000-0000-0000-000000000021','main','Main Council',60);
update qarar_core.governance_units set minute_approval_rule='all_present_members'
where id='b7000000-0000-0000-0000-000000000022';
-- Organizations are seeded with empty council leadership roles; use fixed ids instead.
delete from public.roles where organization_id='b7000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('b7000000-0000-0000-0000-000000000031','b7000000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('b7000000-0000-0000-0000-000000000032','b7000000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('b7000000-0000-0000-0000-000000000033','b7000000-0000-0000-0000-000000000001','s170_member','Member','governance_unit'),
('b7000000-0000-0000-0000-000000000034','b7000000-0000-0000-0000-000000000001','s170_secretary','Secretary','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('b7000000-0000-0000-0000-000000000041','b7000000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','Manage meeting'),
('b7000000-0000-0000-0000-000000000042','b7000000-0000-0000-0000-000000000001','attendance.read','attendance','read','governance_unit','Read attendance'),
('b7000000-0000-0000-0000-000000000043','b7000000-0000-0000-0000-000000000001','attendance.manage','attendance','manage','governance_unit','Manage attendance'),
('b7000000-0000-0000-0000-000000000044','b7000000-0000-0000-0000-000000000001','quorum.read','quorum','read','governance_unit','Read quorum'),
('b7000000-0000-0000-0000-000000000045','b7000000-0000-0000-0000-000000000001','quorum.manage','quorum','manage','governance_unit','Manage quorum'),
('b7000000-0000-0000-0000-000000000046','b7000000-0000-0000-0000-000000000001','voting.read','voting','read','governance_unit','Read voting'),
('b7000000-0000-0000-0000-000000000047','b7000000-0000-0000-0000-000000000001','voting.manage','voting','manage','governance_unit','Manage voting'),
('b7000000-0000-0000-0000-000000000048','b7000000-0000-0000-0000-000000000001','voting.cast','voting','cast','governance_unit','Cast vote'),
('b7000000-0000-0000-0000-000000000049','b7000000-0000-0000-0000-000000000001','attendance.check_in','attendance','check_in','governance_unit','Self check-in'),
('b7000000-0000-0000-0000-000000000050','b7000000-0000-0000-0000-000000000001','attendance.verify','attendance','verify','governance_unit','Verify attendance'),
('b7000000-0000-0000-0000-000000000051','b7000000-0000-0000-0000-000000000001','attendance.override','attendance','override','governance_unit','Override attendance'),
('b7000000-0000-0000-0000-000000000052','b7000000-0000-0000-0000-000000000001','attendance.lock','attendance','lock','governance_unit','Lock attendance'),
('b7000000-0000-0000-0000-000000000053','b7000000-0000-0000-0000-000000000001','topics.read','topics','read','governance_unit','Read governed topics'),
('b7000000-0000-0000-0000-000000000054','b7000000-0000-0000-0000-000000000001','agenda.manage','agenda','manage','governance_unit','Manage agenda'),
('b7000000-0000-0000-0000-000000000055','b7000000-0000-0000-0000-000000000001','decisions.read','decisions','read','governance_unit','Read decisions'),
('b7000000-0000-0000-0000-000000000056','b7000000-0000-0000-0000-000000000001','meetings.create','meetings','create','governance_unit','Create meeting')
on conflict (organization_id,code) do nothing;
-- The chair, and an administrative secretary who is not council leadership,
-- hold every permission of the council.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b7000000-0000-0000-0000-000000000001',role_id,p.id
from public.permissions p
cross join (values ('b7000000-0000-0000-0000-000000000031'::uuid),('b7000000-0000-0000-0000-000000000034'::uuid)) r(role_id)
where p.organization_id='b7000000-0000-0000-0000-000000000001'
  and p.code in ('meetings.manage','attendance.read','attendance.manage','quorum.read','quorum.manage','voting.read','voting.manage','voting.cast','attendance.check_in','attendance.verify','attendance.override','attendance.lock','topics.read','agenda.manage','decisions.read','meetings.create');
-- The rapporteur is contextual council leadership without a copied agenda permission.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000032',id
from public.permissions where organization_id='b7000000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','topics.read','decisions.read');
-- A member reads decisions and votes, nothing more.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000033',id
from public.permissions where organization_id='b7000000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','decisions.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('b7000000-0000-0000-0000-000000000061','b7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000011','b7000000-0000-0000-0000-000000000022','b7000000-0000-0000-0000-000000000031'),
('b7000000-0000-0000-0000-000000000062','b7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000012','b7000000-0000-0000-0000-000000000022','b7000000-0000-0000-0000-000000000032'),
('b7000000-0000-0000-0000-000000000063','b7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000013','b7000000-0000-0000-0000-000000000022','b7000000-0000-0000-0000-000000000033');

insert into qarar_meetings.meeting_types(id,organization_id,code,name_ar,kind) values
('b7000000-0000-0000-0000-0000000000a1','b7000000-0000-0000-0000-000000000001','regular','اجتماع محوكم','regular'),
('b7000000-0000-0000-0000-0000000000a2','b7000000-0000-0000-0000-000000000001','extraordinary','اجتماع استثنائي','extraordinary');
create temporary table s170(regular_id uuid, extra_id uuid);
insert into s170 default values;
grant select,update on s170 to authenticated;
set local role authenticated;
set local "request.jwt.claims"='{"sub":"b7000000-0000-0000-0000-000000000011","role":"authenticated"}';
select lives_ok($$update s170 set regular_id=(api_v2.save_meeting_with_quorum_v2('create',jsonb_build_object('p_governance_unit_id','b7000000-0000-0000-0000-000000000022','p_meeting_type_id','b7000000-0000-0000-0000-0000000000a1','p_title_ar','اجتماع عادي','p_scheduled_date',current_date+10,'p_governance_mode','custom','p_client_request_id',gen_random_uuid()),51)->>'id')::uuid$$,'a regular meeting is created');
select is((select governance_mode from qarar_meetings.meetings where id=(select regular_id from s170)),'governed','the retired custom choice is saved as governed');
select throws_ok($$select api_v2.save_meeting_with_quorum_v2('create',jsonb_build_object('p_governance_unit_id','b7000000-0000-0000-0000-000000000022','p_meeting_type_id','b7000000-0000-0000-0000-0000000000a2','p_title_ar','اجتماع طارئ للمجلس','p_scheduled_date',current_date+2,'p_client_request_id',gen_random_uuid()),51)$$,'22023',null,'an extraordinary meeting needs its reason');
select lives_ok($$update s170 set extra_id=(api_v2.save_meeting_with_quorum_v2('create',jsonb_build_object('p_governance_unit_id','b7000000-0000-0000-0000-000000000022','p_meeting_type_id','b7000000-0000-0000-0000-0000000000a2','p_title_ar','اجتماع طارئ للمجلس','p_scheduled_date',current_date+2,'p_extraordinary_reason','حالة طارئة تستدعي قرار المجلس','p_client_request_id',gen_random_uuid()),51)->>'id')::uuid$$,'an extraordinary meeting is created with its reason');
select is((select schedule_exception_reason from qarar_meetings.meetings where id=(select extra_id from s170)),'حالة طارئة تستدعي قرار المجلس','its reason is kept as the outside-cycle reason');
select is(api_v1.get_meeting_detail((select extra_id from s170))->>'meeting_kind','extraordinary','the meeting detail names it extraordinary');
select throws_ok($$select api_v2.save_meeting_with_quorum_v2('series',jsonb_build_object('p_governance_unit_id','b7000000-0000-0000-0000-000000000022','p_meeting_type_id','b7000000-0000-0000-0000-0000000000a2','p_title_ar','سلسلة اجتماعات','p_first_date',current_date+3,'p_frequency','weekly','p_interval_count',1,'p_occurrence_count',2,'p_extraordinary_reason','سبب طارئ للسلسلة'),51)$$,'22023',null,'an extraordinary meeting is never a series');
select throws_ok(format($$select api_v2.save_meeting_with_quorum_v2('update',jsonb_build_object('p_meeting_id',%L,'p_meeting_type_id','b7000000-0000-0000-0000-0000000000a2','p_title_ar','اجتماع عادي','p_scheduled_date',current_date+10,'p_expected_updated_at',%L),51)$$,(select regular_id from s170),(select updated_at from qarar_meetings.meetings where id=(select regular_id from s170))),'23514',null,'a regular meeting does not become extraordinary');
reset role;
select throws_ok($$update qarar_meetings.meetings set governance_mode='custom' where id=(select regular_id from s170)$$,'23514',null,'the database keeps every meeting open to route and direct topics');
select * from finish();
rollback;
