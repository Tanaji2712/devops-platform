# Architecture: cloud-agnostic, zero-downtime deployment platform

## 1. Diagram

```mermaid
flowchart TB
  dev[Developer PR] --> ci[CI: build once, Trivy scan, cosign sign]
  ci -->|digest sha256:...| gitops[(Git: deploy/envs + tenants/*.yaml)]
  gitops -->|pull| argo[Argo CD per cluster]
  subgraph EU region [EU region: eu-west-1 / failover eu-central-1]
    subgraph shared [Shared stack]
      ing1[LB / Ingress] --> api1[API Rollout - canary]
      api1 --> pgb1[PgBouncer] --> pg1[(RDS Postgres Multi-AZ)]
      api1 --> r1[(Redis)]
      r1 --> w1[Worker Deployment + KEDA]
      w1 --> pgb1
    end
    subgraph ded [Dedicated tenant stack, one per tenant, same template]
      api2[API] --> pg2[(own RDS)]
      api2 --> r2[(own Redis)] --> w2[Worker]
    end
  end
  argo --> shared
  argo --> ded
  prom[Prometheus + Grafana, label: tenant] -. metrics gate .-> api1
  prom -. metrics gate .-> api2
```

Layers (only the first knows the cloud):

| Layer | Owns | Portable? |
|-------|------|-----------|
| Provider (`infra/providers/<target>`) | network, Kubernetes, Postgres, Redis, secrets | No, one module per target, **same output contract** |
| Platform (`infra/platform`) | Argo CD, Argo Rollouts, KEDA, Prometheus | Yes, needs only a kubeconfig |
| App (`deploy/helm/app`) | API, worker, PgBouncer, HPA/KEDA, PDB, rollout analysis | Yes (values change per tenant) |

**Not portable** (be explicit in the review): IAM/IRSA vs workload identity; load balancer annotations and
ingress class; managed Postgres/Redis feature differences (PITR, parameter groups, failover mechanics); node
autoscaling (Karpenter is AWS-first); the object store used for backups; KMS; per-cloud network CIDR/peering
and egress costs.

## 2. Decisions and rejected alternatives

| # | Decision | Why | Rejected |
|---|----------|-----|----------|
| D1 | **Kubernetes as the portability boundary**, managed DB/Redis per cloud behind an output contract | A cluster is the one thing that is similar everywhere; managed data services save ops time and give PITR | Self-hosted Postgres in-cluster everywhere (best portability, but we own HA/backups at 99.95%); a cloud-abstraction tool such as Crossplane (more moving parts than the time allows) |
| D2 | **Canary (Argo Rollouts) for the API** with 5/25/50 % steps gated on error rate and p95 from Prometheus | The API takes live traffic, so a bad release should touch 5 % first; automatic abort restores stable | Blue/green for the API (full 2x cost at peak, all-or-nothing flip); plain rolling (no metric gate, no traffic weighting) |
| D3 | **Rolling update with draining for the worker** | No traffic to split; any replica can take any job; blue/green would double worker cost for nothing | Canary for the worker (needs queue partitioning to be meaningful) |
| D4 | **GitOps pull (Argo CD)** for deploys; CI only commits the digest | Cluster credentials never leave the cluster; drift is self-healed; works the same on every cloud; one fleet = one ApplicationSet | Pipeline push with kubectl/helm (CI holds prod credentials in every region; no continuous reconciliation) |
| D5 | **Expand/contract migrations, never contract in the same release** | The app runs migrations on startup and some are not backward compatible; old and new code overlap during a canary, so the schema must serve both | "Stop the world" maintenance window (breaks 99.9 %); relying on down-migrations to roll back (unsafe with data written by new code) |
| D6 | **KEDA on Redis queue length for workers; HPA on CPU with a low target (50 %) for the API** | Queue depth is the real demand signal for workers; CPU headroom lets the API absorb the first seconds of a 15x ramp | CPU-based worker scaling (a worker blocked on a slow job looks idle); request-rate API scaling (extra metrics pipeline in the critical path) |
| D7 | **PgBouncer (transaction mode) per stack** | 15x pods would otherwise open pods x pool connections to Postgres | Raising `max_connections` only (memory-bound, slower queries); app-side pools only |
| D8 | **Dedicated tenant = its own cluster + DB + Redis from the same template**, shared stack for everyone else | Isolation and the higher 99.95 % target; blast radius is one tenant | Namespace-per-tenant in the shared cluster (cheaper, but weaker isolation and shared failure domain); DB-per-tenant on shared RDS for dedicated tenants |

