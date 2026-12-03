#!/usr/bin/env bash
# Refuse to promote anything not signed by our CI identity.
set -euo pipefail
REF="${1:?image@digest}"
cosign verify "$REF" \
  --certificate-identity-regexp "https://github.com/${GITHUB_REPOSITORY:-example/repo}/.github/workflows/release.yml@.*" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com >/dev/null
echo "signature OK: $REF"
