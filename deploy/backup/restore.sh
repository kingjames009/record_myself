#!/bin/sh
set -eu

if [ $# -ne 1 ]; then
  echo "usage: restore.sh <dump.sql.gz>" >&2
  exit 1
fi

if [ ! -f "$1" ]; then
  echo "dump file not found: $1" >&2
  exit 1
fi

gunzip -c "$1" | psql -v ON_ERROR_STOP=1 -h "$PGHOST" -U "$PGUSER" -d "$PGDATABASE"
