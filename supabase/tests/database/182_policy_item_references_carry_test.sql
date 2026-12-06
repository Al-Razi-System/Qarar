-- When a regulation version becomes effective, classification references to the items it supersedes move to the
-- new items; approved snapshots keep their text; an item with no successor is left alone.
begin;
create extension if not exists pgtap;
select plan(7);
insert into qarar_core.organizations(id,code,name_ar) values('82000000-0000-0000-0000-000000000001','car182','حمل');
insert into auth.users(id,email) values('82000000-0000-0000-0000-000000000002','car182@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values('82000000-0000-0000-0000-000000000002','82000000-0000-0000-0000-000000000001','car182@example.test','مدير',true);
set local "request.jwt.claims"='{"sub":"82000000-0000-0000-0000-000000000002","role":"authenticated"}';
insert into qarar_governance.policies(id,organization_id,code,name_ar,created_by_user_id,status) values('82000000-0000-0000-0000-000000000010','82000000-0000-0000-0000-000000000001','p182','لائحة','82000000-0000-0000-0000-000000000002','active');
set local session_replication_role=origin;
set local session_replication_role=replica;
insert into qarar_governance.policy_versions(id,organization_id,policy_id,version_no,created_by_user_id,legal_status,effective_from,effective_to,approved_by_user_id) values
('82000000-0000-0000-0000-000000000011','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000010',1,'82000000-0000-0000-0000-000000000002','expired',current_date-20,current_date-11,'82000000-0000-0000-0000-000000000002'),
('82000000-0000-0000-0000-000000000012','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000010',2,'82000000-0000-0000-0000-000000000002','expired',current_date-10,current_date-1,'82000000-0000-0000-0000-000000000002'),
('82000000-0000-0000-0000-000000000013','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000010',3,'82000000-0000-0000-0000-000000000002','effective',current_date,null,'82000000-0000-0000-0000-000000000002');
insert into qarar_governance.policy_items(id,organization_id,policy_version_id,item_code,title_ar,sort_order,body_text,supersedes_item_id) values
('82000000-0000-0000-0000-000000000021','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000011','A1','مادة 1','1','نص قديم للمادة الأولى',null),
('82000000-0000-0000-0000-000000000022','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000012','A1','مادة 1','1','نص قديم للمادة الأولى',null),
('82000000-0000-0000-0000-000000000023','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000013','A1','مادة 1','1','نص جديد للمادة الأولى',null),
('82000000-0000-0000-0000-000000000024','82000000-0000-0000-0000-000000000001','82000000-0000-0000-0000-000000000011','GONE','محذوفة','2','نص',null);
update qarar_governance.policy_items set supersedes_item_id='82000000-0000-0000-0000-000000000021' where id='82000000-0000-0000-0000-000000000022';
update qarar_governance.policy_items set supersedes_item_id='82000000-0000-0000-0000-000000000022' where id='82000000-0000-0000-0000-000000000023';
insert into qarar_governance.legal_authorities_v2(reference_number,id,organization_id,source_document_name,authority_text,authority_kind,source_fingerprint,review_status,activation_allowed,reviewed_by_user_id,reviewed_at,created_by_user_id,source_policy_item_id) values
('AUT-2026-982001','82000000-0000-0000-0000-000000000031','82000000-0000-0000-0000-000000000001','لائحة','نص قديم للمادة الأولى','jurisdiction',repeat('a',64),'approved',true,'82000000-0000-0000-0000-000000000002',now(),'82000000-0000-0000-0000-000000000002','82000000-0000-0000-0000-000000000021'),
('AUT-2026-982002','82000000-0000-0000-0000-000000000032','82000000-0000-0000-0000-000000000001','لائحة','نص المادة المحذوفة','jurisdiction',repeat('b',64),'approved',true,'82000000-0000-0000-0000-000000000002',now(),'82000000-0000-0000-0000-000000000002','82000000-0000-0000-0000-000000000024');
set local session_replication_role=origin;
select is(qarar_governance.carry_policy_item_references_v2('82000000-0000-0000-0000-000000000013'),1,'one reference moved');
select is((select source_policy_item_id from qarar_governance.legal_authorities_v2 where id='82000000-0000-0000-0000-000000000031'),'82000000-0000-0000-0000-000000000023'::uuid,'a reference to a grand-predecessor reaches the current item through the chain');
select is((select authority_text from qarar_governance.legal_authorities_v2 where id='82000000-0000-0000-0000-000000000031'),'نص قديم للمادة الأولى','the approved snapshot text is not rewritten');
select is((select source_policy_item_id from qarar_governance.legal_authorities_v2 where id='82000000-0000-0000-0000-000000000032'),'82000000-0000-0000-0000-000000000024'::uuid,'an item with no successor keeps its reference');
select is(qarar_governance.carry_policy_item_references_v2('82000000-0000-0000-0000-000000000013'),0,'running it again changes nothing');
select is(qarar_governance.policy_item_source_changed_v2('82000000-0000-0000-0000-000000000031'),true,'a changed regulation text is reported against the snapshot');
select ok(exists(select 1 from pg_trigger where tgname='carry_policy_item_references' and tgrelid='qarar_governance.policy_versions'::regclass),'activation of a version triggers the carry');
select * from finish();
rollback;
