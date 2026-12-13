#!/bin/sh
# Rebuild the production database on this server from a dump of the dev database.
# Used for the rehearsal and again on cutover night. DESTROYS the production volumes first.
#
#   sh deploy/server2/restore-from-dev.sh ~/restore     (run from the repository root on the server)
#
# The restore directory holds three files made on the dev server:
#   qarar.dump   pg_dump -U supabase_admin -d postgres -Fc
#   roles.sql    pg_dumpall --roles-only --no-role-passwords, only the qarar_* roles
#   storage.tgz  tar of the dev storage volume
set -eu
dir=${1:?restore directory}
for f in qarar.dump roles.sql storage.tgz; do [ -f "$dir/$f" ] || { echo "missing $dir/$f" >&2; exit 1; }; done

C="docker compose -f supabase/docker/docker-compose.yml -f deploy/server2/docker-compose.supabase.yml --env-file deploy/server2/.env.production"

echo "== stopping and wiping production volumes"
docker compose -f deploy/server2/docker-compose.app.yml --env-file deploy/server2/.env.production stop dashboard notification-worker 2>/dev/null || true
$C down -v --remove-orphans

echo "== fresh database"
$C up -d db
i=0; until docker exec qarar-prod-db pg_isready -U postgres -h localhost >/dev/null 2>&1; do
  i=$((i+1)); [ $i -lt 100 ] || { echo "database did not start" >&2; exit 1; }; sleep 3; done
sleep 10   # the image runs its init scripts, then restarts once

docker cp "$dir/qarar.dump" qarar-prod-db:/tmp/qarar.dump
docker cp "$dir/roles.sql" qarar-prod-db:/tmp/roles.sql
# Realtime creates this role when it first starts; the dump assigns realtime objects to it.
docker exec qarar-prod-db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -qc \
  "do \$\$ begin if not exists (select 1 from pg_roles where rolname='supabase_realtime_admin') then create role supabase_realtime_admin noinherit nologin; end if; end \$\$;"
docker exec qarar-prod-db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -qf /tmp/roles.sql

echo "== restoring"
docker exec qarar-prod-db sh -c 'pg_restore -U supabase_admin -d postgres --clean --if-exists --no-comments /tmp/qarar.dump > /tmp/restore.log 2>&1' || true
errors=$(docker exec qarar-prod-db sh -c 'grep -c "^pg_restore: error" /tmp/restore.log || true')
if [ "$errors" != "0" ]; then
  docker exec qarar-prod-db sh -c 'grep -A2 "^pg_restore: error" /tmp/restore.log' >&2
  echo "restore reported $errors errors; stopping" >&2
  exit 1
fi
docker exec qarar-prod-db rm -f /tmp/qarar.dump

echo "== stored files"
$C create storage >/dev/null 2>&1 || true
docker run --rm -v qarar-prod-storage-data:/v -v "$(cd "$dir" && pwd)":/in:ro alpine sh -c 'rm -rf /v/* && tar -xzf /in/storage.tgz -C /v'

echo "== starting the stack (migrations must find nothing new to apply)"
$C up -d
i=0; while [ "$(docker inspect -f '{{.State.Status}}' qarar-prod-migrations 2>/dev/null)" != "exited" ]; do
  i=$((i+1)); [ $i -lt 120 ] || { echo "migration runner did not finish" >&2; exit 1; }; sleep 3; done
code=$(docker inspect -f '{{.State.ExitCode}}' qarar-prod-migrations)
docker logs qarar-prod-migrations 2>&1 | grep -E '^Applying|Skipping development seed|mismatch|absent' || true
[ "$code" = "0" ] || { echo "migration runner failed ($code)" >&2; exit 1; }
# The wipe above recreated the stack network; application containers must be recreated to join it.
echo "== application services"
docker compose -f deploy/server2/docker-compose.app.yml --env-file deploy/server2/.env.production up -d --force-recreate
echo "== done"
