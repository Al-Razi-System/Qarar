begin;
create extension if not exists pgtap;
select plan(18);

insert into qarar_core.organizations(id,code,name_ar) values
('76000000-0000-0000-0000-000000000001','admin-avatar','إدارة الصور'),
('76000000-0000-0000-0000-000000000002','admin-avatar-other','مؤسسة صور أخرى');
insert into auth.users(id,email) values
('76000000-0000-0000-0000-000000000011','admin@avatar.test'),
('76000000-0000-0000-0000-000000000012','target@avatar.test'),
('76000000-0000-0000-0000-000000000013','ordinary@avatar.test'),
('76000000-0000-0000-0000-000000000014','other@avatar.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,status,is_system_admin) values
('76000000-0000-0000-0000-000000000011','76000000-0000-0000-0000-000000000001','admin@avatar.test','مدير الصور','active',true),
('76000000-0000-0000-0000-000000000012','76000000-0000-0000-0000-000000000001','target@avatar.test','المستخدم المستهدف','active',false),
('76000000-0000-0000-0000-000000000013','76000000-0000-0000-0000-000000000001','ordinary@avatar.test','مستخدم عادي','active',false),
('76000000-0000-0000-0000-000000000014','76000000-0000-0000-0000-000000000002','other@avatar.test','مستخدم مؤسسة أخرى','active',false);

set local role qarar_iam_executor;
select ok(exists(select 1 from qarar_iam.system_permission_catalog() where code='iam.users.avatar.manage' and context_scope='organization'),'avatar permission is registered');
reset role;
select ok(exists(select 1 from qarar_iam.permissions where organization_id='76000000-0000-0000-0000-000000000001' and code='iam.users.avatar.manage'),'new tenant receives avatar permission');
select ok(not has_table_privilege('authenticated','qarar_iam.user_avatars_v2','SELECT'),'avatar table remains private');
select ok(not has_function_privilege('anon','api_v2.get_managed_user_avatar_v2(uuid,boolean)','EXECUTE'),'anonymous viewer is denied');

set local role authenticated;
set local "request.jwt.claims"='{"sub":"76000000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v2.get_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012',false)$$,'42501',null,'ordinary user cannot inspect another avatar');
select throws_ok($$select api_v2.set_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012','/9j/AA==',0,'76000000-0000-0000-0000-000000000021')$$,'42501',null,'ordinary user cannot replace another avatar');

set local "request.jwt.claims"='{"sub":"76000000-0000-0000-0000-000000000011","role":"authenticated"}';
select is(api_v2.get_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012',false),jsonb_build_object('user_id','76000000-0000-0000-0000-000000000012','revision',0,'has_image',false,'content_base64',null),'admin reads metadata without bytes');
select lives_ok($$select api_v2.set_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012','/9j/AA==',0,'76000000-0000-0000-0000-000000000021')$$,'admin replaces target avatar');
select is((api_v2.get_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012',true)->>'revision')::integer,1,'managed avatar revision increments');
select is(api_v2.get_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012',true)->>'content_base64','/9j/AA==','authorized content read returns jpeg bytes');
select lives_ok($$select api_v2.set_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012','/9j/AA==',0,'76000000-0000-0000-0000-000000000021')$$,'identical admin retry is idempotent');
select is((select count(*) from qarar_audit.audit_logs where actor_user_id='76000000-0000-0000-0000-000000000011' and entity_id='76000000-0000-0000-0000-000000000012' and action='iam.admin.avatar_update'),1::bigint,'replacement is audited once with actor and target');
select throws_ok($$select api_v2.set_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012','/9j/AA==',0,'76000000-0000-0000-0000-000000000022')$$,'PT409',null,'stale managed update is rejected');
select throws_ok($$select api_v2.set_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012','PHN2Zy8+',1,'76000000-0000-0000-0000-000000000023')$$,'22023',null,'non-jpeg managed content is rejected');
select throws_ok($$select api_v2.get_managed_user_avatar_v2('76000000-0000-0000-0000-000000000014',false)$$,'P0002',null,'other tenant target is not disclosed');
select lives_ok($$select api_v2.set_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012',null,1,'76000000-0000-0000-0000-000000000024')$$,'admin removes target avatar');
select ok(not (api_v2.get_managed_user_avatar_v2('76000000-0000-0000-0000-000000000012',false)->>'has_image')::boolean,'managed removal clears image');
select is((select count(*) from qarar_audit.audit_logs where actor_user_id='76000000-0000-0000-0000-000000000011' and entity_id='76000000-0000-0000-0000-000000000012' and action='iam.admin.avatar_remove'),1::bigint,'removal is audited');

select * from finish();
rollback;
