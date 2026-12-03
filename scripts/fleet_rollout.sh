#!/usr/bin/env bash
# Fleet rollout in rings; HALT on first failure (set -e). Order: shared (ring 0) -> canary tenants (1) -> general (2) -> high-value (3).
# Regions are the outermost loop in production (EU region fully before US); here rings are the unit.
# Usage: scripts/fleet_rollout.sh <digest>
set -euo pipefail
DIGEST="${1:?digest}"
SOAK="${SOAK_SECONDS:-600}"

for ring in 0 1 2 3; do
  mapfile -t TENANTS < <(python3 - "$ring" <<'PY'
import sys, pathlib, yaml
ring = int(sys.argv[1])
for f in sorted(pathlib.Path("tenants").glob("*.yaml")):
    if f.name.startswith("_"):
        continue
    d = yaml.safe_load(f.read_text())
    if d["ring"] == ring:
        print(d["tenant"])
PY
)
  [[ ${#TENANTS[@]} -eq 0 ]] && continue
  echo "== ring $ring: ${TENANTS[*]}"
  for t in "${TENANTS[@]}"; do
    scripts/promote.sh "prod-$t" "$DIGEST"
    scripts/gate.sh prod "$t" 20m || { echo "HALT: $t failed in ring $ring. Fleet rollout stopped; remaining rings untouched."; exit 1; }
  done
  echo "ring $ring healthy; soaking ${SOAK}s before next ring"
  sleep "$SOAK"
done
echo "fleet rollout complete"
