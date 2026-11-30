-- A system administrator gives an existing user a temporary password that only opens the replacement path.
-- Impact map: docs/engineering/impact/ADMIN_TEMPORARY_PASSWORD_RESET_AR.md
begin;
create extension if not exists pgtap;
select plan(17);
insert into qarar_core.organizations(id,code,name_ar) values
('67000000-0000-0000-0000-000000000001','tr167','إعادة كلمة مؤقتة'),('67000000-0000-0000-0000-000000000009','tr167b','مؤسسة أخرى');
insert into auth.users(id,email,encrypted_password) values
('67000000-0000-0000-0000-000000000002','admin167@example.test','admin-hash'),
('67000000-0000-0000-0000-000000000003','user167@example.test','old-hash'),
('67000000-0000-0000-0000-000000000004','plain167@example.test','plain-hash'),
('67000000-0000-0000-0000-000000000005','other167@example.test','other-hash'),
('67000000-0000-0000-0000-000000000006','locked167@example.test','locked-hash');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,status,is_system_admin,created_at) values
('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000001','admin167@example.test','مدير النظام','active',true,now()),
('67000000-0000-0000-0000-000000000003','67000000-0000-0000-0000-000000000001','user167@example.test','مستخدم قديم','active',false,now()-interval '60 days'),
('67000000-0000-0000-0000-000000000004','67000000-0000-0000-0000-000000000001','plain167@example.test','مستخدم عادي','active',false,now()),
('67000000-0000-0000-0000-000000000005','67000000-0000-0000-0000-000000000009','other167@example.test','مؤسسة أخرى','active',false,now()),
('67000000-0000-0000-0000-000000000006','67000000-0000-0000-0000-000000000001','locked167@example.test','مقفل','suspended',false,now());
insert into auth.sessions(id,user_id,created_at,updated_at) values('67000000-0000-0000-0000-000000000010','67000000-0000-0000-0000-000000000003',now(),now());

set local request.jwt.claims='{"role":"service_role"}';
set local role service_role;
select throws_ok($$select api_v2.service_begin_temporary_password_reset_v2('67000000-0000-0000-0000-000000000004','67000000-0000-0000-0000-000000000003')$$,'42501',null,'a user who is not a system administrator cannot reset');
select throws_ok($$select api_v2.service_begin_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000002')$$,'22023',null,'an administrator does not reset their own password here');
select throws_ok($$select api_v2.service_begin_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000005')$$,'42501',null,'a user of another organization is out of scope');
select throws_ok($$select api_v2.service_begin_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000006')$$,'55000',null,'a suspended account must be unlocked first');
select throws_ok($$select api_v2.service_confirm_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000003')$$,'55000',null,'confirm before begin is refused');
select lives_ok($$select api_v2.service_begin_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000003')$$,'a system administrator begins the reset');
reset role;
select ok((select must_change_password from qarar_iam.users where id='67000000-0000-0000-0000-000000000003'),'the account is locked into replacement before the password changes');
select ok(not exists(select 1 from auth.sessions where user_id='67000000-0000-0000-0000-000000000003'),'its sessions are revoked');
set local role service_role;
select throws_ok($$select api_v2.service_confirm_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000003')$$,'22023',null,'confirm refuses a password that did not change');
reset role;
update auth.users set encrypted_password='temporary-hash' where id='67000000-0000-0000-0000-000000000003';
set local role service_role;
select is(api_v2.service_confirm_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000003')->>'must_change_password','true','confirm records the temporary password');
select is(api_v1.service_get_temporary_password_state('67000000-0000-0000-0000-000000000003')->>'must_change_password','true','the login sees the replacement requirement');
select lives_ok($$select api_v1.service_claim_temporary_password('67000000-0000-0000-0000-000000000003','67000000-0000-0000-0000-000000000011')$$,'an old account can still replace it: the window runs from issue, not creation');
reset role;
select ok((select temporary_password_issued_at>now()-interval '1 minute' from qarar_iam.users where id='67000000-0000-0000-0000-000000000003'),'the window starts now');
set local request.jwt.claims='{"role":"authenticated","sub":"67000000-0000-0000-0000-000000000003","session_id":"67000000-0000-0000-0000-000000000012"}';
set local role authenticated;
select is(qarar_iam.current_organization_id(),null::uuid,'the temporary password gives no tenant access');
select throws_ok($$select api_v2.service_begin_temporary_password_reset_v2('67000000-0000-0000-0000-000000000002','67000000-0000-0000-0000-000000000004')$$,'42501',null,'signed-in clients cannot call the service step');
reset role;
select ok(exists(select 1 from qarar_audit.audit_logs where actor_user_id='67000000-0000-0000-0000-000000000002' and action='iam.temporary_password.reset' and entity_id='67000000-0000-0000-0000-000000000003'),'the audit names who reset whose password');
select ok(not exists(select 1 from qarar_audit.audit_logs where organization_id='67000000-0000-0000-0000-000000000001' and (coalesce(previous_data,metadata->'old','{}'::jsonb) ? 'temporary_password_hash' or coalesce(new_data,metadata->'new','{}'::jsonb) ? 'temporary_password_hash')),'the password baseline never enters the audit');
select * from finish();
rollback;
