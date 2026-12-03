#!/usr/bin/env bash
# Wait for the Argo Rollout to finish; if the analysis fails the rollout is Degraded/Aborted -> non-zero exit.
# Usage: scripts/gate.sh <env> [tenant] [timeout]
set -euo pipefail
ENV="${1:?env}"; TENANT="${2:-shared}"; TIMEOUT="${3:-15m}"
kubectl argo rollouts status "${TENANT}-api" -n "${ENV}" --timeout "$TIMEOUT"
