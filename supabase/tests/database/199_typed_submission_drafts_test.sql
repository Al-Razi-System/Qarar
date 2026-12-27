-- A submitter lists and deletes their own topic drafts, and can delete a saved attachment (production, 27 December 2026).
begin;
create extension if not exists pgtap;
select plan(15);
insert into qarar_core.organizations(id,code,name_ar) values
('c1990000-0000-0000-0000-000000000001','drafts-199','منظمة اختبار المسودات');
insert into auth.users(id,email) values
('c1990000-0000-0000-0000-000000000011','owner@d199.test'),('c1990000-0000-0000-0000-000000000012','other@d199.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar) values
('c1990000-0000-0000-0000-000000000011','c1990000-0000-0000-0000-000000000001','owner@d199.test','صاحب المسودة'),
('c1990000-0000-0000-0000-000000000012','c1990000-0000-0000-0000-000000000001','other@d199.test','مستخدم آخر');
update qarar_iam.users set require_live_auth_session=false where organization_id='c1990000-0000-0000-0000-000000000001';
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar) values
('c1990000-0000-0000-0000-000000000021','c1990000-0000-0000-0000-000000000001','council','مجلس');
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('c1990000-0000-0000-0000-000000000022','c1990000-0000-0000-0000-000000000001','c1990000-0000-0000-0000-000000000021','c199','مجلس الاختبار');
insert into qarar_topics.typed_submission_preparations_v2(id,organization_id,actor_user_id,input,result,updated_at)
select v.id::uuid,'c1990000-0000-0000-0000-000000000001',v.actor::uuid,
  jsonb_build_object('title',v.title,'description','تفاصيل المسودة','unitId','c1990000-0000-0000-0000-000000000022','versionId','c1990000-0000-0000-0000-000000000099'),v.result::jsonb,v.at::timestamptz
from (values
 ('c1990000-0000-0000-0000-000000000031','c1990000-0000-0000-0000-000000000011','المسودة القديمة',null,'2026-12-01'),
 ('c1990000-0000-0000-0000-000000000032','c1990000-0000-0000-0000-000000000011','المسودة الحديثة',null,'2026-12-02'),
 ('c1990000-0000-0000-0000-000000000033','c1990000-0000-0000-0000-000000000011','موضوع مقدّم','{"topic_id":"x"}','2026-12-03'),
 ('c1990000-0000-0000-0000-000000000034','c1990000-0000-0000-0000-000000000012','مسودة شخص آخر',null,'2026-12-04')) v(id,actor,title,result,at);
insert into qarar_topics.typed_submission_files_v2(id,organization_id,preparation_id,file_name,storage_path,mime_type,file_size_bytes,file_url)
select ('c1990000-0000-0000-0000-00000000004'||n)::uuid,'c1990000-0000-0000-0000-000000000001','c1990000-0000-0000-0000-000000000032',n||'.pdf','topic-preparations/d199/'||n||'.pdf','application/pdf',10,'https://example.test/'||n
from generate_series(1,2) n;
create function pg_temp.d199_as(p_user text) returns void language sql as
$$ select set_config('request.jwt.claims',json_build_object('sub',p_user,'role','authenticated')::text,true),set_config('request.jwt.claim.sub',p_user,true); select null::void $$;
create function pg_temp.d199_left(p_id uuid) returns bigint language sql security definer as
$$ select (select count(*) from qarar_topics.typed_submission_preparations_v2 where id=p_id)+(select count(*) from qarar_topics.typed_submission_files_v2 where preparation_id=p_id) $$;
create function pg_temp.d199_audits(p_action text) returns bigint language sql security definer as
$$ select count(*) from qarar_audit.audit_logs where action=p_action and organization_id='c1990000-0000-0000-0000-000000000001' $$;

select pg_temp.d199_as('c1990000-0000-0000-0000-000000000011');
set local role authenticated;
select is(jsonb_array_length(api_v2.list_my_typed_submission_drafts_v2()->'data'),2,'only the caller''s own unsubmitted drafts are listed');
select is(api_v2.list_my_typed_submission_drafts_v2()#>>'{data,0,title}','المسودة الحديثة','the latest draft comes first');
select is(api_v2.list_my_typed_submission_drafts_v2()#>>'{data,0,unit_name_ar}','مجلس الاختبار','the draft names its council');
select is(api_v2.list_my_typed_submission_drafts_v2()#>>'{data,0,file_count}','2','the draft counts its saved files');
select is(api_v2.delete_my_typed_submission_file_v2('c1990000-0000-0000-0000-000000000032','c1990000-0000-0000-0000-000000000041')->>'ok','true','a saved attachment can be deleted from a draft');
select is(api_v2.list_my_typed_submission_drafts_v2()#>>'{data,0,file_count}','1','the deleted attachment is gone');
select is(api_v2.delete_my_typed_submission_draft_v2('c1990000-0000-0000-0000-000000000034')->>'ok','false','another user''s draft cannot be deleted');
select is(api_v2.delete_my_typed_submission_draft_v2('c1990000-0000-0000-0000-000000000033')->>'ok','false','a submitted topic cannot be deleted as a draft');
select is(api_v2.delete_my_typed_submission_draft_v2('c1990000-0000-0000-0000-000000000032')#>>'{data,paths,0}','topic-preparations/d199/2.pdf','deleting a draft returns its stored files for cleanup');
select is(pg_temp.d199_left('c1990000-0000-0000-0000-000000000032'),0::bigint,'the draft and its files are gone');
select is(pg_temp.d199_left('c1990000-0000-0000-0000-000000000034')+pg_temp.d199_left('c1990000-0000-0000-0000-000000000033'),2::bigint,'the refused records are untouched');
select is(pg_temp.d199_audits('topics.draft.deleted'),1::bigint,'deleting a draft is audited');
select is(api_v2.delete_my_typed_submission_draft_v2('c1990000-0000-0000-0000-000000000032')->>'ok','false','deleting it again reports that it is gone');
reset role;
select ok(not has_function_privilege('anon','api_v2.list_my_typed_submission_drafts_v2()','EXECUTE') and not has_function_privilege('anon','api_v2.delete_my_typed_submission_draft_v2(uuid)','EXECUTE'),'anonymous callers have no access');
select ok(not has_function_privilege('authenticated','qarar_topics.delete_my_typed_submission_draft_v2(uuid)','EXECUTE'),'the implementation is reachable only through its contract');
select * from finish();
rollback;