## 3. Zero downtime (summary)

- **API shutdown:** `preStop sleep 10` so the load balancer deregisters first, then SIGTERM; readiness flips to 503; 45 s grace.
- **Worker shutdown:** SIGTERM means "stop pulling, finish the current job"; grace period is 90 s, above the 60 s maximum job. KEDA scales down slowly (2 pods/min after a 5 min window) so draining pods are not churned.
- **Probes:** startupProbe allows up to 2 min because migrations run at startup; liveness never depends on dependencies.
- **PDBs:** API `minAvailable 80 %`, worker `maxUnavailable 10 %`, so node drains and Karpenter consolidation cannot take the service down.
- **Migrations:** release N ships *expand* only (add nullable column/table; keep the old one). Release N+1 switches reads/writes. Release N+2 *contracts* (drop old). Rollback after a migration means rolling back to code N-1, which still works against the expanded schema. A migration that cannot be expanded (type change, NOT NULL backfill) is split into add-new, dual-write, backfill, switch, drop.

## 4. Rollout order

Shared stack first (ring 0) -> canary tenants (ring 1) -> general dedicated tenants (ring 2) -> high-value tenants (ring 3). Within a ring one tenant at a time; the first failed analysis halts the fleet (`scripts/fleet_rollout.sh`). Regions are the outermost step: a full EU region soaks before the next region starts.

## 5. Multi-tenancy and EU residency

A tenant is one file in `tenants/`. A PR adds it; CI (`validate_tenant.py`) fails when `residency: eu` has a region or failover region outside the EU; Terraform then builds the stack and Argo CD's ApplicationSet picks it up. Runtime enforcement (**designed, not built**): org-level policy (AWS SCP denying non-EU regions for the EU account), region-scoped state buckets and KMS keys, no cross-region replication for EU data, and an admission policy that rejects EU-labelled workloads on non-EU clusters. Telemetry for EU tenants stays in-region; only aggregated, non-personal SLO metrics may leave.

## 6. Top 5 risks

| # | Risk | Mitigation |
|---|------|------------|
| R1 | **Worker concurrency and job duration are unknown** (black box), so the capacity maths rests on assumptions (docs/capacity.md) | Load test with the real worker first; sizing is a values change |
| R2 | **Non-backward-compatible migration slips into a canary** and breaks the stable pods | CI check that flags destructive DDL; expand/contract review rule; migration runs as a separate pre-release Job in production (target state) |
| R3 | **Postgres is the single scaling limit**: it cannot scale 15x like the stateless tiers | PgBouncer, read-heavy paths cached in Redis, load test against the DB, vertical headroom, alert on connections and replication lag |
| R4 | **Queue loss on Redis failure** (a Redis list is not durable by default) | Redis with AOF + replica in production; idempotent jobs; document RPOP vs reliable-queue semantics; ask the app owners for at-least-once behaviour |
| R5 | **Cost growth with dedicated tenants** (each carries its own cluster and databases, roughly USD 1.5-2k/month) | Budget cap on tenant count per ring; tenant file includes sizing; cost alert per tenant tag |

(Other risks to mention verbally: a single GitHub Actions/Argo control plane; cross-cloud differences in the second target; certificate and secret rotation.)

## 7. Implementation status (what is real vs. designed)

| Layer | Status |
|-------|--------|
| Provider layer (kind) | **Run**: kind cluster, Postgres and Redis created by Terraform on a laptop |
| Provider layer (AWS) | **Validated only** (`terraform validate`); never planned or applied |
| Platform layer | **Partly applied**: Argo Rollouts and KEDA installed on kind; Argo CD and monitoring did not finish on a memory-limited laptop |
| App layer (Helm) | **Linted and templated**; never installed, so canary rollback, KEDA scaling, PDB behaviour and the 15x test are **not demonstrated** |
| Tenant model and EU residency check | **Run**: CI validator rejects an EU tenant with a non-EU region or failover |
| Pipelines, drift detection, runbooks, cost and capacity maths | Written; pipelines not executed; numbers are estimates with flagged assumptions |

Full detail and findings (including the cgroup v1 / node-image issue found locally) are in the repository `README.md`.
