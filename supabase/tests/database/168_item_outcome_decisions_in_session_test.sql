begin;
create extension if not exists pgtap;
select plan(14);

insert into public.organizations(id,code,name_ar) values
('b6800000-0000-0000-0000-000000000001','s168-prod','Decision Edit Production'),
('b6800000-0000-0000-0000-000000000002','s168-foreign','Decision Edit Foreign');
insert into auth.users(id,email) values
('b6800000-0000-0000-0000-000000000011','chair@s168.test'),
('b6800000-0000-0000-0000-000000000012','rapporteur@s168.test'),
('b6800000-0000-0000-0000-000000000013','member@s168.test'),
('b6800000-0000-0000-0000-000000000014','foreign@s168.test'),
('b6800000-0000-0000-0000-000000000015','sysadmin@s168.test'),
('b6800000-0000-0000-0000-000000000016','secretary@s168.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('b6800000-0000-0000-0000-000000000011','b6800000-0000-0000-0000-000000000001','chair@s168.test','Council Chair'),
('b6800000-0000-0000-0000-000000000012','b6800000-0000-0000-0000-000000000001','rapporteur@s168.test','Council Rapporteur'),
('b6800000-0000-0000-0000-000000000013','b6800000-0000-0000-0000-000000000001','member@s168.test','Council Member'),
('b6800000-0000-0000-0000-000000000014','b6800000-0000-0000-0000-000000000002','foreign@s168.test','Foreign'),
('b6800000-0000-0000-0000-000000000016','b6800000-0000-0000-0000-000000000001','secretary@s168.test','Council Secretary');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('b6800000-0000-0000-0000-000000000015','b6800000-0000-0000-0000-000000000001','sysadmin@s168.test','System Admin',true);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('b6800000-0000-0000-0000-000000000021','b6800000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000001',
 'b6800000-0000-0000-0000-000000000021','main','Main Council',60);
update qarar_core.governance_units set minute_approval_rule='all_present_members'
where id='b6800000-0000-0000-0000-000000000022';
-- Organizations are seeded with empty council leadership roles; use fixed ids instead.
delete from public.roles where organization_id='b6800000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('b6800000-0000-0000-0000-000000000031','b6800000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('b6800000-0000-0000-0000-000000000032','b6800000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('b6800000-0000-0000-0000-000000000033','b6800000-0000-0000-0000-000000000001','s168_member','Member','governance_unit'),
('b6800000-0000-0000-0000-000000000034','b6800000-0000-0000-0000-000000000001','s168_secretary','Secretary','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('b6800000-0000-0000-0000-000000000041','b6800000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','Manage meeting'),
('b6800000-0000-0000-0000-000000000042','b6800000-0000-0000-0000-000000000001','attendance.read','attendance','read','governance_unit','Read attendance'),
('b6800000-0000-0000-0000-000000000043','b6800000-0000-0000-0000-000000000001','attendance.manage','attendance','manage','governance_unit','Manage attendance'),
('b6800000-0000-0000-0000-000000000044','b6800000-0000-0000-0000-000000000001','quorum.read','quorum','read','governance_unit','Read quorum'),
('b6800000-0000-0000-0000-000000000045','b6800000-0000-0000-0000-000000000001','quorum.manage','quorum','manage','governance_unit','Manage quorum'),
('b6800000-0000-0000-0000-000000000046','b6800000-0000-0000-0000-000000000001','voting.read','voting','read','governance_unit','Read voting'),
('b6800000-0000-0000-0000-000000000047','b6800000-0000-0000-0000-000000000001','voting.manage','voting','manage','governance_unit','Manage voting'),
('b6800000-0000-0000-0000-000000000048','b6800000-0000-0000-0000-000000000001','voting.cast','voting','cast','governance_unit','Cast vote'),
('b6800000-0000-0000-0000-000000000049','b6800000-0000-0000-0000-000000000001','attendance.check_in','attendance','check_in','governance_unit','Self check-in'),
('b6800000-0000-0000-0000-000000000050','b6800000-0000-0000-0000-000000000001','attendance.verify','attendance','verify','governance_unit','Verify attendance'),
('b6800000-0000-0000-0000-000000000051','b6800000-0000-0000-0000-000000000001','attendance.override','attendance','override','governance_unit','Override attendance'),
('b6800000-0000-0000-0000-000000000052','b6800000-0000-0000-0000-000000000001','attendance.lock','attendance','lock','governance_unit','Lock attendance'),
('b6800000-0000-0000-0000-000000000053','b6800000-0000-0000-0000-000000000001','topics.read','topics','read','governance_unit','Read governed topics'),
('b6800000-0000-0000-0000-000000000054','b6800000-0000-0000-0000-000000000001','agenda.manage','agenda','manage','governance_unit','Manage agenda'),
('b6800000-0000-0000-0000-000000000055','b6800000-0000-0000-0000-000000000001','decisions.read','decisions','read','governance_unit','Read decisions')
on conflict (organization_id,code) do nothing;
-- The chair, and an administrative secretary who is not council leadership,
-- hold every permission of the council.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b6800000-0000-0000-0000-000000000001',role_id,p.id
from public.permissions p
cross join (values ('b6800000-0000-0000-0000-000000000031'::uuid),('b6800000-0000-0000-0000-000000000034'::uuid)) r(role_id)
where p.organization_id='b6800000-0000-0000-0000-000000000001'
  and p.code in ('meetings.manage','attendance.read','attendance.manage','quorum.read','quorum.manage','voting.read','voting.manage','voting.cast','attendance.check_in','attendance.verify','attendance.override','attendance.lock','topics.read','agenda.manage','decisions.read');
-- The rapporteur is contextual council leadership without a copied agenda permission.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000032',id
from public.permissions where organization_id='b6800000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','topics.read','decisions.read');
-- A member reads decisions and votes, nothing more.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000033',id
from public.permissions where organization_id='b6800000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','decisions.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('b6800000-0000-0000-0000-000000000061','b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000011','b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000031'),
('b6800000-0000-0000-0000-000000000062','b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000012','b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000032'),
('b6800000-0000-0000-0000-000000000063','b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000013','b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000033');
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('b6800000-0000-0000-0000-000000000071','b6800000-0000-0000-0000-000000000001','TOP-S168','Decision Topic',
 'b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000011','approved');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('b6800000-0000-0000-0000-000000000081','b6800000-0000-0000-0000-000000000001','MTG-S168-1','b6800000-0000-0000-0000-000000000022','Decision Meeting',current_date,'b6800000-0000-0000-0000-000000000011','ready_to_start');
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('b6800000-0000-0000-0000-000000000072','b6800000-0000-0000-0000-000000000001','TOP-S168-2','Report Topic',
 'b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000011','approved'),
('b6800000-0000-0000-0000-000000000073','b6800000-0000-0000-0000-000000000001','TOP-S168-3','Second Report',
 'b6800000-0000-0000-0000-000000000022','b6800000-0000-0000-0000-000000000011','approved');
insert into public.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('b6800000-0000-0000-0000-000000000091','b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000081','b6800000-0000-0000-0000-000000000071',1),
('b6800000-0000-0000-0000-000000000092','b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000081','b6800000-0000-0000-0000-000000000072',2),
('b6800000-0000-0000-0000-000000000093','b6800000-0000-0000-0000-000000000001','b6800000-0000-0000-0000-000000000081','b6800000-0000-0000-0000-000000000073',3);
update qarar_topics.topics set governance_source='custom',meeting_scope_id='b6800000-0000-0000-0000-000000000081' where id in ('b6800000-0000-0000-0000-000000000072','b6800000-0000-0000-0000-000000000073');
update qarar_meetings.agenda_items set requires_voting=false where id in ('b6800000-0000-0000-0000-000000000092','b6800000-0000-0000-0000-000000000093');

create temporary table s168_state(round_id uuid);
insert into s168_state default values;
grant select,insert,update,delete on s168_state to authenticated;
set local role authenticated;
set local "request.jwt.claims"='{"sub":"b6800000-0000-0000-0000-000000000011","role":"authenticated"}';
select api_v1.open_meeting_session('b6800000-0000-0000-0000-000000000081',(select updated_at from public.meetings where id='b6800000-0000-0000-0000-000000000081'));
select api_v1.verify_attendance(ar.id,case when ar.user_id='b6800000-0000-0000-0000-000000000013' then 'absent' else 'present' end,'Verified in the room',ar.updated_at)
from public.attendance_records ar where ar.meeting_id='b6800000-0000-0000-0000-000000000081';
select api_v1.recalculate_meeting_quorum('b6800000-0000-0000-0000-000000000081',true);
select api_v1.lock_attendance_roster('b6800000-0000-0000-0000-000000000081',(select updated_at from public.meetings where id='b6800000-0000-0000-0000-000000000081'));
select api_v1.apply_quorum_failure('b6800000-0000-0000-0000-000000000081','continue','استكمال الاختبار بقرار الرئيس',(select updated_at from public.meetings where id='b6800000-0000-0000-0000-000000000081'))
where (api_v1.get_meeting_session_detail('b6800000-0000-0000-0000-000000000081')->'quorum'->>'quorum_status')<>'met';
select api_v1.update_agenda_discussion('b6800000-0000-0000-0000-000000000092','under_discussion','عرض التقرير على المجلس',(select updated_at from public.agenda_items where id='b6800000-0000-0000-0000-000000000092'));
select throws_ok($$select api_v2.record_agenda_item_decision_v2('b6800000-0000-0000-0000-000000000092','أحيط المجلس علماً بالتقرير.')$$,'55000',null,'an item still under discussion has no decision yet');
select api_v1.update_agenda_discussion('b6800000-0000-0000-0000-000000000092','discussed','ناقش المجلس التقرير وأبدى ملاحظاته',(select updated_at from public.agenda_items where id='b6800000-0000-0000-0000-000000000092'));
set local "request.jwt.claims"='{"sub":"b6800000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v2.record_agenda_item_decision_v2('b6800000-0000-0000-0000-000000000092','أحيط المجلس علماً بالتقرير.')$$,'42501',null,'an ordinary member cannot write the decision');
set local "request.jwt.claims"='{"sub":"b6800000-0000-0000-0000-000000000012","role":"authenticated"}';
select is(api_v2.record_agenda_item_decision_v2('b6800000-0000-0000-0000-000000000092','أحيط المجلس علماً بالتقرير.')->>'outcome_kind','acknowledgement','the rapporteur writes the acknowledgement of a discussion-only item');
select is(api_v2.record_agenda_item_decision_v2('b6800000-0000-0000-0000-000000000092','نص ثانٍ لا يحل محل الأول.')->>'already_exists','true','a second call returns the existing decision');
select is((select count(*)::int from qarar_decisions.decisions where agenda_item_id='b6800000-0000-0000-0000-000000000092'),1,'and creates no duplicate');
set local "request.jwt.claims"='{"sub":"b6800000-0000-0000-0000-000000000011","role":"authenticated"}';
select api_v1.update_agenda_discussion('b6800000-0000-0000-0000-000000000091','under_discussion','افتتاح المناقشة',(select updated_at from public.agenda_items where id='b6800000-0000-0000-0000-000000000091'));
select api_v1.update_agenda_discussion('b6800000-0000-0000-0000-000000000091','discussed','ملخص المناقشة قبل التصويت',(select updated_at from public.agenda_items where id='b6800000-0000-0000-0000-000000000091'));
select lives_ok($$update s168_state set round_id=(api_v1.open_voting_round('b6800000-0000-0000-0000-000000000091',(select updated_at from public.meetings where id='b6800000-0000-0000-0000-000000000081'))->>'voting_round_id')::uuid$$,'vote opens');
select throws_ok($$select api_v2.record_agenda_item_decision_v2('b6800000-0000-0000-0000-000000000091','قرر المجلس عدم الموافقة على الطلب.')$$,'55000',null,'no decision while the vote is open');
select lives_ok($$select api_v1.cast_vote((select round_id from s168_state),'reject',null)$$,'the chair votes against');
set local "request.jwt.claims"='{"sub":"b6800000-0000-0000-0000-000000000012","role":"authenticated"}';
select lives_ok($$select api_v1.cast_vote((select round_id from s168_state),'reject',null)$$,'the rapporteur votes against');
set local "request.jwt.claims"='{"sub":"b6800000-0000-0000-0000-000000000011","role":"authenticated"}';
select lives_ok($$select api_v1.close_voting_round((select round_id from s168_state),'اكتمل تصويت الحاضرين')$$,'vote closes');
select is((select result from qarar_voting.voting_rounds where id=(select round_id from s168_state)),'rejected','the council rejected the item');
select is(api_v2.record_agenda_item_decision_v2('b6800000-0000-0000-0000-000000000091','قرر المجلس عدم الموافقة على الطلب لعدم اكتمال مسوغاته.')->>'outcome_kind','rejection','the chair writes the rejection decision during the session');
select api_v1.update_agenda_discussion('b6800000-0000-0000-0000-000000000093','under_discussion','عرض التقرير الثاني',(select updated_at from public.agenda_items where id='b6800000-0000-0000-0000-000000000093'));
select api_v1.update_agenda_discussion('b6800000-0000-0000-0000-000000000093','discussed','ناقش المجلس التقرير الثاني',(select updated_at from public.agenda_items where id='b6800000-0000-0000-0000-000000000093'));
select lives_ok($$select api_v1.complete_meeting_session('b6800000-0000-0000-0000-000000000081',(select updated_at from public.meetings where id='b6800000-0000-0000-0000-000000000081'))$$,'the session ends');
select is((select outcome_kind||'|'||decision_text from qarar_decisions.decisions where agenda_item_id='b6800000-0000-0000-0000-000000000093'),'acknowledgement|أحيط المجلس علماً بـ«Second Report».','a discussion-only item left without a decision gets its acknowledgement at session end');
select * from finish();
rollback;
