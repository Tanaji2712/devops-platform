# Runbook: bad release / rollback

**Trigger:** alert ErrorBudgetFastBurn, or an Argo Rollout in `Degraded`/`Paused` state.

1. Check state: `kubectl argo rollouts get rollout <tenant>-api -n <env>`.
2. If the analysis failed the rollout has already aborted and traffic is back on stable. Confirm 5xx and p95 are normal on the stable service.
3. If it has not aborted and users are affected: `kubectl argo rollouts abort <tenant>-api -n <env>`.
4. Stop the fleet: cancel the `promote-prod-fleet` job (or let it halt on the failed gate). Later rings are untouched.
5. Revert the commit in `deploy/envs/` so Git matches the cluster (Argo CD would otherwise try to re-apply it).
6. **If a migration ran:** do not run a down-migration. Roll back the code to the previous digest; expand-only migrations keep it compatible. If the migration was destructive, treat it as a data incident: restore (runbooks/restore.md) and escalate.
7. Write the RCA (timeline, trigger, detection, impact, corrective and preventive actions) within 2 working days.
