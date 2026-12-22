begin;
create extension if not exists pgtap;
select plan(5);

-- An organisation whose decisions of this year start at 3 (1 and 2 were removed) and end at 15: two decisions, so
-- (count + 1) = 3 would repeat an existing number; the highest + 1 = 16 never does.
insert into qarar_core.organizations(id,code,name_ar) values('97000000-0000-0000-0000-000000000001','decision-no-ci','منظمة اختبار ترقيم القرارات');
insert into auth.users(id,email) values('97000000-0000-0000-0000-000000000002','decision-no-197@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar) values('97000000-0000-0000-0000-000000000002','97000000-0000-0000-0000-000000000001','decision-no-197@example.test','مقرر اختبار الترقيم');
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('97000000-0000-0000-0000-000000000003','97000000-0000-0000-0000-000000000001','council','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('97000000-0000-0000-0000-000000000004','97000000-0000-0000-0000-000000000001','97000000-0000-0000-0000-000000000003','c197','مجلس اختبار الترقيم','active');
insert into qarar_topics.topic_categories(id,organization_id,code,name_ar) values('97000000-0000-0000-0000-000000000005','97000000-0000-0000-0000-000000000001','c197','تصنيف الاختبار');
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,category_id,current_unit_id) values('97000000-0000-0000-0000-000000000006','97000000-0000-0000-0000-000000000001','TOP-197','موضوع اختبار الترقيم','97000000-0000-0000-0000-000000000002','97000000-0000-0000-0000-000000000005','97000000-0000-0000-0000-000000000004');
insert into qarar_decisions.decisions(organization_id,decision_no,topic_id,governance_unit_id,decision_text,issued_by_user_id)
select '97000000-0000-0000-0000-000000000001','DEC-'||to_char(current_date,'YYYY')||'-'||n,'97000000-0000-0000-0000-000000000006','97000000-0000-0000-0000-000000000004','قرار سابق للاختبار','97000000-0000-0000-0000-000000000002'
from unnest(array['000003','000015']) n;

select is(qarar_decisions.next_decision_no('97000000-0000-0000-0000-000000000001'),'DEC-'||to_char(current_date,'YYYY')||'-000016','the next number follows the highest, not the count');
select is(qarar_decisions.next_decision_no('00000000-0000-0000-0000-0000000000ff'),'DEC-'||to_char(current_date,'YYYY')||'-000001','an organisation with no decision this year starts at 1');
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='qarar_decisions' and p.prosrc like '%''DEC-''%' and p.prosrc ~ 'count\(\*\)\s*\+\s*1'),0,'no decision function numbers by count + 1 any more');
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='qarar_decisions' and p.proname in ('create_decision_from_voting_round','record_rejected_vote_resolution_decision','record_agenda_item_decision','record_meeting_outcome_decisions') and p.prosrc like '%next_decision_no%'),4,'the four functions that create decisions take the number from next_decision_no');
select ok(not has_function_privilege('authenticated','qarar_decisions.next_decision_no(uuid)','execute'),'members cannot call the numbering function directly');
select * from finish();
rollback;
