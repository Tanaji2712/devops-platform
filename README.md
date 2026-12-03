# Cloud-agnostic, automated, zero-downtime deployment platform

Submission for the ImmverseAI Senior DevOps assignment.
Read first: `docs/architecture.md` (the design, also provided as `docs/architecture.pdf`). Background: `docs/00-assignment-explained.md`.

## Honest status: what was run vs. what is only written

Local environment used: WSL2 Ubuntu on a laptop (about 3.75 GB RAM visible to WSL, cgroup v1), Docker engine, kind. No cloud account was used.

| Area | Status | Evidence / note |
|------|--------|-----------------|
| `scripts/validate_tenant.py` (EU residency check) | **RUN** | Passes on `tenants/shared.yaml`; fails an EU tenant with a US failover region (tested) |
| Terraform `infra/providers/kind` | **RUN** | `init`, `validate` and `apply` succeeded: kind cluster (control-plane + 1 worker), in-cluster Postgres and Redis created |
| Terraform `infra/providers/aws` | **VALIDATED ONLY** | `init -backend=false` and `validate` pass. **Never planned or applied** (no AWS account used) |
| Terraform `infra/platform` | **PARTIALLY APPLIED** | Argo Rollouts and KEDA installed on kind per Terraform state. Argo CD and kube-prometheus-stack did **not** finish installing (an earlier interrupted attempt left Helm release names in use; the cluster was then removed to free memory). Config is untested end to end |
| Helm chart `deploy/helm/app` | **LINTED + TEMPLATED** | `helm lint` passes, `helm template` renders. **Never installed** on a cluster |
| Canary analysis, auto-rollback | **NOT RUN** | Manifests only. No evidence is claimed |
| KEDA queue scaling, HPA, PDB behaviour | **NOT RUN** | Manifests only |
| Zero-downtime deploy under load | **NOT RUN** | Design only (`docs/architecture.md` section 3) |
| 15x load test | **NOT RUN** | `loadtest/k6-15x.js` written, not executed. Capacity maths is on paper (`docs/capacity.md`) |
| Backup and restore test | **NOT RUN** | `scripts/backup_restore_test.sh` written, not executed. AWS PITR steps are in `runbooks/restore.md` (not run) |
| GitHub Actions (`release`, `drift`, `tenant-validate`) | **NOT RUN** | YAML parses; no pipeline execution |
| Shell scripts, Python | **SYNTAX-CHECKED** | `bash -n`, `py_compile` only (except the tenant validator, which was run) |
| Multi-region, second cloud, runtime EU enforcement (SCP, admission policy) | **DESIGN ONLY** | |
| Cost model, SLO maths | **ESTIMATES** | Not checked against the AWS Pricing Calculator; assumptions flagged in `docs/` |

Why the runtime evidence is missing: the laptop could not host the full stack (see below), and I chose to report that plainly rather than fabricate results.

## Findings from the local runs (worth knowing in review)

1. **kind default node image failed on cgroup v1.** The Terraform kind provider and `kind create cluster` picked Kubernetes v1.37, and `kubeadm init` timed out (API server never became ready). Pinning `node_image = "kindest/node:v1.31.2"` in `infra/providers/kind/main.tf` fixed it. A direct `kind create cluster --image kindest/node:v1.31.2` test reached Ready in 16 s. Moving WSL to cgroup v2 is the longer-term fix.
2. **Memory is the real constraint.** About 3.75 GB for WSL cannot hold a multi-node kind cluster plus Prometheus stack, Argo CD, KEDA, Postgres and Redis. The local cluster was trimmed to 1 control-plane + 1 worker. The next step would be raising WSL memory (`.wslconfig`) and re-running `scripts/bootstrap.sh kind`.
3. **Chart bug found and fixed before running:** the API Services had no `app: api` label and unnamed ports, so the ServiceMonitor would not have matched them and the canary metric gate would have had no data. Fixed in `deploy/helm/app/templates/api-rollout.yaml`.
4. **Local images have no registry digest**, so the chart accepts `image.tag` as a fallback for kind only. Real environments always use `image.digest` (promotion pipeline refuses non-digest references).

## The application

The real application is a black box. `app/` contains a **stand-in** that matches only the stated contract (`:8080 /healthz /readyz /metrics`, a Redis-queue worker mode, `FAIL_RATE` env to simulate a bad release). Swapping in the real image changes only `image.repository` and the digest. The worker entrypoint (`args: ["worker"]`) and the metric names used by the rollout gate (`http_requests_total`, `http_request_duration_seconds_bucket`) are **assumptions** to confirm against the real app.

## Layout
infra/providers/{aws,kind} provider layer (same output contract)
infra/platform Argo CD, Argo Rollouts, KEDA, Prometheus (cloud-agnostic)
deploy/helm/app API (canary) + worker (rolling) + KEDA/HPA/PDB/PgBouncer
tenants/ one file per tenant; _template.yaml
.github/workflows release (build once -> promote by digest), drift, tenant validation
scripts/ bootstrap, promote, gate, fleet rollout, restore test, tenant validator
loadtest/ k6 15x ramp
docs/ runbooks/ architecture, capacity, cost/roadmap, SLOs, runbooks


## How to produce the missing evidence (needs about 8 GB RAM for WSL/Docker)

1. `scripts/bootstrap.sh kind`: cluster, Postgres, Redis, then Argo CD, Argo Rollouts, KEDA, Prometheus.
2. Build and load the stand-in: `docker build -t standin:v1 app && kind load docker-image standin:v1 --name platform-local`.
3. Create the `app-db` Secret (`user`, `password`), then `helm install shared deploy/helm/app --set image.repository=standin --set image.tag=v1`.
4. Zero-downtime deploy: run `loadtest/k6-15x.js` while changing the image. Save the k6 summary and `kubectl argo rollouts get rollout` output to `docs/evidence/`.
5. Auto-rollback: release a build with `FAIL_RATE=0.2`; the analysis should abort and traffic returns to stable.
6. 15x test: `loadtest/run.sh local full` (kind has no node autoscaling, so it cannot prove the 5-minute node-scale claim).
7. Restore test: `scripts/backup_restore_test.sh`.

## Change request (released after 24 h)

A one-page addendum for a second dedicated stack on a different cloud, US-West with US-East failover, goes in `docs/addendum-change-request.md` once released.
EOF
