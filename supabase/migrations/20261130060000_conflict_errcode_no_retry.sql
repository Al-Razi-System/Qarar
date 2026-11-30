-- A stale-version conflict was raised as 40001 (serialization_failure). PostgREST retries a transaction
-- that fails with 40001, and a logical conflict never clears, so one request looped about 14 times a
-- second until the gateway timed out (504) and kept looping after it. Every qarar function that raises
-- 40001 now raises PT409 with the same Arabic message: PostgREST answers 409 once and does not retry.
-- CREATE OR REPLACE keeps each function's OID, owner, grants and registry rows.
-- Impact map: docs/engineering/impact/CONFLICT_ERRCODE_NO_RETRY_AR.md
begin;

do $$
declare
  r record;
  v_count integer := 0;
begin
  for r in
    select p.oid
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname like 'qarar\_%'
      and p.prokind = 'f'
      and pg_get_functiondef(p.oid) ~ 'errcode\s*=\s*''40001'''
  loop
    execute regexp_replace(pg_get_functiondef(r.oid), 'errcode(\s*)=(\s*)''40001''', 'errcode\1=\2''PT409''', 'g');
    v_count := v_count + 1;
  end loop;
  raise notice 'conflict errcode moved to PT409 in % functions', v_count;
end
$$;

-- The governance envelope names a version conflict whichever of the two codes reaches it.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('api_v2.governance_error_envelope'::regproc);
  if v_def !~ 'p_sqlstate=''40001''' then
    raise exception 'governance_error_envelope changed shape; review this migration';
  end if;
  execute replace(v_def, 'p_sqlstate=''40001''', 'p_sqlstate in (''40001'',''PT409'')');
end
$$;

notify pgrst, 'reload schema';
commit;
