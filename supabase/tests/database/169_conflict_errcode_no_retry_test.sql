-- A version conflict must not use 40001: PostgREST retries that code forever.
-- Impact map: docs/engineering/impact/CONFLICT_ERRCODE_NO_RETRY_AR.md
begin;
create extension if not exists pgtap;
select plan(2);
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname like 'qarar\_%' and p.prokind='f' and pg_get_functiondef(p.oid) ~ 'errcode\s*=\s*''40001'''),
  0, 'no qarar function raises the retryable serialization code for a business conflict');
select is((api_v2.governance_error_envelope('PT409','x',gen_random_uuid())->>'error_code'), 'MODEL_VERSION_CONFLICT', 'the governance envelope still names a version conflict');
select * from finish();
rollback;
