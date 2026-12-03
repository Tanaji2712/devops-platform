# The ImmverseAI DevOps Assignment, Explained

Deadline: **Fri 5 Dec 2026, 10:00 AM IST**, email a link to talent@immverse.ai.
Time budget they expect: 8-10 hours over 3 days. You are **not expected to build everything**;
they grade *what you built vs. what you only described*, and whether you **labelled what you did not run**.
You must also be able to defend every line in a 60-minute review.

## 1. What they are really testing

This is a senior-level design exercise disguised as a build task. The grading signal is:

1. Do you separate concerns cleanly (provider / platform / app layers)?
2. Do you know the hard parts of zero-downtime (DB migrations, worker draining, graceful shutdown)?
3. Can you do capacity maths instead of hand-waving?
4. Are you honest about what is real vs. paper design?
5. Can you justify decisions and name rejected alternatives?

## 2. The problem in one paragraph

A black-box app (stateless API, Redis-queue worker, PostgreSQL, Redis). Build a platform that:
provisions infra on any cloud, ships the app through dev -> staging -> prod with zero downtime,
autoscales 15x in under 5 minutes, and supports one shared stack plus many dedicated per-tenant stacks.
EU tenant data must stay in the EU. Budget USD 9k/month steady, 16k at peak.

## 3. Requirement-by-requirement

| # | They ask | What it means in plain words | Where in this repo |
|---|----------|------------------------------|--------------------|
| 1 | Cloud-agnostic IaC | Terraform split in layers. Only the *provider layer* knows AWS vs kind. Platform + app layers just consume "a Kubernetes cluster, a Postgres URL, a Redis URL, a secrets store". List what is NOT portable (IAM, LB annotations, managed DB specifics). | `infra/` |
| 2 | Full automation | `make bootstrap` from empty account to running platform. Remote state, drift detection (scheduled `terraform plan -detailed-exitcode`), secrets manager. | `infra/`, `.github/workflows/drift.yml`, `scripts/bootstrap.sh` |
| 3 | Multi-stage pipeline | Build image once, scan (Trivy), sign (cosign), promote the **same digest** through dev/staging/prod. Gates use real metrics (Prometheus), not just "tests passed". | `.github/workflows/` |
| 4 | Deployment strategy | Pick and justify. Suggested: **API = canary** (Argo Rollouts, 5/25/50/100 with metric analysis), **Worker = rolling with drain** (blue/green is wasteful for queue consumers). GitOps (Argo CD pull). Rollout order: shared -> dedicated rings -> regions. | `deploy/`, `docs/architecture.md` |
| 5 | Zero downtime | preStop + SIGTERM handling, readiness probes, PodDisruptionBudgets, worker `terminationGracePeriodSeconds` > 60s, expand/contract DB migrations. | `deploy/helm/app/` |
| 6 | Autoscale 15x < 5 min | API: HPA on CPU/RPS with pre-warmed headroom + node autoscaler (Karpenter). Worker: KEDA on Redis list length. Show maths and DB connection limits (PgBouncer). | `deploy/helm/app/templates/`, `docs/capacity.md` |
| 7 | Multi-deployment | One Terraform module + one values template -> N tenants. New tenant = one reviewed PR adding `tenants/<name>.yaml`. Fleet rollout with halt on failure. EU tenants pinned to EU region by policy. | `tenants/`, `scripts/` |
| 8 | Operations | SLOs, burn-rate alerts, per-tenant dashboards (label `tenant`), runbooks, backups, **a restore test you actually run**. | `docs/slo.md`, `runbooks/` |
| 9 | Cost + 90-day plan | Monthly estimate steady vs peak, roadmap. | `docs/cost-and-roadmap.md` |

## 4. Deliverables checklist

- [ ] Git repo (README, IaC, pipelines, scripts), public or shared link
- [ ] Architecture doc, max 5 pages: diagram, >= 5 decisions with rejected alternatives, top 5 risks
- [ ] Evidence: deploy under load with no errors, auto-rollback of a bad release, 15x load test, restore test
- [ ] Change-request addendum (1 page): second dedicated stack on a different cloud, US-West with US-East failover. (Released after 24 hours; plan to write it on Dec 4.)

## 5. Honest scope: build vs. describe

Be explicit in the README with a table of `RUN` / `VALIDATED ONLY` / `DESIGN ONLY`.

| Item | Realistic status for you |
|------|--------------------------|
| kind cluster + Helm chart + Argo Rollouts + KEDA + load test | **Run locally** (this is your evidence source) |
| Terraform AWS provider layer | **terraform validate/plan only** unless you spend AWS credits |
| Canary auto-rollback of a bad release | **Run on kind** with a deliberately failing image |
| Restore test | **Run on kind** (pg_dump/restore, or CloudNativePG/WAL if time) |
| Multi-region, second cloud, EU residency enforcement | **Design + policy-as-code**, label as not run |
| Cost model | Spreadsheet maths, label as estimate |

## 6. Suggested 3-day schedule (today is Wed 2 Dec evening)

| When | Do |
|------|----|
| Wed night (2h) | Read this doc, skim `docs/architecture.md`, install kind/helm/terraform/k6 locally |
| Thu (4-5h) | Spin up kind, deploy a stand-in app (see README), canary + KEDA + PDB working, record evidence |
| Thu night (2h) | Architecture doc to PDF, README labels, push to GitHub |
| Fri early morning | Final check, email the link by 9:00 AM (deadline is 10:00 AM, Fri 5 Dec) |
| After submitting | Prepare for the 60-minute review; write the 1-page addendum when they release the change request |

The deadline is Friday 10 AM, so your real working time is Wed night plus all of Thursday. Do not wait until 9:59.

## 7. The stand-in app (important)

The real app is a black box you do not have. For evidence, use a tiny stand-in that matches the contract
(port 8080, `/healthz`, `/readyz`, `/metrics`, Redis-queue worker). `scripts/` and `deploy/` assume this
contract, so swapping in the real image is a values change only. Say this clearly in your README.

## 8. Review prep: questions you must be able to answer

- Why canary for API but rolling for worker?
- How does a worker finish a 60 s job during a rollout? (grace period + stop-consuming signal + KEDA scale-down policy)
- A migration is not backward compatible. What do you do? (expand/contract; ship expand first, code, contract later; never contract in the same release)
- How does rollback work *after* a migration ran? (forward-fix or roll back code that is compatible with the expanded schema)
- Why PgBouncer? (15x pods x pool size can exceed `max_connections`)
- How is "EU data never leaves the EU" enforced, not just documented? (region-pinned state + SCP/org policy + Kyverno/OPA admission + CI check on tenant file)
