#!/bin/sh
set -eu

INTERVAL=${BACKUP_INTERVAL_SECONDS:-86400}
RETENTION_DAYS=${BACKUP_RETENTION_DAYS:-14}
mkdir -p /backups

while true; do
  file="/backups/record-$(date +%Y%m%d-%H%M%S).sql.gz"
  tmp="/backups/.record-$(date +%Y%m%d-%H%M%S).sql"
  echo "[backup] dumping to $file"
  if ! pg_dump --clean --if-exists -h "$PGHOST" -U "$PGUSER" -d "$PGDATABASE" > "$tmp"; then
    echo "[backup] pg_dump failed, skipping this run"
    rm -f "$tmp"
    sleep "$INTERVAL"
    continue
  fi
  gzip -c "$tmp" > "$file.part"
  if ! gzip -t "$file.part"; then
    echo "[backup] gzip verification failed"
    rm -f "$file.part" "$tmp"
    sleep "$INTERVAL"
    continue
  fi
  mv "$file.part" "$file"
  rm -f "$tmp"
  find /backups -name 'record-*.sql.gz' -mtime +"$RETENTION_DAYS" -delete
  sleep "$INTERVAL"
done
