begin;
create extension if not exists pgtap;
select plan(17);
insert into qarar_core.organizations(id,code,name_ar) values('78000000-0000-0000-0000-000000000001','open178','افتتاح');
insert into auth.users(id,email) values('78000000-0000-0000-0000-000000000002','open178a@example.test'),('78000000-0000-0000-0000-000000000005','open178b@example.test'),('78000000-0000-0000-0000-000000000006','open178c@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('78000000-0000-0000-0000-000000000002','78000000-0000-0000-0000-000000000001','open178a@example.test','مدير',true),
('78000000-0000-0000-0000-000000000005','78000000-0000-0000-0000-000000000001','open178b@example.test','رئيس',false),
('78000000-0000-0000-0000-000000000006','78000000-0000-0000-0000-000000000001','open178c@example.test','عضو',false);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('78000000-0000-0000-0000-000000000003','78000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000003','c1','مجلس','active');
delete from qarar_iam.roles where organization_id='78000000-0000-0000-0000-000000000001' and code in ('council_member','council_chair');
insert into qarar_iam.roles(id,organization_id,code,name_ar,role_scope) values
('78000000-0000-0000-0000-000000000601','78000000-0000-0000-0000-000000000001','council_member','عضو','governance_unit'),
('78000000-0000-0000-0000-000000000602','78000000-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit');
insert into qarar_iam.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date) values
('78000000-0000-0000-0000-000000000701','78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000005','78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000602',current_date-90),
('78000000-0000-0000-0000-000000000702','78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000006','78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000601',current_date-90);
select qarar_governance.seed_topic_domains_v2('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000002');
insert into qarar_governance.topic_types_v2(id,organization_id,reference_number,code,name_ar,created_by_user_id) values
('78000000-0000-0000-0000-000000000020','78000000-0000-0000-0000-000000000001','TYP-2026-900178','typ_a','أكاديمي','78000000-0000-0000-0000-000000000002'),
('78000000-0000-0000-0000-000000000021','78000000-0000-0000-0000-000000000001','TYP-2026-900179','typ_b','إداري','78000000-0000-0000-0000-000000000002');
insert into qarar_governance.topic_type_versions_v2(id,organization_id,reference_number,topic_type_id,classification_id,version_no,acceptance_finality,rejection_finality,created_by_user_id)
select ('78000000-0000-0000-0000-0000000000'||t.n)::uuid,'78000000-0000-0000-0000-000000000001','TVR-2026-9001'||t.n,('78000000-0000-0000-0000-0000000000'||t.n)::uuid,c.id,1,'advance','complete','78000000-0000-0000-0000-000000000002'
from (values ('20','academic'),('21','administrative_financial')) t(n,k)
join qarar_governance.topic_classifications_v2 c on c.organization_id='78000000-0000-0000-0000-000000000001' and c.system_key=t.k;
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('78000000-0000-0000-0000-000000000010','78000000-0000-0000-0000-000000000001','M-OPEN','78000000-0000-0000-0000-000000000004','اجتماع',current_date+3,'78000000-0000-0000-0000-000000000002','scheduled');
set local session_replication_role = replica;
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,status,current_unit_id,topic_type_version_id,typed_creation_request) values
('78000000-0000-0000-0000-000000000031','78000000-0000-0000-0000-000000000001','T-1','بلا نوع','78000000-0000-0000-0000-000000000002','approved','78000000-0000-0000-0000-000000000004',null,null),
('78000000-0000-0000-0000-000000000032','78000000-0000-0000-0000-000000000001','T-2','أكاديمي','78000000-0000-0000-0000-000000000002','approved','78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000020','{}'),
('78000000-0000-0000-0000-000000000033','78000000-0000-0000-0000-000000000001','T-3','إداري','78000000-0000-0000-0000-000000000002','approved','78000000-0000-0000-0000-000000000004','78000000-0000-0000-0000-000000000021','{}');
set local session_replication_role = origin;
set local "request.jwt.claims"='{"sub":"78000000-0000-0000-0000-000000000002","role":"authenticated"}';
insert into qarar_meetings.agenda_items(organization_id,meeting_id,topic_id,agenda_order) values('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000010','78000000-0000-0000-0000-000000000031',1);
insert into qarar_meetings.agenda_items(organization_id,meeting_id,topic_id,agenda_order) values('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000010','78000000-0000-0000-0000-000000000032',2);
insert into qarar_meetings.agenda_items(organization_id,meeting_id,topic_id,agenda_order) values('78000000-0000-0000-0000-000000000001','78000000-0000-0000-0000-000000000010','78000000-0000-0000-0000-000000000033',3);

