-- Approving the minutes closes a rejected item's topic and releases an approved one to the next council.
-- The topic's status and its history are written by the topics module, so the final signature succeeds.
-- Impact map: docs/engineering/impact/RELEASE_TOPICS_AFTER_MINUTES_AR.md
begin;
create extension if not exists pgtap;
select plan(5);
insert into qarar_core.organizations(id,code,name_ar) values('72000000-0000-0000-0000-000000000001','rt172','تحرير الموضوعات');
insert into auth.users(id,email) values('72000000-0000-0000-0000-000000000002','chair172@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar) values('72000000-0000-0000-0000-000000000002','72000000-0000-0000-0000-000000000001','chair172@example.test','الرئيس');
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('72000000-0000-0000-0000-000000000003','72000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('72000000-0000-0000-0000-000000000004','72000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000003','board','مجلس الأمناء'),
('72000000-0000-0000-0000-000000000005','72000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000003','next','المجلس التالي');
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('72000000-0000-0000-0000-000000000011','72000000-0000-0000-0000-000000000001','T172-1','الميزانية','72000000-0000-0000-0000-000000000004','72000000-0000-0000-0000-000000000002','approved'),
('72000000-0000-0000-0000-000000000012','72000000-0000-0000-0000-000000000001','T172-2','الخطة','72000000-0000-0000-0000-000000000005','72000000-0000-0000-0000-000000000002','approved');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('72000000-0000-0000-0000-000000000021','72000000-0000-0000-0000-000000000001','M172','72000000-0000-0000-0000-000000000004','اجتماع الاختبار',current_date,'72000000-0000-0000-0000-000000000002','waiting_for_approval');
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order,agenda_status,voting_result) values
('72000000-0000-0000-0000-000000000031','72000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000021','72000000-0000-0000-0000-000000000011',1,'discussed','rejected'),
('72000000-0000-0000-0000-000000000032','72000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000021','72000000-0000-0000-0000-000000000012',2,'discussed','approved');
update qarar_topics.topics set status='listed' where id in ('72000000-0000-0000-0000-000000000011','72000000-0000-0000-0000-000000000012');
insert into qarar_minutes.meeting_minutes(organization_id,meeting_id,status,approved_at) values
('72000000-0000-0000-0000-000000000001','72000000-0000-0000-0000-000000000021','approved',now());
select lives_ok($$select qarar_meetings.release_approved_agenda_topics_after_minutes('72000000-0000-0000-0000-000000000021','72000000-0000-0000-0000-000000000002')$$,'approving the minutes settles the agenda topics');
select is((select status from qarar_topics.topics where id='72000000-0000-0000-0000-000000000011'),'rejected','the rejected item closes its topic');
select is((select status from qarar_topics.topics where id='72000000-0000-0000-0000-000000000012'),'approved','the approved item releases its topic to the next council');
select is((select count(*)::int from qarar_topics.topic_status_history where topic_id in ('72000000-0000-0000-0000-000000000011','72000000-0000-0000-0000-000000000012')),2,'each change is recorded in the topic history');
select is((select changed_by_user_id from qarar_topics.topic_status_history where topic_id='72000000-0000-0000-0000-000000000011'),'72000000-0000-0000-0000-000000000002'::uuid,'the history names who approved the minutes');
select * from finish();
rollback;
