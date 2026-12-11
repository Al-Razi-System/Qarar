// Blocks sign-in for automated test identities left behind by a browser or integration script that
// was killed before its own cleanup ran. A test identity has an @example.test or @test.local email
// and lives in an isolated fixture organization; organizations holding any other user are never touched.
// Profiles, organizations and audit records are kept as evidence; only the Auth identity is banned.
// Usage: node scripts/retire-stale-test-identities.mjs [--apply]   (dry run without --apply)
import { execFileSync } from 'node:child_process';

const apply = process.argv.includes('--apply');
const db = process.env.QARAR_DEV_DB_CONTAINER ?? 'qarar-dev-supabase-db';
const sql = (body) => execFileSync('docker', ['exec', '-i', db, 'psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-U', 'supabase_admin', '-d', 'postgres'], { input: body, encoding: 'utf8' }).trim();

const stale = `
  select a.id from auth.users a
  join qarar_iam.users u on u.id = a.id
  where (a.email like '%@example.test' or a.email like '%@test.local')
    and coalesce(a.banned_until, '-infinity') <= now()
    and a.created_at < now() - interval '2 hours'
    and not exists (
      select 1 from qarar_iam.users other
      where other.organization_id = u.organization_id
        and other.email not like '%@example.test' and other.email not like '%@test.local')`;

const ids = sql(`${stale};`).split('\n').filter(Boolean);
console.log(`${ids.length} stale test identities can still sign in.`);
if (!apply || ids.length === 0) process.exit(0);

const result = sql(`begin;
  create temp table stale_ids on commit drop as ${stale};
  update auth.users set banned_until = now() + interval '100 years' where id in (select id from stale_ids);
  delete from auth.sessions where user_id in (select id from stale_ids);
  insert into qarar_audit.audit_logs(organization_id, actor_user_id, action, entity_type, entity_id, metadata)
  select u.organization_id, null, 'iam.test_identity.retired', 'users', u.id, '{"reason":"stale automated test identity"}'::jsonb
  from qarar_iam.users u where u.id in (select id from stale_ids);
  select count(*) from stale_ids;
  commit;`);
console.log(`Blocked sign-in for ${result.split('\n').filter(line => /^\d+$/.test(line)).pop()} identities.`);