select is((select array_agg(item_key order by item_order) from qarar_meetings.meeting_opening_items where meeting_id='78000000-0000-0000-0000-000000000010'),
  array['agenda_approval','previous_minutes_approval','previous_decisions_follow_up'],'a new meeting gets the three opening items');
select is((select count(*)::int from qarar_meetings.meeting_opening_items where meeting_id='78000000-0000-0000-0000-000000000010' and status='pending'),3,'all three start pending');
select is((select array_agg(topic_id::text order by agenda_order) from qarar_meetings.agenda_items where meeting_id='78000000-0000-0000-0000-000000000010'),
  array['78000000-0000-0000-0000-000000000033','78000000-0000-0000-0000-000000000032','78000000-0000-0000-0000-000000000031'],'the agenda follows the domain order, with an untyped topic last');
select is((select array_agg(agenda_order order by agenda_order) from qarar_meetings.agenda_items where meeting_id='78000000-0000-0000-0000-000000000010'),array[1,2,3],'the numbers stay contiguous');

set local "request.jwt.claims"='{"sub":"78000000-0000-0000-0000-000000000002","role":"authenticated"}';
set local role authenticated;
create temporary table st as select api_v2.get_meeting_agenda_structure_v2('78000000-0000-0000-0000-000000000010') p;
grant select on st to authenticated;
select is((select jsonb_array_length(p->'opening_items') from st),3,'the structure lists the opening items');
select is((select array_agg(d->>'name_ar' order by (d->>'sort_order')::int) from st, jsonb_array_elements(p->'domains') d where d->>'system_key' in ('opening','emerging')),array['الافتتاح','ما يستجد من أعمال'],'the structure lists the domains in order');
select is((select count(distinct i->>'domain_sort')::int from st, jsonb_array_elements(p->'items') i),3,'each item reports the sort position of its own domain');
select ok((select array_agg((i->>'domain_sort')::int)=array_agg((i->>'domain_sort')::int order by (i->>'domain_sort')::int) from st, jsonb_array_elements(p->'items') i),'the items arrive in domain order');
reset role;
set local "request.jwt.claims"='{"sub":"78000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.complete_meeting_opening_item_v2('78000000-0000-0000-0000-000000000010','agenda_approval')$$,'23514',null,'an item cannot be approved before the meeting is open');
reset role;
set local session_replication_role = replica;
update qarar_meetings.meetings set status='in_progress' where id='78000000-0000-0000-0000-000000000010';
set local session_replication_role = origin;
set local "request.jwt.claims"='{"sub":"78000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select api_v2.open_meeting_opening_item_v2('78000000-0000-0000-0000-000000000010','agenda_approval')$$,'the chair opens an opening item');
select lives_ok($$select api_v2.confirm_meeting_opening_item_v2('78000000-0000-0000-0000-000000000010','agenda_approval','أقر المجلس جدول الأعمال.')$$,'the chair confirms an opening item');
select throws_ok($$select api_v2.open_meeting_opening_item_v2('78000000-0000-0000-0000-000000000010','nope')$$,'P0002',null,'an unknown item is refused');
reset role;
set local "request.jwt.claims"='{"sub":"78000000-0000-0000-0000-000000000006","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.open_meeting_opening_item_v2('78000000-0000-0000-0000-000000000010','previous_minutes_approval')$$,'42501',null,'a plain member cannot approve an opening item');
reset role;
select is((select status from qarar_meetings.meeting_opening_items where meeting_id='78000000-0000-0000-0000-000000000010' and item_key='agenda_approval'),'done','the item is done');
select is((select completed_by_user_id::text from qarar_meetings.meeting_opening_items where meeting_id='78000000-0000-0000-0000-000000000010' and item_key='agenda_approval'),'78000000-0000-0000-0000-000000000005','the chair is recorded');
select is((select count(*)::int from qarar_audit.audit_logs where action='meetings.opening_item.confirm' and entity_id='78000000-0000-0000-0000-000000000010'),1,'the confirmation is audited once');
select is(qarar_minutes.plain_minutes_text(E'**قرار** \\* بـ  نص\n  آخر'),'قرار * بـ نص آخر','the plain text of the minutes drops markdown marks and collapses spaces');
select * from finish();
rollback;
