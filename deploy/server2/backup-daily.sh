#!/bin/sh
# Daily backup of production on the second server (cron, 02:40 server time). Keeps 14 days.
# Database as a pg_dump custom archive plus the stored files. Copy ~/backups off this server too.
set -eu
dest="$HOME/backups"; mkdir -p "$dest"; chmod 700 "$dest"
stamp=$(date +%Y%m%d-%H%M)
docker exec qarar-prod-db pg_dump -U supabase_admin -d postgres -Fc -f /tmp/backup.dump
docker cp qarar-prod-db:/tmp/backup.dump "$dest/qarar-db-$stamp.dump"
docker exec qarar-prod-db rm -f /tmp/backup.dump
docker run --rm -v qarar-prod-storage-data:/v:ro -v "$dest":/out alpine tar -czf "/out/qarar-storage-$stamp.tgz" -C /v .
find "$dest" -name 'qarar-*' -mtime +14 -delete
