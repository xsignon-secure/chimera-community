#!/usr/bin/env bash
# Checks that a container image was signed by Camoy's own release workflow (Sigstore keyless
# signing from GitHub Actions) and prints its verified digest. Exits non-zero if it was not.
#
#   scripts/verify-image.sh ghcr.io/xsignon-secure/chimera:1.5.0
#
# cosign runs from its official image, pinned by digest so a moved tag cannot change it.
# CHIMERA_SIGNER_IDENTITY / CHIMERA_SIGNER_ISSUER override the expected signer (used by CI to test this script).
set -euo pipefail

COSIGN_IMAGE="ghcr.io/sigstore/cosign/cosign:v3.1.3@sha256:9e5c2f2edc34351160407ca3416c61855bdf9403c3c5936e0f0be7fc261611b8"
IDENTITY="${CHIMERA_SIGNER_IDENTITY:-^https://github\.com/(?i:xsignon-secure/(chimera|camoy))/\.github/workflows/release\.yml@refs/heads/main$}"
ISSUER="${CHIMERA_SIGNER_ISSUER:-https://token.actions.githubusercontent.com}"

[ $# -eq 1 ] || { echo "usage: $0 IMAGE" >&2; exit 2; }
IMAGE="$1"

OUT=$(docker run --rm "$COSIGN_IMAGE" verify --output json \
        --certificate-identity-regexp "$IDENTITY" --certificate-oidc-issuer "$ISSUER" "$IMAGE")
DIGEST=$(printf '%s' "$OUT" | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["critical"]["image"]["docker-manifest-digest"])')
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "could not read the verified digest" >&2; exit 1; }
echo "$DIGEST"
