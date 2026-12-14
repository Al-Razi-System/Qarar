begin;
create extension if not exists pgtap;
select plan(19);
-- Fixture: one council with a chair, a rapporteur, a member and a system admin; a finished previous meeting with a decision
-- and tasks; and the meeting in progress. Ids use the 79... prefix.
insert into qarar_core.organizations(id,code,name_ar) values('86000000-0000-0000-0000-000000000001','title186','افتتاح');
insert into auth.users(id,email) values
('86000000-0000-0000-0000-000000000002','a186@example.test'),('86000000-0000-0000-0000-000000000005','b186@example.test'),
('86000000-0000-0000-0000-000000000006','c186@example.test'),('86000000-0000-0000-0000-000000000007','d186@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('86000000-0000-0000-0000-000000000002','86000000-0000-0000-0000-000000000001','a186@example.test','مدير',true),
('86000000-0000-0000-0000-000000000005','86000000-0000-0000-0000-000000000001','b186@example.test','الرئيس',false),
('86000000-0000-0000-0000-000000000006','86000000-0000-0000-0000-000000000001','c186@example.test','عضو',false),
('86000000-0000-0000-0000-000000000007','86000000-0000-0000-0000-000000000001','d186@example.test','المقرر',false);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('86000000-0000-0000-0000-000000000003','86000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('86000000-0000-0000-0000-000000000004','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000003','c1','مجلس','active');
delete from qarar_iam.roles where organization_id='86000000-0000-0000-0000-000000000001' and code in ('council_member','council_chair','council_rapporteur');
insert into qarar_iam.roles(id,organization_id,code,name_ar,role_scope) values
('86000000-0000-0000-0000-000000000601','86000000-0000-0000-0000-000000000001','council_member','عضو','governance_unit'),
('86000000-0000-0000-0000-000000000602','86000000-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit'),
('86000000-0000-0000-0000-000000000603','86000000-0000-0000-0000-000000000001','council_rapporteur','مقرر','governance_unit');
insert into qarar_iam.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date) values
('86000000-0000-0000-0000-000000000701','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000005','86000000-0000-0000-0000-000000000004','86000000-0000-0000-0000-000000000602',current_date-90),
('86000000-0000-0000-0000-000000000702','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000006','86000000-0000-0000-0000-000000000004','86000000-0000-0000-0000-000000000601',current_date-90),
('86000000-0000-0000-0000-000000000703','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000007','86000000-0000-0000-0000-000000000004','86000000-0000-0000-0000-000000000603',current_date-90);
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
values('86000000-0000-0000-0000-000000000001','meetings.read','meetings','read','governance_unit','عرض الاجتماعات') on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '86000000-0000-0000-0000-000000000001',r.id,p.id from qarar_iam.roles r, public.permissions p
where r.organization_id='86000000-0000-0000-0000-000000000001' and r.code in ('council_member','council_chair','council_rapporteur')
 and p.organization_id='86000000-0000-0000-0000-000000000001' and p.code='meetings.read';
select qarar_governance.seed_topic_domains_v2('86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000002');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('86000000-0000-0000-0000-000000000010','86000000-0000-0000-0000-000000000001','M-NOW','86000000-0000-0000-0000-000000000004','الاجتماع الحالي',current_date,'86000000-0000-0000-0000-000000000002','scheduled'),
('86000000-0000-0000-0000-000000000011','86000000-0000-0000-0000-000000000001','M-PREV','86000000-0000-0000-0000-000000000004','الاجتماع السابق',current_date-30,'86000000-0000-0000-0000-000000000002','scheduled'),
('86000000-0000-0000-0000-000000000012','86000000-0000-0000-0000-000000000001','M-LATER','86000000-0000-0000-0000-000000000004','اجتماع لم يبدأ',current_date+9,'86000000-0000-0000-0000-000000000002','scheduled');
set local session_replication_role = replica;
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,status,current_unit_id) values
('86000000-0000-0000-0000-000000000031','86000000-0000-0000-0000-000000000001','T-1','موضوع أول','86000000-0000-0000-0000-000000000002','approved','86000000-0000-0000-0000-000000000004'),
('86000000-0000-0000-0000-000000000032','86000000-0000-0000-0000-000000000001','T-2','موضوع ثان','86000000-0000-0000-0000-000000000002','approved','86000000-0000-0000-0000-000000000004');
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('86000000-0000-0000-0000-000000000041','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000010','86000000-0000-0000-0000-000000000031',1),
('86000000-0000-0000-0000-000000000042','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000010','86000000-0000-0000-0000-000000000032',2),
('86000000-0000-0000-0000-000000000043','86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000011','86000000-0000-0000-0000-000000000031',1);
update qarar_meetings.meetings set status='in_progress' where id='86000000-0000-0000-0000-000000000010';
update qarar_meetings.meetings set status='closed' where id='86000000-0000-0000-0000-000000000011';
-- Academic titles and the order of attendees in the minutes.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
set local "request.jwt.claims"='{"sub":"86000000-0000-0000-0000-000000000006","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.save_academic_title_v2(null,'لقب جديد',9,true)$$,'42501',null,'a plain member cannot manage titles');
select throws_ok($$select api_v2.set_member_display_order_v2('86000000-0000-0000-0000-000000000004',array['86000000-0000-0000-0000-000000000006']::uuid[])$$,'42501',null,'a plain member cannot order the council');
set local "request.jwt.claims"='{"sub":"86000000-0000-0000-0000-000000000002","role":"authenticated"}';
create temp table t1 as select api_v2.save_academic_title_v2(null,'أ.د.',1,true) p;
select throws_ok($$select api_v2.save_academic_title_v2(null,'أ.د.',1,true)$$,'23505',null,'a title text is unique');
create temp table t2 as select api_v2.save_academic_title_v2(null,'لقب تجريبي',9,true) p;
grant select on t2 to authenticated;
select lives_ok($$select api_v2.set_user_academic_title_v2('86000000-0000-0000-0000-000000000005',(select (p->>'id')::uuid from t2))$$,'the administrator gives the chair a title');
reset role;
select is(qarar_minutes.display_name('86000000-0000-0000-0000-000000000005'),'لقب تجريبي الرئيس','the minutes print title then name');
select is(qarar_minutes.display_name('86000000-0000-0000-0000-000000000006'),'عضو','a person without a title keeps the plain name');
set local "request.jwt.claims"='{"sub":"86000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.set_member_display_order_v2('86000000-0000-0000-0000-000000000004',array['86000000-0000-0000-0000-000000000006','86000000-0000-0000-0000-000000000006']::uuid[])$$,'22023',null,'a duplicate in the order is refused');
select throws_ok($$select api_v2.set_member_display_order_v2('86000000-0000-0000-0000-000000000004',array['86000000-0000-0000-0000-000000000002']::uuid[])$$,'22023',null,'a person outside the council cannot be ordered');
select lives_ok($$select api_v2.set_member_display_order_v2('86000000-0000-0000-0000-000000000004',array['86000000-0000-0000-0000-000000000006']::uuid[])$$,'the chair orders the council');
select is((select jsonb_array_length(api_v2.get_member_display_order_v2('86000000-0000-0000-0000-000000000004'))),3,'the council order lists every active member');
select is((api_v2.get_member_display_order_v2('86000000-0000-0000-0000-000000000004')->0->>'user_id'),'86000000-0000-0000-0000-000000000005','the chair leads the list');
reset role;
select is(qarar_minutes.attendee_sort_key('86000000-0000-0000-0000-000000000005','86000000-0000-0000-0000-000000000010'),1,'the chair is always first');
select ok(qarar_minutes.attendee_sort_key('86000000-0000-0000-0000-000000000007','86000000-0000-0000-0000-000000000010')>qarar_minutes.attendee_sort_key('86000000-0000-0000-0000-000000000006','86000000-0000-0000-0000-000000000010'),'the rapporteur is ordered like a member, not fixed: unordered, it follows the ordered member');
select is(qarar_minutes.attendee_sort_key('86000000-0000-0000-0000-000000000006','86000000-0000-0000-0000-000000000010'),1001,'a member follows the council order');
set local "request.jwt.claims"='{"sub":"86000000-0000-0000-0000-000000000007","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select api_v2.set_meeting_attendee_order_v2('86000000-0000-0000-0000-000000000010',array['86000000-0000-0000-0000-000000000007','86000000-0000-0000-0000-000000000006']::uuid[])$$,'the rapporteur sets this meeting''s own order');
reset role;
select is(qarar_minutes.attendee_sort_key('86000000-0000-0000-0000-000000000006','86000000-0000-0000-0000-000000000010'),1002,'the meeting order wins over the council order');
select is(qarar_minutes.attendee_sort_key('86000000-0000-0000-0000-000000000007','86000000-0000-0000-0000-000000000010'),1001,'the meeting order can put the rapporteur first among the members');
set local "request.jwt.claims"='{"sub":"86000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select api_v2.set_meeting_attendee_order_v2('86000000-0000-0000-0000-000000000010',array[]::uuid[])$$,'an empty list returns to the council order');
reset role;
set local session_replication_role = replica;
insert into qarar_minutes.meeting_minutes(organization_id,meeting_id,content_final,status,created_by_user_id,approved_at) values
('86000000-0000-0000-0000-000000000001','86000000-0000-0000-0000-000000000010','محضر معتمد','approved','86000000-0000-0000-0000-000000000005',now());
set local session_replication_role = origin;
set local "request.jwt.claims"='{"sub":"86000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.set_meeting_attendee_order_v2('86000000-0000-0000-0000-000000000010',array['86000000-0000-0000-0000-000000000006']::uuid[])$$,'23514',null,'after approval the minutes order is closed');
select * from finish();
rollback;
