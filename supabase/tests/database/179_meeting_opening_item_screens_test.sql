begin;
create extension if not exists pgtap;
select plan(34);
-- Fixture: one council with a chair, a rapporteur, a member and a system admin; a finished previous meeting with a decision
-- and tasks; and the meeting in progress. Ids use the 79... prefix.
insert into qarar_core.organizations(id,code,name_ar) values('79000000-0000-0000-0000-000000000001','open179','افتتاح');
insert into auth.users(id,email) values
('79000000-0000-0000-0000-000000000002','a179@example.test'),('79000000-0000-0000-0000-000000000005','b179@example.test'),
('79000000-0000-0000-0000-000000000006','c179@example.test'),('79000000-0000-0000-0000-000000000007','d179@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('79000000-0000-0000-0000-000000000002','79000000-0000-0000-0000-000000000001','a179@example.test','مدير',true),
('79000000-0000-0000-0000-000000000005','79000000-0000-0000-0000-000000000001','b179@example.test','الرئيس',false),
('79000000-0000-0000-0000-000000000006','79000000-0000-0000-0000-000000000001','c179@example.test','عضو',false),
('79000000-0000-0000-0000-000000000007','79000000-0000-0000-0000-000000000001','d179@example.test','المقرر',false);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('79000000-0000-0000-0000-000000000003','79000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('79000000-0000-0000-0000-000000000004','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000003','c1','مجلس','active');
delete from qarar_iam.roles where organization_id='79000000-0000-0000-0000-000000000001' and code in ('council_member','council_chair','council_rapporteur');
insert into qarar_iam.roles(id,organization_id,code,name_ar,role_scope) values
('79000000-0000-0000-0000-000000000601','79000000-0000-0000-0000-000000000001','council_member','عضو','governance_unit'),
('79000000-0000-0000-0000-000000000602','79000000-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit'),
('79000000-0000-0000-0000-000000000603','79000000-0000-0000-0000-000000000001','council_rapporteur','مقرر','governance_unit');
insert into qarar_iam.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date) values
('79000000-0000-0000-0000-000000000701','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000005','79000000-0000-0000-0000-000000000004','79000000-0000-0000-0000-000000000602',current_date-90),
('79000000-0000-0000-0000-000000000702','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000006','79000000-0000-0000-0000-000000000004','79000000-0000-0000-0000-000000000601',current_date-90),
('79000000-0000-0000-0000-000000000703','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000007','79000000-0000-0000-0000-000000000004','79000000-0000-0000-0000-000000000603',current_date-90);
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
values('79000000-0000-0000-0000-000000000001','meetings.read','meetings','read','governance_unit','عرض الاجتماعات') on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '79000000-0000-0000-0000-000000000001',r.id,p.id from qarar_iam.roles r, public.permissions p
where r.organization_id='79000000-0000-0000-0000-000000000001' and r.code in ('council_member','council_chair','council_rapporteur')
 and p.organization_id='79000000-0000-0000-0000-000000000001' and p.code='meetings.read';
select qarar_governance.seed_topic_domains_v2('79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000002');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('79000000-0000-0000-0000-000000000010','79000000-0000-0000-0000-000000000001','M-NOW','79000000-0000-0000-0000-000000000004','الاجتماع الحالي',current_date,'79000000-0000-0000-0000-000000000002','scheduled'),
('79000000-0000-0000-0000-000000000011','79000000-0000-0000-0000-000000000001','M-PREV','79000000-0000-0000-0000-000000000004','الاجتماع السابق',current_date-30,'79000000-0000-0000-0000-000000000002','scheduled'),
('79000000-0000-0000-0000-000000000012','79000000-0000-0000-0000-000000000001','M-LATER','79000000-0000-0000-0000-000000000004','اجتماع لم يبدأ',current_date+9,'79000000-0000-0000-0000-000000000002','scheduled');
set local session_replication_role = replica;
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,status,current_unit_id) values
('79000000-0000-0000-0000-000000000031','79000000-0000-0000-0000-000000000001','T-1','موضوع أول','79000000-0000-0000-0000-000000000002','approved','79000000-0000-0000-0000-000000000004'),
('79000000-0000-0000-0000-000000000032','79000000-0000-0000-0000-000000000001','T-2','موضوع ثان','79000000-0000-0000-0000-000000000002','approved','79000000-0000-0000-0000-000000000004');
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('79000000-0000-0000-0000-000000000041','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000010','79000000-0000-0000-0000-000000000031',1),
('79000000-0000-0000-0000-000000000042','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000010','79000000-0000-0000-0000-000000000032',2),
('79000000-0000-0000-0000-000000000043','79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000011','79000000-0000-0000-0000-000000000031',1);
update qarar_meetings.meetings set status='in_progress' where id='79000000-0000-0000-0000-000000000010';
update qarar_meetings.meetings set status='closed' where id='79000000-0000-0000-0000-000000000011';
insert into qarar_decisions.decisions(id,organization_id,decision_no,topic_id,meeting_id,agenda_item_id,governance_unit_id,decision_text,decision_status,issued_by_user_id,issued_at) values
('79000000-0000-0000-0000-000000000051','79000000-0000-0000-0000-000000000001','D-179','79000000-0000-0000-0000-000000000031','79000000-0000-0000-0000-000000000011','79000000-0000-0000-0000-000000000043','79000000-0000-0000-0000-000000000004','اعتماد الخطة','approved','79000000-0000-0000-0000-000000000005',now()-interval '29 days');
insert into qarar_execution.action_items(organization_id,action_no,decision_id,topic_id,title_ar,status,progress_percent,due_date,assigned_user_id) values
('79000000-0000-0000-0000-000000000001','A-179-1','79000000-0000-0000-0000-000000000051','79000000-0000-0000-0000-000000000031','مهمة منجزة','completed',100,current_date-5,'79000000-0000-0000-0000-000000000006'),
('79000000-0000-0000-0000-000000000001','A-179-2','79000000-0000-0000-0000-000000000051','79000000-0000-0000-0000-000000000031','مهمة متأخرة','in_progress',40,current_date-2,'79000000-0000-0000-0000-000000000006'),
('79000000-0000-0000-0000-000000000001','A-179-3','79000000-0000-0000-0000-000000000051','79000000-0000-0000-0000-000000000031','مهمة ملغاة','cancelled',0,current_date,'79000000-0000-0000-0000-000000000006');
insert into qarar_minutes.meeting_minutes(organization_id,meeting_id,content_final,status,created_by_user_id,approved_at) values
('79000000-0000-0000-0000-000000000001','79000000-0000-0000-0000-000000000011','نص المحضر المعتمد للاجتماع السابق','approved','79000000-0000-0000-0000-000000000005',now()-interval '20 days');
set local session_replication_role = origin;

