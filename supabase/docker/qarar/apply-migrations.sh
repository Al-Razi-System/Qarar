#!/bin/sh
set -eu

# Development fixtures are opt-in at the deployment boundary. The production
# compose overlay sets this to false so the migration runner can keep mounting
# the tracked seed file without ever executing it in production.
apply_seed=${QARAR_APPLY_SEED:-true}
case "$apply_seed" in
  true|false) ;;
  *)
    echo "QARAR_APPLY_SEED must be either true or false" >&2
    exit 1
    ;;
esac

# A fresh volume has no auth.sessions until GoTrue starts, and GoTrue starts only
# after this runner. Migration 20261112050000 copies live sign-ins out of that
# table once; it has run on shared databases, so it cannot be edited. On a fresh
# volume only, an empty, marked stand-in lets that copy find nothing, and is
# always dropped before GoTrue creates the real table. An existing table is never
# touched: the drop only removes the table carrying this runner's marker.
drop_migration_stand_ins() {
  psql -Atq -c "do \$\$ begin if obj_description(to_regclass('auth.sessions'),'pg_class') = 'qarar-migration-stand-in' then drop table auth.sessions; end if; end \$\$;" >/dev/null 2>&1 || true
  psql -Atq -c "do \$\$ begin if obj_description(to_regnamespace('cron'),'pg_namespace') = 'qarar-migration-stand-in' then drop schema cron cascade; end if; end \$\$;" >/dev/null 2>&1 || true
}

lock_output=$(mktemp)
lock_pid=''
lock_backend_pid=''
release_migration_lock() {
  drop_migration_stand_ins
  if [ -n "$lock_backend_pid" ]; then
    psql -Atq -c "select pg_terminate_backend($lock_backend_pid)" >/dev/null 2>&1 || true
  fi
  if [ -n "$lock_pid" ]; then
    kill "$lock_pid" >/dev/null 2>&1 || true
    wait "$lock_pid" >/dev/null 2>&1 || true
  fi
  rm -f "$lock_output"
}
trap release_migration_lock EXIT INT TERM

# Keep one database session alive for the whole migration batch. Competing
# runners block on the same two-part key until this process disconnects.
psql -Atq >"$lock_output" 2>&1 <<'SQL' &
select 'QARAR_MIGRATION_LOCK_BACKEND=' || pg_backend_pid();
select pg_advisory_lock(19017, 20260724);
select 'QARAR_MIGRATION_LOCK_ACQUIRED';
select pg_sleep(2147483647);
SQL
lock_pid=$!

while ! grep -q 'QARAR_MIGRATION_LOCK_ACQUIRED' "$lock_output"; do
  if ! kill -0 "$lock_pid" >/dev/null 2>&1; then
    cat "$lock_output" >&2
    echo "Migration lock session terminated before acquiring the lock" >&2
    exit 1
  fi
  sleep 1
done
lock_backend_pid=$(sed -n 's/^QARAR_MIGRATION_LOCK_BACKEND=//p' "$lock_output" | head -1)
case "$lock_backend_pid" in
  ''|*[!0-9]*)
    cat "$lock_output" >&2
    echo "Migration lock backend PID was not reported" >&2
    exit 1
    ;;
esac

lock_hold_seconds=${QARAR_MIGRATION_LOCK_HOLD_SECONDS:-0}
case "$lock_hold_seconds" in
  ''|*[!0-9]*)
    echo "QARAR_MIGRATION_LOCK_HOLD_SECONDS must be a non-negative integer" >&2
    exit 1
    ;;
esac
if [ "$lock_hold_seconds" -gt 0 ]; then
  sleep "$lock_hold_seconds"
fi

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
declare migration_role record;
begin
  select rolsuper, rolcreaterole, rolbypassrls
  into migration_role
  from pg_roles
  where rolname = current_user;

  if current_setting('server_version_num')::integer < 150000 then
    raise exception 'Qarar requires PostgreSQL 15 or newer';
  end if;
  if not migration_role.rolsuper
     or not migration_role.rolcreaterole
     or not migration_role.rolbypassrls then
    raise exception
      'Migration role % must be SUPERUSER, CREATEROLE, and BYPASSRLS in the self-hosted environment',
      current_user;
  end if;
  if not exists(select 1 from pg_language where lanname = 'plpgsql') then
    raise exception 'PL/pgSQL is required';
  end if;
end;
$$;

create schema if not exists qarar_internal;
create table if not exists qarar_internal.applied_migrations (
  version text primary key,
  checksum_sha256 text,
  applied_at timestamptz not null default now()
);
alter table qarar_internal.applied_migrations
  add column if not exists checksum_sha256 text;
do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'qarar_internal.applied_migrations'::regclass
      and conname = 'applied_migrations_checksum_sha256_check'
  ) then
    alter table qarar_internal.applied_migrations
      add constraint applied_migrations_checksum_sha256_check
      check (checksum_sha256 is null or checksum_sha256 ~ '^[0-9a-f]{64}$');
  end if;
end;
$$;

-- The CLI image exposes auth.jwt(), while the self-hosted image may only expose
-- auth.uid()/auth.role(). Keep application migrations portable across both stacks.
create or replace function auth.jwt()
returns jsonb
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim', true), ''),
    nullif(current_setting('request.jwt.claims', true), ''),
    '{}'
  )::jsonb;
$$;
alter function auth.jwt() owner to supabase_auth_admin;

-- Supabase images differ in how auth.uid()/auth.role() read PostgREST claims:
-- some use the legacy request.jwt.claim.* settings while newer gateways set a
-- JSON request.jwt.claim(s). Accept both representations so authorization does
-- not silently lose the caller identity after an image or gateway upgrade.
create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), '')::uuid,
    nullif(auth.jwt() ->> 'sub', '')::uuid
  );
