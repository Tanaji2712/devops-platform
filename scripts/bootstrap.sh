#!/usr/bin/env bash
# Empty account -> running platform, no console steps.
# Usage: scripts/bootstrap.sh kind            (runs locally; this is what produced the evidence)
#        scripts/bootstrap.sh aws <tenant> <region>   (NOT RUN: written, not executed against a real account)
set -euo pipefail

TARGET="${1:?kind|aws}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

case "$TARGET" in
  kind)
    terraform -chdir="$ROOT/infra/providers/kind" init -input=false
    terraform -chdir="$ROOT/infra/providers/kind" apply -auto-approve
    KUBECONFIG_PATH="$(terraform -chdir="$ROOT/infra/providers/kind" output -raw kubeconfig_path)"
    ;;
  aws)
    TENANT="${2:?tenant}"; REGION="${3:?region}"
    STATE_BUCKET="platform-tfstate-${TENANT}-${REGION}"
    # 1. Remote state bootstrap (the only imperative step; idempotent). Versioned + encrypted, locking via S3 lockfile.
    aws s3api head-bucket --bucket "$STATE_BUCKET" 2>/dev/null || {
      aws s3api create-bucket --bucket "$STATE_BUCKET" --region "$REGION" \
        --create-bucket-configuration LocationConstraint="$REGION"
      aws s3api put-bucket-versioning --bucket "$STATE_BUCKET" --versioning-configuration Status=Enabled
      aws s3api put-bucket-encryption --bucket "$STATE_BUCKET" \
        --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms"}}]}'
    }
    terraform -chdir="$ROOT/infra/providers/aws" init -input=false \
      -backend-config="bucket=$STATE_BUCKET" -backend-config="key=${TENANT}/provider.tfstate" \
      -backend-config="region=$REGION" -backend-config="use_lockfile=true"
    terraform -chdir="$ROOT/infra/providers/aws" apply -auto-approve \
      -var "tenant=$TENANT" -var "region=$REGION" -var "env=prod"
    aws eks update-kubeconfig --name "${TENANT}-prod" --region "$REGION" --kubeconfig /tmp/kubeconfig-"$TENANT"
    KUBECONFIG_PATH="/tmp/kubeconfig-$TENANT"
    ;;
  *) echo "unknown target $TARGET"; exit 2 ;;
esac

# Platform layer is identical for every target.
terraform -chdir="$ROOT/infra/platform" init -input=false
terraform -chdir="$ROOT/infra/platform" apply -auto-approve -var "kubeconfig_path=$KUBECONFIG_PATH"
echo "platform up. kubeconfig: $KUBECONFIG_PATH"
