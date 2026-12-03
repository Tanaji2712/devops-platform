# Cloud-agnostic, automated, zero-downtime deployment platform

Submission for the ImmverseAI Senior DevOps assignment. Start with `docs/00-assignment-explained.md` (what is being asked) and `docs/architecture.md` (the design).

## Honest status: what was run vs. what is only written

| Area | Status |
|------|--------|
| `scripts/validate_tenant.py` (EU residency check) | **RUN**: passes on `tenants/shared.yaml`; fails a tenant with an EU region and a US failover (tested) |
| `app/standin.py`, `scripts/*.py` | **Syntax-checked only** (`py_compile`) |
| Terraform: `infra/providers/kind`, `infra/platform` | **NOT RUN, NOT VALIDATED** (no terraform in the authoring sandbox). To run: `scripts/bootstrap.sh kind` |
| Terraform: `infra/providers/aws` | **NOT RUN, NOT VALIDATED**. Written against the public EKS/VPC modules; expect fixes on first `terraform validate` |
| Helm chart `deploy/helm/app` | **NOT RUN, NOT LINTED**. Run `helm lint` and `helm template` first |
| Canary analysis, auto-rollback, KEDA, PDB behaviour | **DESIGN + manifests only**; no cluster was available. Evidence to be produced on kind (see below) |
| GitHub Actions workflows (`release`, `drift`, `tenant-validate`) | **NOT RUN** |
| 15x load test, restore test | Scripts written, **NOT RUN**. Results must be added to `docs/evidence/` |
| Capacity maths, cost model | Calculations only; **assumptions flagged** in `docs/capacity.md` and `docs/cost-and-roadmap.md` |
| Multi-region, second cloud, runtime EU enforcement (SCP, admission) | **DESIGN ONLY** |

Update this table after each real run. Do not submit it claiming more than you ran.

## The application

The real application is a black box. `app/` contains a **stand-in** that matches only the stated contract (`:8080 /healthz /readyz /metrics`, a Redis-queue worker mode, `FAIL_RATE` env to simulate a bad release). Swapping in the real image changes only `image.repository` and the digest. The worker entrypoint (`args: ["worker"]`) and the metric names used by the rollout gate (`http_requests_total`, `http_request_duration_seconds_bucket`) are **assumptions** to confirm.

## Layout

```
infra/providers/{aws,kind}   provider layer (same output contract)
infra/platform               Argo CD, Argo Rollouts, KEDA, Prometheus (cloud-agnostic)
deploy/helm/app              API (canary) + worker (rolling) + KEDA/HPA/PDB/PgBouncer
tenants/                     one file per tenant; _template.yaml
.github/workflows            release (build once -> promote by digest), drift, tenant validation
scripts/                     bootstrap, promote, gate, fleet rollout, restore test, tenant validator
loadtest/                    k6 15x ramp
docs/ runbooks/              architecture, capacity, cost/roadmap, SLOs, runbooks
```

## How to produce the evidence locally (needs: Docker, kind, kubectl, helm, terraform, k6, argo-rollouts plugin)

1. `scripts/bootstrap.sh kind`: cluster, Postgres, Redis, then Argo Rollouts, KEDA, Prometheus.
2. Build and load the stand-in: `docker build -t standin:v1 app && kind load docker-image standin:v1 --name platform-local`.
3. Create the `app-db` Secret (`user`, `password`) in the target namespace, then `helm install shared deploy/helm/app` with `image.repository=standin`. Local images have no registry digest: either push to a local registry (so `@sha256:` works) or temporarily edit the image line, and **say so** in the README.
4. Deploy under load with no errors: run `loadtest/k6-15x.js` against the service while changing the image digest. Save the k6 summary and `kubectl argo rollouts get rollout` output to `docs/evidence/`.
5. Auto-rollback: release a build with `FAIL_RATE=0.2`; the analysis should abort and traffic returns to stable. Save the rollout events.
6. 15x test: `loadtest/run.sh local full`. kind will not match a real cloud (no node autoscaling), so describe the limit honestly.
7. Restore test: `scripts/backup_restore_test.sh`.

## Change request (released after 24 h)

A one-page addendum for a second dedicated stack on a different cloud, US-West with US-East failover, goes in `docs/addendum-change-request.md` once released. Points to think about now: a new provider-layer module with the same output contract, a `residency: us` tenant file, region-pair validation in `validate_tenant.py`, and the portability list in `docs/architecture.md`.
