#!/bin/sh
# Production release on server 2: backup, sources, migrations through the official runner, new dashboard image.
# Run on the server from ~/qarar with REL set to the release commit (short sha); the image must already be loaded.
set -eu
REL=${1:?release short sha}
cd ~/qarar
C="docker compose -f supabase/docker/docker-compose.yml -f deploy/server2/docker-compose.supabase.yml --env-file deploy/server2/.env.production"
A="docker compose -f deploy/server2/docker-compose.app.yml --env-file deploy/server2/.env.production"
docker image inspect qarar-dashboard:prod-$REL >/dev/null
echo "== backup"
stamp=$(date -u +%Y%m%d-%H%M)
docker exec qarar-prod-db pg_dump -U supabase_admin -d postgres -Fc > ~/backups/qarar-db-$stamp-before-$REL.dump
ls -la ~/backups/qarar-db-$stamp-before-$REL.dump
echo "== migrations (official runner)"
$C run --rm --no-deps db-migrate 2>&1 | grep -vE "^Skipping verified" | grep -E "^Applying|mismatch|absent|ERROR|Skipping development seed" || true
docker exec qarar-prod-db psql -U supabase_admin -d postgres -At -c "select count(*) from qarar_internal.applied_migrations"
echo "== dashboard image"
prev=$(grep '^QARAR_DASHBOARD_IMAGE=' deploy/server2/.env.production)
echo "previous: $prev"
sed -i "s|^QARAR_DASHBOARD_IMAGE=.*|QARAR_DASHBOARD_IMAGE=qarar-dashboard:prod-$REL|" deploy/server2/.env.production
$A up -d dashboard
echo "== done"
