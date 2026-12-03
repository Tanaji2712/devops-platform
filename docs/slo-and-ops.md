# SLOs, alerts, per-tenant visibility

| | Shared | Dedicated |
|--|--------|-----------|
| Availability SLO | 99.9 % (43.2 min error budget per 30 days) | 99.95 % (21.6 min per 30 days) |
| Latency SLO | p95 < 400 ms | p95 < 400 ms |
| SLI | non-5xx / all requests at the load balancer (excluding health probes) | same |

## Alerts (multi-window burn rate, per tenant)

Prometheus rule (the `tenant` label is stamped at scrape time by the ServiceMonitor relabelling):

```yaml
- alert: ErrorBudgetFastBurn
  expr: |
    (sum by (tenant) (rate(http_requests_total{code=~"5.."}[5m])) / sum by (tenant) (rate(http_requests_total[5m]))) > (14.4 * 0.001)
    and
    (sum by (tenant) (rate(http_requests_total{code=~"5.."}[1h])) / sum by (tenant) (rate(http_requests_total[1h]))) > (14.4 * 0.001)
  labels: { severity: page }
```

(0.001 is the 99.9 % budget; dedicated tenants use 0.0005.) Add a slow-burn rule at 6x over 6 h / 30 min (ticket). Other pages: p95 > 400 ms for 10 min; oldest queue job age > 5 min; Postgres connections > 80 % of the limit; replication lag; backup older than 26 h.

**Status:** the rule is written, not loaded into a cluster in this repo.

## Per-tenant visibility

Every tenant's workloads carry a `tenant` label; one Grafana dashboard with a `tenant` variable shows request rate, errors, p95, queue depth, DB connections and error-budget remaining. Dedicated tenants additionally get an isolated Prometheus in their own stack, with a federation of SLO metrics only to the central one (nothing personal leaves an EU region).

## Backups and restore

- RDS automated backups with point-in-time recovery (14 days in prod), plus a daily snapshot copied to a second EU region (never outside the EU).
- Redis holds queue state and cache; AOF enabled, and jobs must be re-drivable.
- **Restore test:** `scripts/backup_restore_test.sh` seeds data, dumps, drops, restores to a new database, and compares row count and checksum, with timing. The local version is pg_dump based; the AWS PITR procedure is in `runbooks/restore.md` and is **not run**.