-- Chair: the full cycle of an item.
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.confirm_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval','أقر المجلس جدول الأعمال.')$$,'23514',null,'an item cannot be confirmed before its discussion is opened');
select throws_ok($$select api_v2.complete_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval')$$,'23514',null,'the old direct approval is closed');
select lives_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval')$$,'the chair opens the discussion of an item');
select lives_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval')$$,'opening the same item twice changes nothing');
select throws_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_minutes_approval')$$,'PT409',null,'a second item cannot be open at the same time');
create temporary table agenda_view as select api_v2.get_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval') p;
grant select on agenda_view to authenticated;
select is((select p->'item'->>'status' from agenda_view),'in_discussion','the item reads as in discussion');
select is((select jsonb_array_length(p->'agenda') from agenda_view),2,'the agenda approval shows the whole agenda');
select ok((select length(p->>'default_resolution_text')>10 from agenda_view),'the item carries a default resolution text');
select is((select (p->>'can_run')::boolean from agenda_view),true,'the chair may run the item');
select throws_ok($$select api_v2.confirm_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval','  ')$$,'23514',null,'an empty resolution is refused');
select lives_ok($$select api_v2.confirm_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval',(select p->>'default_resolution_text' from agenda_view))$$,'the chair confirms with the default text');
select lives_ok($$select api_v2.confirm_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval',(select p->>'default_resolution_text' from agenda_view))$$,'confirming twice changes nothing');
reset role;
select is((select status from qarar_meetings.meeting_opening_items where meeting_id='79000000-0000-0000-0000-000000000010' and item_key='agenda_approval'),'done','the item is done');
select is((select resolution_edited from qarar_meetings.meeting_opening_items where meeting_id='79000000-0000-0000-0000-000000000010' and item_key='agenda_approval'),false,'the default text is recorded as unedited');
select is((select count(*)::int from qarar_audit.audit_logs where action='meetings.opening_item.confirm' and entity_id='79000000-0000-0000-0000-000000000010'),1,'the confirmation is audited once');
select is((select count(*)::int from qarar_audit.audit_logs where action='meetings.opening_item.open' and entity_id='79000000-0000-0000-0000-000000000010'),1,'the opening is audited once');

-- Previous minutes: the council's last finished meeting, with its approved minutes.
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000007","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_minutes_approval')$$,'the rapporteur may open an item');
create temporary table minutes_view as select api_v2.get_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_minutes_approval') p;
grant select on minutes_view to authenticated;
select is((select p->'previous_meeting'->>'meeting_no' from minutes_view),'M-PREV','the previous meeting of the same council is found');
select is((select p->'minutes'->>'text' from minutes_view),'نص المحضر المعتمد للاجتماع السابق','its approved minutes are shown');
select throws_ok($$select api_v2.register_previous_minutes_document_v2('79000000-0000-0000-0000-000000000010','m.pdf','previous-minutes/79000000-0000-0000-0000-000000000010/x.pdf','application/pdf',10)$$,'23514',null,'no upload while approved minutes exist in the system');
select lives_ok($$select api_v2.confirm_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_minutes_approval','أقر المجلس محضر الاجتماع السابق مع تصحيح تاريخ الجلسة.')$$,'an edited resolution is confirmed');
reset role;
select is((select resolution_edited from qarar_meetings.meeting_opening_items where meeting_id='79000000-0000-0000-0000-000000000010' and item_key='previous_minutes_approval'),true,'an edited text is recorded as edited');
select is((select previous_meeting_id::text from qarar_meetings.meeting_opening_items where meeting_id='79000000-0000-0000-0000-000000000010' and item_key='previous_minutes_approval'),'79000000-0000-0000-0000-000000000011','the reviewed previous meeting is recorded');

-- Follow-up of the previous decisions: tasks and their level of execution.
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_decisions_follow_up')$$,'the follow-up item opens');
create temporary table follow_view as select api_v2.get_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_decisions_follow_up') p;
grant select on follow_view to authenticated;
select is((select jsonb_array_length(p->'decisions') from follow_view),1,'the decision of the previous meeting is listed');
select is((select jsonb_array_length(p->'decisions'->0->'tasks') from follow_view),2,'its cancelled task is not listed');
select is((select (p->'summary'->>'overdue')::int from follow_view),1,'one task is overdue');
select is((select (p->'summary'->>'completed')::int from follow_view),1,'one task is completed');
select ok((select p->'fallback_minutes' is null or p->'fallback_minutes'='null'::jsonb from follow_view),'minutes replace the tasks only when no decision has tasks');
reset role;
set local session_replication_role = replica;
delete from qarar_execution.action_items where decision_id='79000000-0000-0000-0000-000000000051';
set local session_replication_role = origin;
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select is((select api_v2.get_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_decisions_follow_up')->'fallback_minutes'->>'text'),'نص المحضر المعتمد للاجتماع السابق','with no task on the previous decisions the minutes are shown instead');
reset role;

-- Who may not run it.
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000006","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.confirm_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_decisions_follow_up','تابع المجلس تنفيذ القرارات.')$$,'42501',null,'a plain member cannot confirm an item');
select is((select (api_v2.get_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','previous_decisions_follow_up')->>'can_run')::boolean),false,'a member can read the item but not run it');
reset role;
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000002","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000010','agenda_approval')$$,'42501',null,'a system admin without a council role cannot run the opening');
reset role;

-- Not in progress.
set local "request.jwt.claims"='{"sub":"79000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.open_meeting_opening_item_v2('79000000-0000-0000-0000-000000000012','agenda_approval')$$,'23514',null,'an item opens only while the meeting is in progress');
reset role;
select * from finish();
rollback;
