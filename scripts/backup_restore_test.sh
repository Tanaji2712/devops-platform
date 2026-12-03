#!/usr/bin/env bash
# Backup + restore test. Proves a backup is restorable and measures RTO. Logs go to docs/evidence/.
# Local (kind) version uses pg_dump; AWS uses RDS automated backups / PITR (described in runbooks/restore.md, NOT RUN).
set -euo pipefail
NS="${NS:-data}"; POD="${POD:-postgres-postgresql-0}"
mkdir -p docs/evidence
LOG="docs/evidence/restore-$(date +%Y%m%d-%H%M).log"
exec > >(tee "$LOG") 2>&1

PGPASS="$(kubectl -n "$NS" get secret postgres-postgresql -o jsonpath='{.data.password}' | base64 -d)"
psql_in() { kubectl -n "$NS" exec -i "$POD" -- env PGPASSWORD="$PGPASS" psql -U app -d "$1" -v ON_ERROR_STOP=1 -tA "${@:2}"; }

echo "[1] seed known data"
psql_in app -c "CREATE TABLE IF NOT EXISTS restore_probe(id serial primary key, v text); TRUNCATE restore_probe; INSERT INTO restore_probe(v) SELECT md5(g::text) FROM generate_series(1,10000) g;"
BEFORE="$(psql_in app -c 'SELECT count(*), md5(string_agg(v, '"''"' ORDER BY id)) FROM restore_probe;')"
echo "before: $BEFORE"

echo "[2] backup"
kubectl -n "$NS" exec "$POD" -- env PGPASSWORD="$PGPASS" pg_dump -U app -Fc app > /tmp/app.dump
ls -l /tmp/app.dump

echo "[3] simulate disaster: drop table"
psql_in app -c "DROP TABLE restore_probe;"

echo "[4] restore into a fresh database and time it (RTO)"
START=$(date +%s)
psql_in postgres -c "DROP DATABASE IF EXISTS app_restore;" -c "CREATE DATABASE app_restore;"
kubectl -n "$NS" exec -i "$POD" -- env PGPASSWORD="$PGPASS" pg_restore -U app -d app_restore < /tmp/app.dump
END=$(date +%s)
AFTER="$(psql_in app_restore -c 'SELECT count(*), md5(string_agg(v, '"''"' ORDER BY id)) FROM restore_probe;')"
echo "after:  $AFTER"
echo "restore seconds: $((END-START))"

[[ "$BEFORE" == "$AFTER" ]] && echo "RESULT: PASS (row count and checksum match)" || { echo "RESULT: FAIL"; exit 1; }
