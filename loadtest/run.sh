#!/usr/bin/env bash
# Usage: loadtest/run.sh <env> <smoke|full>
set -euo pipefail
ENV="${1:?env}"; MODE="${2:-smoke}"
BASE_URL="${BASE_URL:-http://localhost:8080}"
if [[ "$MODE" == "smoke" ]]; then
  k6 run -e BASE_URL="$BASE_URL" --stage 30s:150,30s:400,30s:150 --no-usage-report loadtest/k6-15x.js
else
  k6 run -e BASE_URL="$BASE_URL" loadtest/k6-15x.js | tee "docs/evidence/15x-$(date +%Y%m%d-%H%M).log"
fi
