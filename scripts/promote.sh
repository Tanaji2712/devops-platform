#!/usr/bin/env bash
# Promote an already-built digest to an environment by editing that env's values file (GitOps: Argo CD pulls it).
# Usage: scripts/promote.sh <env> <sha256:digest>
set -euo pipefail
ENV="${1:?env}"; DIGEST="${2:?digest}"
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "refusing non-digest reference: $DIGEST"; exit 2; }
FILE="deploy/envs/${ENV}.yaml"
mkdir -p deploy/envs
[[ -f "$FILE" ]] || printf 'image:\n  digest: ""\n' > "$FILE"
sed -i -E "s|^(  digest:).*|\1 \"${DIGEST}\"|" "$FILE"
git add "$FILE"
git commit -m "promote ${ENV}: ${DIGEST}" || echo "no change"
