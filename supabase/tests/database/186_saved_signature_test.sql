-- A user saves their own drawn signature once and reuses it; nobody else can read or change it, and no
-- signed document references it. Owner decision: 9 December 2026.
-- Impact map: docs/engineering/impact/SAVED_SIGNATURE_20261209_AR.md
begin;
create extension if not exists pgtap;
select plan(24);
insert into qarar_core.organizations(id,code,name_ar) values('86100000-0000-0000-0000-000000000001','s186','التوقيع المحفوظ'),('86100000-0000-0000-0000-000000000002','s186-other','مؤسسة أخرى');
insert into auth.users(id,email) values('86100000-0000-0000-0000-000000000003','signer@s186.test'),('86100000-0000-0000-0000-000000000004','other@s186.test'),('86100000-0000-0000-0000-000000000005','colleague@s186.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,status) values
('86100000-0000-0000-0000-000000000003','86100000-0000-0000-0000-000000000001','signer@s186.test','الموقّع','active'),
('86100000-0000-0000-0000-000000000004','86100000-0000-0000-0000-000000000002','other@s186.test','مستخدم مؤسسة أخرى','active'),
('86100000-0000-0000-0000-000000000005','86100000-0000-0000-0000-000000000001','colleague@s186.test','زميل في المؤسسة نفسها','active');

set local "request.jwt.claims"='{"sub":"86100000-0000-0000-0000-000000000003","role":"authenticated"}';
select is((api_v2.get_my_signature_v2()->>'revision')::integer,0,'an account without a saved signature reads revision zero');
select ok(not (api_v2.get_my_signature_v2()->>'has_signature')::boolean,'and has no signature');
select lives_ok($$select api_v2.set_my_signature_v2('[[[0.1,0.2],[0.5,0.6]]]'::jsonb,0,'86100000-0000-0000-0000-000000000010')$$,'a user saves their own signature');
select is((api_v2.get_my_signature_v2()->>'revision')::integer,1,'the revision increments');
select is(api_v2.get_my_signature_v2()->'strokes','[[[0.1,0.2],[0.5,0.6]]]'::jsonb,'the owner reads back the same drawing');
select lives_ok($$select api_v2.set_my_signature_v2('[[[0.1,0.2],[0.5,0.6]]]'::jsonb,0,'86100000-0000-0000-0000-000000000010')$$,'repeating the same request is safe');
select is((api_v2.get_my_signature_v2()->>'revision')::integer,1,'the replay does not write again');
select throws_ok($$select api_v2.set_my_signature_v2('[[[0.987654,0.9],[0.1,0.1]]]'::jsonb,0,'86100000-0000-0000-0000-000000000010')$$,'PT409',null,'the same request id with another drawing is a conflict');
select throws_ok($$select api_v2.set_my_signature_v2('[[[0.987654,0.9],[0.1,0.1]]]'::jsonb,0,'86100000-0000-0000-0000-000000000011')$$,'PT409',null,'a stale revision is a conflict');
select throws_ok($$select api_v2.set_my_signature_v2('[]'::jsonb,1,'86100000-0000-0000-0000-000000000012')$$,'22023',null,'an empty drawing is rejected');
select throws_ok($$select api_v2.set_my_signature_v2('{"a":1}'::jsonb,1,'86100000-0000-0000-0000-000000000012')$$,'22023',null,'a non-array is rejected');
select throws_ok($$select api_v2.set_my_signature_v2('[[[0.1,0.2]]]'::jsonb,1,'86100000-0000-0000-0000-000000000012')$$,'22023',null,'a stroke of a single point is rejected');
select throws_ok($$select api_v2.set_my_signature_v2('["x"]'::jsonb,1,'86100000-0000-0000-0000-000000000012')$$,'22023',null,'a stroke that is not a list of points is rejected');
select throws_ok($$select api_v2.set_my_signature_v2((select jsonb_agg(jsonb_build_array(jsonb_build_array(0.123456,0.123456),jsonb_build_array(0.654321,0.654321))) from generate_series(1,6000)),1,'86100000-0000-0000-0000-000000000012')$$,'22023',null,'a drawing above the signing size limit is rejected');
select throws_ok($$select api_v2.set_my_signature_v2('[[[0.1,0.2],[0.5,0.6]]]'::jsonb,1,null)$$,'22023',null,'a request without an id is rejected');
select lives_ok($$select api_v2.set_my_signature_v2('[[[0.987654,0.9],[0.1,0.1]]]'::jsonb,1,'86100000-0000-0000-0000-000000000013')$$,'the owner replaces the saved signature');

set local "request.jwt.claims"='{"sub":"86100000-0000-0000-0000-000000000005","role":"authenticated"}';
select ok(not (api_v2.get_my_signature_v2()->>'has_signature')::boolean,'a colleague in the same organization does not read it');
set local "request.jwt.claims"='{"sub":"86100000-0000-0000-0000-000000000004","role":"authenticated"}';
select is((api_v2.get_my_signature_v2()->>'revision')::integer,0,'a user of another organization does not read it');

select ok(not has_table_privilege('authenticated','qarar_iam.user_signatures_v2','SELECT'),'the table cannot be read directly');
select ok(not has_function_privilege('anon','api_v2.get_my_signature_v2()','EXECUTE') and not has_function_privilege('anon','api_v2.set_my_signature_v2(jsonb,integer,uuid)','EXECUTE'),'anonymous callers cannot use the contracts');
select is((select count(*) from pg_constraint where contype='f' and confrelid='qarar_iam.user_signatures_v2'::regclass),0::bigint,'no signed document references the saved signature');

set local "request.jwt.claims"='{"sub":"86100000-0000-0000-0000-000000000003","role":"authenticated"}';
select lives_ok($$select api_v2.set_my_signature_v2(null,2,'86100000-0000-0000-0000-000000000014')$$,'the owner deletes the saved signature');
select is((select count(*) from qarar_audit.audit_logs l where entity_id='86100000-0000-0000-0000-000000000003' and action in ('iam.self.signature_update','iam.self.signature_remove') and row_to_json(l)::text not like '%0.987654%'),3::bigint,'each write is audited once, without the drawing');
update qarar_iam.users set status='inactive' where id='86100000-0000-0000-0000-000000000003';
select throws_ok($$select api_v2.set_my_signature_v2('[[[0.1,0.2],[0.5,0.6]]]'::jsonb,3,'86100000-0000-0000-0000-000000000015')$$,'42501',null,'an inactive account is denied');
select * from finish(); rollback;
