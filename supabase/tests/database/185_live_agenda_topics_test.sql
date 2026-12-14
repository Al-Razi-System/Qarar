begin;
create extension if not exists pgtap;
select plan(22);
-- Fixture: one council with a chair, a rapporteur, a member and a system admin; a finished previous meeting with a decision
-- and tasks; and the meeting in progress. Ids use the 79... prefix.
insert into qarar_core.organizations(id,code,name_ar) values('85000000-0000-0000-0000-000000000001','live185','افتتاح');
insert into auth.users(id,email) values
('85000000-0000-0000-0000-000000000002','a185@example.test'),('85000000-0000-0000-0000-000000000005','b185@example.test'),
('85000000-0000-0000-0000-000000000006','c185@example.test'),('85000000-0000-0000-0000-000000000007','d185@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('85000000-0000-0000-0000-000000000002','85000000-0000-0000-0000-000000000001','a185@example.test','مدير',true),
('85000000-0000-0000-0000-000000000005','85000000-0000-0000-0000-000000000001','b185@example.test','الرئيس',false),
('85000000-0000-0000-0000-000000000006','85000000-0000-0000-0000-000000000001','c185@example.test','عضو',false),
('85000000-0000-0000-0000-000000000007','85000000-0000-0000-0000-000000000001','d185@example.test','المقرر',false);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('85000000-0000-0000-0000-000000000003','85000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('85000000-0000-0000-0000-000000000004','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000003','c1','مجلس','active');
delete from qarar_iam.roles where organization_id='85000000-0000-0000-0000-000000000001' and code in ('council_member','council_chair','council_rapporteur');
insert into qarar_iam.roles(id,organization_id,code,name_ar,role_scope) values
('85000000-0000-0000-0000-000000000601','85000000-0000-0000-0000-000000000001','council_member','عضو','governance_unit'),
('85000000-0000-0000-0000-000000000602','85000000-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit'),
('85000000-0000-0000-0000-000000000603','85000000-0000-0000-0000-000000000001','council_rapporteur','مقرر','governance_unit');
insert into qarar_iam.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date) values
('85000000-0000-0000-0000-000000000701','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000005','85000000-0000-0000-0000-000000000004','85000000-0000-0000-0000-000000000602',current_date-90),
('85000000-0000-0000-0000-000000000702','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000006','85000000-0000-0000-0000-000000000004','85000000-0000-0000-0000-000000000601',current_date-90),
('85000000-0000-0000-0000-000000000703','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000007','85000000-0000-0000-0000-000000000004','85000000-0000-0000-0000-000000000603',current_date-90);
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
values('85000000-0000-0000-0000-000000000001','meetings.read','meetings','read','governance_unit','عرض الاجتماعات') on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '85000000-0000-0000-0000-000000000001',r.id,p.id from qarar_iam.roles r, public.permissions p
where r.organization_id='85000000-0000-0000-0000-000000000001' and r.code in ('council_member','council_chair','council_rapporteur')
 and p.organization_id='85000000-0000-0000-0000-000000000001' and p.code='meetings.read';
select qarar_governance.seed_topic_domains_v2('85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000002');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000001','M-NOW','85000000-0000-0000-0000-000000000004','الاجتماع الحالي',current_date,'85000000-0000-0000-0000-000000000002','scheduled'),
('85000000-0000-0000-0000-000000000011','85000000-0000-0000-0000-000000000001','M-PREV','85000000-0000-0000-0000-000000000004','الاجتماع السابق',current_date-30,'85000000-0000-0000-0000-000000000002','scheduled'),
('85000000-0000-0000-0000-000000000012','85000000-0000-0000-0000-000000000001','M-LATER','85000000-0000-0000-0000-000000000004','اجتماع لم يبدأ',current_date+9,'85000000-0000-0000-0000-000000000002','scheduled');
set local session_replication_role = replica;
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,status,current_unit_id) values
('85000000-0000-0000-0000-000000000031','85000000-0000-0000-0000-000000000001','T-1','موضوع أول','85000000-0000-0000-0000-000000000002','approved','85000000-0000-0000-0000-000000000004'),
('85000000-0000-0000-0000-000000000032','85000000-0000-0000-0000-000000000001','T-2','موضوع ثان','85000000-0000-0000-0000-000000000002','approved','85000000-0000-0000-0000-000000000004');
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('85000000-0000-0000-0000-000000000041','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000031',1),
('85000000-0000-0000-0000-000000000042','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000032',2),
('85000000-0000-0000-0000-000000000043','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000011','85000000-0000-0000-0000-000000000031',1);
update qarar_meetings.meetings set status='in_progress' where id='85000000-0000-0000-0000-000000000010';
update qarar_meetings.meetings set status='closed' where id='85000000-0000-0000-0000-000000000011';
-- Live topics: the chair or rapporteur adds a topic while the meeting is running, before and after the agenda is approved.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000006","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000010','موضوع من عضو عادي','وصف',false,'85000000-0000-0000-0000-0000000000a1')$$,'42501',null,'a plain member cannot add a topic');
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok($$select api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000010','قصير',null,false,'85000000-0000-0000-0000-0000000000a2')$$,'22023',null,'a too short title is refused');
select throws_ok($$select api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000012','موضوع لاجتماع لم يبدأ',null,false,'85000000-0000-0000-0000-0000000000a3')$$,'23514',null,'no live topic before the meeting starts');
select throws_ok($$select api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000011','موضوع لاجتماع مغلق',null,false,'85000000-0000-0000-0000-0000000000a4')$$,'23514',null,'no live topic after the meeting is closed');
create temp table r1 as select api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000010','موضوع أُضيف قبل إقرار الجدول','وصف الموضوع',true,'85000000-0000-0000-0000-0000000000b1') p;
grant select on r1 to authenticated;
select is((select p->>'added_stage' from r1),'during_approval','before the agenda is approved the stage is during_approval');
select is((select count(*)::int from qarar_meetings.agenda_items where meeting_id='85000000-0000-0000-0000-000000000010' and added_stage='during_approval' and requires_voting),1,'the item is on the agenda and keeps its voting choice');
select is((select p->>'agenda_item_id' from (select api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000010','موضوع أُضيف قبل إقرار الجدول','وصف الموضوع',true,'85000000-0000-0000-0000-0000000000b1') p) x),(select p->>'agenda_item_id' from r1),'the same receipt replays the same item');
select is((select count(*)::int from qarar_meetings.agenda_items where meeting_id='85000000-0000-0000-0000-000000000010'),3,'a replay adds nothing');
select lives_ok($$select api_v2.open_meeting_opening_item_v2('85000000-0000-0000-0000-000000000010','agenda_approval')$$,'the agenda approval is opened');
select lives_ok($$select api_v2.confirm_meeting_opening_item_v2('85000000-0000-0000-0000-000000000010','agenda_approval','أقر المجلس جدول الأعمال.')$$,'the agenda is approved');
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000007","role":"authenticated"}';
select is((api_v2.add_live_agenda_topic_v2('85000000-0000-0000-0000-000000000010','موضوع أضافه المقرر أثناء الاجتماع',null,false,'85000000-0000-0000-0000-0000000000b2'))->>'added_stage','during_meeting','after approval the rapporteur adds during the meeting');
select is((select count(*)::int from jsonb_array_elements(api_v2.get_meeting_agenda_structure_v2('85000000-0000-0000-0000-000000000010')->'items') i where i->>'added_stage'='during_meeting'),1,'the structure tells which items were added during the meeting');
reset role;
select is((select count(*)::int from qarar_audit.audit_logs where action='meetings.live_topic.add' and entity_id in (select id from qarar_meetings.agenda_items where meeting_id='85000000-0000-0000-0000-000000000010')),2,'each addition is audited once');
-- Governed topics: the topic already exists in the system and is picked, not typed.
set local session_replication_role = replica;
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,status,current_unit_id) values
('85000000-0000-0000-0000-000000000033','85000000-0000-0000-0000-000000000001','T-3','موضوع محوكم متاح','85000000-0000-0000-0000-000000000002','approved','85000000-0000-0000-0000-000000000004'),
('85000000-0000-0000-0000-000000000034','85000000-0000-0000-0000-000000000001','T-4','موضوع قيد الإعداد','85000000-0000-0000-0000-000000000002','new','85000000-0000-0000-0000-000000000004');
set local session_replication_role = origin;
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000006","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.add_live_governed_topic_v2('85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000033')$$,'42501',null,'a plain member cannot add a governed topic');
select throws_ok($$select api_v2.search_live_governed_topics_v2('85000000-0000-0000-0000-000000000010',null,25,0)$$,'42501',null,'a plain member cannot search the eligible topics');
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000005","role":"authenticated"}';
select is((api_v2.search_live_governed_topics_v2('85000000-0000-0000-0000-000000000010',null,25,0)->>'total')::int,1,'the search lists only the eligible topic not already on the agenda');
select throws_ok($$select api_v2.add_live_governed_topic_v2('85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000034')$$,'23514',null,'a topic that is not eligible is refused');
select is((api_v2.add_live_governed_topic_v2('85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000033'))->>'added_stage','during_meeting','the chair adds the eligible topic after the agenda is approved');
select throws_ok($$select api_v2.add_live_governed_topic_v2('85000000-0000-0000-0000-000000000010','85000000-0000-0000-0000-000000000033')$$,'PT409',null,'the same topic is not added twice');
select throws_ok($$select api_v2.add_live_governed_topic_v2('85000000-0000-0000-0000-000000000011','85000000-0000-0000-0000-000000000033')$$,'23514',null,'no governed topic after the meeting is closed');
reset role;
select is((select count(*)::int from qarar_audit.audit_logs where action='meetings.live_topic.add' and metadata->>'kind'='governed'),1,'the governed addition is audited with its kind');
select is((select count(*)::int from qarar_meetings.agenda_items where meeting_id='85000000-0000-0000-0000-000000000010' and topic_id='85000000-0000-0000-0000-000000000033' and added_stage='during_meeting'),1,'the topic is on the agenda once');
select * from finish();
rollback;
