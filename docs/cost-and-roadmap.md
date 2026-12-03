# Cost estimate and 90-day roadmap

**These are rough planning figures for AWS EU, not quotes. I did not run the AWS Pricing Calculator; do that before the review and replace the numbers. Treat each line as +/- 25 %.**

## Shared stack, steady state (monthly, USD)

| Item | Basis | Approx. |
|------|-------|---------|
| EKS control plane | 1 cluster | 75 |
| System nodes | 2 x m6i.large | 160 |
| API + worker nodes (Karpenter, mix of on-demand and spot) | about 10 vCPU average | 400 |
| RDS Postgres, Multi-AZ, r6g.2xlarge + 500 GB | | 1,300 |
| ElastiCache Redis, 2 x r6g.large | | 300 |
| NAT gateways (3) + data processing | | 300 |
| Load balancer + CloudFront/WAF (if used) | | 150 |
| Observability (Prometheus storage, logs, CloudWatch) | | 400 |
| Backups, snapshots, S3, ECR | | 150 |
| **Shared total** | | **about 3,200** |

## Dedicated tenant stack (each)

Own EKS (75) + small system nodes (160) + app nodes (200) + RDS Multi-AZ r6g.large (650) + Redis (150) + NAT (100) + observability (150) = **about 1,500 per tenant** (+/- 30 %).

**Budget consequence:** with USD 9,000, steady state fits the shared stack plus about **3 dedicated tenants** (3,200 + 3 x 1,500 = 7,700) with roughly 1,300 of margin. A fourth dedicated tenant breaks the budget, so tenant count has to be a business decision, or small tenants share a cluster (see D8 alternatives).

## Peak (15x)

Peak is short-lived: extra API pods (about 60) and worker pods (about 40) need roughly 30 vCPU more for the duration of the peak, about USD 1.5/h on-demand. If peaks last 4 h a day for a month that is about 180; the remaining peak cost is the database (a larger instance class or read capacity while hot) and data transfer. The USD 16,000 peak ceiling is **not** threatened by compute; the database sizing and egress are the real levers. **Estimate; validate with the 15x test.**

## Cost levers

Spot for workers (jobs must be idempotent); Savings Plans for the database and baseline nodes; one NAT per AZ in production only; Graviton nodes; scale dedicated non-prod to zero outside working hours; per-tenant cost tags and budget alerts.

## 90-day roadmap

| Days | Focus | Exit criteria |
|------|-------|---------------|
| 0-30 | **Foundation.** Real AWS bootstrap (remote state, VPC, EKS, RDS, Redis), Argo CD, canary pipeline, observability, secrets (External Secrets). Run the real app, measure per-pod capacity. | Shared stack in dev and staging; first release by digest with automatic rollback working |
| 31-60 | **Production and reliability.** Production shared stack, SLO and burn-rate alerting, load test to 15x on the real app, restore drills, runbooks, on-call. DevSecOps (policy as code, image admission). | 99.9 % SLO measured for 2 weeks; restore test passes in the real account; 15x test passed |
| 61-90 | **Multi-tenant and scale-out.** Tenant template hardening, first dedicated tenants in rings, EU residency controls (SCP, admission), fleet rollout with halt, cost per tenant dashboards, second target (other cloud) proof. | 3 dedicated tenants live from the template; new tenant in < 30 min measured; second cloud target applied once |