$$;
alter function auth.uid() owner to supabase_auth_admin;

create or replace function auth.role()
returns text
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(auth.jwt() ->> 'role', '')
  );
$$;
alter function auth.role() owner to supabase_auth_admin;
SQL

# Storage API owns the storage schema and initializes it independently from
# project migrations. On a fresh Compose volume it must create its official
# tables before migrations seed the private Qarar evidence bucket or grant
# governed access to storage.objects.
storage_wait_attempt=0
until [ "$(psql -Atqc "select to_regclass('storage.buckets') is not null")" = "t" ]; do
  storage_wait_attempt=$((storage_wait_attempt + 1))
  if [ "$storage_wait_attempt" -ge 120 ]; then
    echo "Storage schema was not initialized before project migrations" >&2
    exit 1
  fi
  sleep 1
done

# A migration image must be able to account for every entry already recorded
# by the target database before it changes that database. Without this gate a
# rebuilt image can silently continue from a ledger whose historical source
# files are missing, making restore and incident recovery non-reproducible.
applied_versions=$(psql -Atqc "select version from qarar_internal.applied_migrations where version <> 'seed' order by version")
for applied_version in $applied_versions; do
  if [ ! -f "/migrations/$applied_version.sql" ]; then
    echo "Applied migration is absent from this release image: $applied_version" >&2
    exit 1
  fi
done

psql -v ON_ERROR_STOP=1 -Atq <<'SQL'
do $$
begin
  if to_regclass('auth.sessions') is null then
    create table auth.sessions(id uuid primary key, user_id uuid, created_at timestamptz, updated_at timestamptz,
      not_after timestamptz, refreshed_at timestamp, user_agent text, ip inet);
    comment on table auth.sessions is 'qarar-migration-stand-in';
  end if;
  -- Migrations 20261112084000 and 20261112085000 schedule jobs without checking for
  -- pg_cron, unlike the migrations before them. Where pg_cron is absent (the
  -- isolated E2E stack), a marked no-op lets them apply; no job runs there.
  if not exists(select 1 from pg_extension where extname = 'pg_cron') and to_regnamespace('cron') is null then
    create schema cron;
    comment on schema cron is 'qarar-migration-stand-in';
    create function cron.schedule(job_name text, schedule text, command text) returns bigint
      language sql as 'select 0::bigint';
  end if;
end
$$;
SQL

for migration in $(find /migrations -maxdepth 1 -type f -name '*.sql' | sort); do
  version=$(basename "$migration" .sql)
  checksum=$(sha256sum "$migration" | awk '{print $1}')
  applied=$(psql -Atqc "select checksum_sha256 from qarar_internal.applied_migrations where version = '$version'")
  exists=$(psql -Atqc "select exists(select 1 from qarar_internal.applied_migrations where version = '$version')")
  if [ "$exists" = "t" ]; then
    if [ -z "$applied" ]; then
      psql -v ON_ERROR_STOP=1 -c \
        "update qarar_internal.applied_migrations set checksum_sha256 = '$checksum' where version = '$version' and checksum_sha256 is null"
    elif [ "$applied" != "$checksum" ]; then
      echo "Checksum mismatch for applied migration: $version" >&2
      exit 1
    fi
    echo "Skipping verified migration: $version"
    continue
  fi

  echo "Applying migration: $version"
  # Apply the migration and its ledger entry in one transaction. A statement
  # failure or container interruption cannot leave an unrecorded partial schema.
  # Historical Qarar migrations may already contain one outer BEGIN/COMMIT
  # pair. Remove only standalone transaction-control lines and let this runner
  # own the single transaction that also records the checksum. Keeping the
  # file's COMMIT would end psql's --single-transaction before the ledger write.
  # check_function_bodies=off (as pg_dump and pg_restore set it): GoTrue creates
  # its own auth tables (auth.sessions among them) only after this runner
  # finishes, so a fresh volume must accept SQL function bodies that reference
  # them. Bodies are still validated when the functions run.
  {
    awk '
      tolower($0) ~ /^[[:space:]]*begin[[:space:]]*;[[:space:]]*$/ { next }
      tolower($0) ~ /^[[:space:]]*commit[[:space:]]*;[[:space:]]*$/ { next }
      { print }
    ' "$migration"
    printf "\ninsert into qarar_internal.applied_migrations(version,checksum_sha256) values ('%s','%s');\n" \
      "$version" "$checksum"
  } | PGOPTIONS="${PGOPTIONS:-} -c check_function_bodies=off" \
    psql -v ON_ERROR_STOP=1 --single-transaction
done

if [ "$apply_seed" = "true" ]; then
  seed_checksum=$(sha256sum /seed/seed.sql | awk '{print $1}')
  seed_applied=$(psql -Atqc "select checksum_sha256 from qarar_internal.applied_migrations where version = 'seed'")
  seed_exists=$(psql -Atqc "select exists(select 1 from qarar_internal.applied_migrations where version = 'seed')")
  if [ "$seed_exists" != "t" ]; then
    echo "Applying development seed"
    psql -v ON_ERROR_STOP=1 --single-transaction \
      -f /seed/seed.sql \
      -c "insert into qarar_internal.applied_migrations(version,checksum_sha256) values ('seed','$seed_checksum')"
  elif [ -z "$seed_applied" ]; then
    psql -v ON_ERROR_STOP=1 -c \
      "update qarar_internal.applied_migrations set checksum_sha256 = '$seed_checksum' where version = 'seed' and checksum_sha256 is null"
  elif [ "$seed_applied" != "$seed_checksum" ]; then
    echo "Checksum mismatch for applied development seed" >&2
    exit 1
  fi
else
  echo "Skipping development seed (QARAR_APPLY_SEED=false)"
fi
