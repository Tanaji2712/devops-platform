# Runbook: restore PostgreSQL

**Status: AWS steps are NOT RUN (no AWS account used). The local pg_dump test is `scripts/backup_restore_test.sh`.**

1. Declare the incident, freeze deploys (pause Argo CD auto-sync for the tenant).
2. Choose the recovery point (just before the bad change).
3. AWS: `aws rds restore-db-instance-to-point-in-time --source-db-instance-identifier <tenant>-prod --target-db-instance-identifier <tenant>-prod-restore --restore-time <UTC time> --region <same EU region>`. Restore **in the same region** (EU data must not leave the EU).
4. Verify on the restored instance: row counts for key tables and the latest expected record.
5. Cut over: update the `postgres` secret in Secrets Manager and restart PgBouncer, or repoint DNS; keep the old instance until verified.
6. Measure RTO and RPO and record them; re-enable auto-sync.
