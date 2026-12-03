# Capacity maths

**Everything marked ASSUMPTION is unmeasured; the real app is a black box. Replace with load-test results.**

## API (150 req/s baseline, 2,250 req/s peak)

| Input | Value | Source |
|-------|-------|--------|
| Peak load | 2,250 req/s | assignment |
| Per-pod sustainable rate at p95 < 400 ms | 100 req/s per 500 m CPU pod | **ASSUMPTION** (measure) |
| CPU target | 50 % | chart default; gives headroom while scaling |

- Pods for peak at target: 2,250 / (100 x 0.5) = **45 pods**.
- Survive the loss of one of 3 AZs at peak: 45 / (2/3) = **68 pods**. Chart max for shared is 120.
- Baseline: 150 / (100 x 0.5) = 3 pods; the chart floor is **6** (2 per AZ).
- Compute at 68 pods x 0.5 vCPU = 34 vCPU requested, about 9 nodes of 4 vCPU.

**Time to 15x (target < 5 min).** HPA adds up to 100 % every 30 s: 6 -> 12 -> 24 -> 48 -> 96 in about 2 min, plus up to ~15 s metric lag. New nodes (Karpenter) take roughly 60-90 s plus image pull. Expected total about 3-4 min (**estimate, to be shown by the 15x test**). The ramp in `loadtest/k6-15x.js` is 2 min, so the test is deliberately harsher than a gradual one. The low CPU target means the first 2x arrives on existing headroom.

## Worker (20,000 jobs/h)

20,000 / 3,600 = **5.6 jobs/s**. Little's law: concurrent jobs = rate x duration.

| Job duration | Concurrent jobs | Pods at concurrency 8 (**ASSUMPTION**) |
|--------------|-----------------|---------------------|
| 10 s | 56 | 7 |
| 30 s | 167 | 21 |
| 60 s (worst case) | 333 | 42 |

Chart max is 80 pods x 8 = 640 slots, **1.9x** headroom over the worst case. If the load is 20,000 jobs/h at *peak* only, baseline is 1/15 of that: about 22 slots (3 pods), and the chart floor is 2.

Queue scaling: KEDA targets 10 waiting jobs per replica. A caveat to state in review: the list length counts *waiting* jobs only, not in-flight ones, so a backlog of long jobs can hide from the metric. Mitigation: scale on a lower per-replica target, and alert on the age of the oldest job.

Drain: scale-down removes 2 pods/min after a 5 min stabilisation window, each with a 90 s grace period.

## Database limits

- Without pooling: (96 API pods + 80 worker pods) x pool of 10 = **1,760** connections, which is too many for an 8 vCPU instance to serve well even if `max_connections` allows it.
- With PgBouncer (transaction mode): 2 replicas x default pool 40 = **at most 80 server connections** per stack, independent of pod count. Client connections up to 3,000 per bouncer.
- Caveat: transaction pooling breaks session features (session-level advisory locks, `LISTEN/NOTIFY`, prepared statements in some drivers). **Verify with the real app**; if migrations use advisory locks, route migrations directly to Postgres.
- Other DB risks at peak: CPU on an `r6g.2xlarge` (8 vCPU), IOPS, and lock contention; the 15x test must include DB CPU and connection graphs.
