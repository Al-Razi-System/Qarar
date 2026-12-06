-- A stored regulation-item selection follows the item into the regulation's currently effective version.
begin;
create extension if not exists pgtap;
select plan(4);
insert into qarar_core.organizations(id,code,name_ar) values('81000000-0000-0000-0000-000000000001','src181','مصدر');
insert into auth.users(id,email) values('81000000-0000-0000-0000-000000000002','src181@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values('81000000-0000-0000-0000-000000000002','81000000-0000-0000-0000-000000000001','src181@example.test','مدير',true);
insert into qarar_governance.policies(id,organization_id,code,name_ar,created_by_user_id,status) values('81000000-0000-0000-0000-000000000010','81000000-0000-0000-0000-000000000001','p181','لائحة','81000000-0000-0000-0000-000000000002','active');
insert into qarar_governance.policy_versions(id,organization_id,policy_id,version_no,created_by_user_id,legal_status,effective_from,effective_to,approved_by_user_id) values
('81000000-0000-0000-0000-000000000011','81000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000010',1,'81000000-0000-0000-0000-000000000002','expired',current_date-10,current_date-1,'81000000-0000-0000-0000-000000000002'),
('81000000-0000-0000-0000-000000000012','81000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000010',2,'81000000-0000-0000-0000-000000000002','effective',current_date,null,'81000000-0000-0000-0000-000000000002');
set local session_replication_role=replica;
insert into qarar_governance.policy_items(id,organization_id,policy_version_id,item_code,title_ar,sort_order,body_text) values
('81000000-0000-0000-0000-000000000021','81000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000011','A1','مادة 1','1','نص'),
('81000000-0000-0000-0000-000000000022','81000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000012','A1','مادة 1','1','نص'),
('81000000-0000-0000-0000-000000000023','81000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000011','GONE','مادة محذوفة','2','نص');
set local session_replication_role=origin;
select is(qarar_governance.current_policy_item_v2('81000000-0000-0000-0000-000000000021','81000000-0000-0000-0000-000000000001'),'81000000-0000-0000-0000-000000000022'::uuid,'an item of an older version resolves to the same item in the effective version');
select is(qarar_governance.current_policy_item_v2('81000000-0000-0000-0000-000000000022','81000000-0000-0000-0000-000000000001'),'81000000-0000-0000-0000-000000000022'::uuid,'a current item resolves to itself');
select is(qarar_governance.current_policy_item_v2('81000000-0000-0000-0000-000000000023','81000000-0000-0000-0000-000000000001'),'81000000-0000-0000-0000-000000000023'::uuid,'an item with no counterpart stays itself so the refusal still names it');
select is(api_v2.governance_error_envelope('22023','اختر بندًا نشطًا من نص لائحة نافذ',gen_random_uuid())->>'error_code','MODEL_SOURCE_ITEM_NOT_EFFECTIVE','a stale source item is named in the error envelope');
select * from finish();
rollback;
