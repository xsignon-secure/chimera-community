#!/bin/bash
# Camoy: one-line installer for macOS (Apple silicon or Intel). Needs Docker Desktop running.
#
#   curl -fsSL https://raw.githubusercontent.com/xsignon-secure/Camoy-community/main/install-mac.sh | bash
#
# Free to use under the Camoy Community Licence (LICENSE). Downloads the public download kit into ~/Chimera,
# creates fresh secrets on this Mac (never sent anywhere), checks that the Camoy image was signed by XSignOn's
# release workflow, and starts the decoy and the Blue Team dashboard. Running it again upgrades in place and keeps
# your settings and recorded events. No sudo needed. Written for the bash 3.2 that ships with macOS.
#
# Optional settings, e.g.  curl ... | CHIMERA_PORT=8100 bash
#   CHIMERA_DIR      install folder (default: ~/Chimera)
#   CHIMERA_PORT     decoy port on this Mac (default: 8000); the dashboard is on 127.0.0.1:9000
#   CHIMERA_PROFILE  aws-prod-root (default) | internal-admin | full
#   CHIMERA_VERSION  kit release to install (default: main, the latest release)
#   CHIMERA_VERIFY   yes (default) | no: skip the image signature check
set -euo pipefail

REPO="${CHIMERA_REPO:-xsignon-secure/Camoy-community}"
REF="${CHIMERA_VERSION:-main}"
DIR="${CHIMERA_DIR:-$HOME/Chimera}"
VERIFY="${CHIMERA_VERIFY:-yes}"
COSIGN="ghcr.io/sigstore/cosign/cosign:v3.1.3@sha256:9e5c2f2edc34351160407ca3416c61855bdf9403c3c5936e0f0be7fc261611b8"
SIGNER='^https://github\.com/(?i:xsignon-secure/(chimera|camoy))/\.github/workflows/release\.yml@refs/heads/main$'

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }
secret() { head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9_-' | cut -c "1-${1:-32}"; }
env_get() { grep -E "^$1=" "$DIR/.env" 2>/dev/null | head -1 | cut -d= -f2- || true; }
env_set() {  # replace or add NAME=VALUE without sed -i (BSD and GNU sed differ)
  local tmp; tmp="$(mktemp)"
  grep -vE "^$1=" "$DIR/.env" >"$tmp" || true
  echo "$1=$2" >>"$tmp"
  cat "$tmp" >"$DIR/.env" && rm -f "$tmp"
}

# 1. Docker Desktop
command -v docker >/dev/null 2>&1 \
  || die "Docker is not installed. Install Docker Desktop from https://www.docker.com/products/docker-desktop/, start it, then run this again."
if ! docker info >/dev/null 2>&1; then
  if [ "$(uname -s)" = Darwin ] && [ -d /Applications/Docker.app ]; then
    say "Starting Docker Desktop"
    open -a Docker || true
    for _ in $(seq 1 60); do docker info >/dev/null 2>&1 && break; sleep 3; done
  fi
  docker info >/dev/null 2>&1 || die "Docker is not running. Start Docker Desktop, wait until it says it is running, then run this again."
fi
docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is missing. Update Docker Desktop, then run this again."

# 2. The download kit (no git needed). .env and recorded events are kept on upgrade.
say "Downloading Camoy ($REF) into $DIR"
mkdir -p "$DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
curl -fsSL "https://github.com/$REPO/archive/$REF.tar.gz" | tar -xz -C "$TMP" --strip-components=1 \
  || die "Could not download the Camoy kit from github.com. Check your internet connection, then run this again."
cp -R "$TMP"/. "$DIR"/
cd "$DIR"
VERSION="$(head -1 VERSION 2>/dev/null || echo "")"

# 3. Settings with fresh random secrets (first install only).
PORT="${CHIMERA_PORT:-8000}"
if [ ! -f .env ]; then
  TAKEN="$(docker network ls -q | xargs docker network inspect --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' 2>/dev/null || true)"
  PREFIX=""
  for p in 172.30 10.231 10.232 10.233; do
    case " $TAKEN " in *" $p."*) ;; *) PREFIX="$p"; break ;; esac
  done
  [ -n "$PREFIX" ] || die "No free Docker network range for Camoy was found."
  umask 077
  cat >.env <<EOF
# Created by install-mac.sh on $(date -u +%Y-%m-%dT%H:%MZ). See .env.example for every option.
CHIMERA_NET_PREFIX=$PREFIX
CHIMERA_WEBHOOK_SECRET=$(secret 64)
CHIMERA_SEED=$(secret)
CHIMERA_CANARY_SECRET=$(secret)
CHIMERA_PUBLIC_BASE_URL=http://127.0.0.1:$PORT
CHIMERA_PUBLIC_PORT=$PORT
CHIMERA_LISTEN=127.0.0.1
CHIMERA_PROFILE=${CHIMERA_PROFILE:-aws-prod-root}
# Decoy disguise: the name and version the fake server shows attackers (not Camoy's own version).
CHIMERA_SERVER_NAME=prod-iam-broker
CHIMERA_SERVER_VERSION=3.2.1
CHIMERA_ALERT_MIN_SEVERITY=medium
RESPONDER_ADMIN_PASSWORD=$(secret)
RESPONDER_MODE=approve
RESPONDER_TRIGGER_SEVERITY=high
RESPONDER_ACTIONS=blocklist
RESPONDER_FEED_TOKEN=$(secret)
RESPONDER_METRICS_TOKEN=$(secret)
RESPONDER_ISOLATION_TTL_HOURS=168
RESPONDER_PUBLIC_URL=http://127.0.0.1:9000
EOF
  umask 022
  say "Created .env with fresh secrets"
fi

# 4. The image this kit ships with: pull it and check its signature before anything runs.
IMG="${CHIMERA_IMAGE:-$(grep -oE 'ghcr\.io/[a-z0-9._/-]+/chimera(-community)?:[A-Za-z0-9._-]+' docker-compose.yml | head -1)}"
say "Fetching $IMG (first run takes a few minutes)"
if ! docker pull -q "$IMG" >/dev/null; then
  docker image inspect "$IMG" >/dev/null 2>&1 \
    || die "Could not download $IMG. Check this Mac can reach ghcr.io, then run this again."
  warn "Could not reach ghcr.io; using the copy of $IMG already on this Mac"
fi
REPO_IMG="${IMG%@*}"; REPO_IMG="${REPO_IMG%:*}"
if [ "$VERIFY" = yes ]; then
  say "Verifying the signature of $IMG"
  OUT="$(docker run --rm "$COSIGN" verify --output json --certificate-identity-regexp "$SIGNER" \
          --certificate-oidc-issuer https://token.actions.githubusercontent.com "$IMG" 2>/dev/null)" \
    || die "$IMG is not signed by Camoy's release workflow, so it was not started. Set CHIMERA_VERIFY=no only if you trust it anyway."
  DIGEST="$(printf '%s' "$OUT" | grep -oE '"docker-manifest-digest":"sha256:[0-9a-f]{64}"' | head -1 | grep -oE 'sha256:[0-9a-f]{64}' || true)"
  [ -n "$DIGEST" ] || die "Could not read the verified image digest."
  env_set CHIMERA_IMAGE "$REPO_IMG@$DIGEST"
  say "Signature verified: $REPO_IMG@$DIGEST"
else
  warn "CHIMERA_VERIFY=no: running $IMG without checking its signature"
  env_set CHIMERA_IMAGE "$IMG"
fi

# 5. Start (Docker Desktop restarts the containers when it starts).
say "Starting Camoy"
docker compose -p chimera up -d --remove-orphans --no-build \
  || die "Camoy did not start. If the error mentions 'Pool overlaps', set CHIMERA_NET_PREFIX in $DIR/.env to another value such as 10.240 and run this again."
OK=no
for _ in $(seq 1 60); do
  if [ "$(docker compose -p chimera ps --format '{{.Service}} {{.Health}}' | grep -cE '^(honeypot|responder) healthy$')" -ge 2 ]; then
    OK=yes; break
  fi
  sleep 2
done
[ "$OK" = yes ] || warn "Camoy is still starting; check with: cd $DIR && docker compose -p chimera ps"

PORT="$(env_get CHIMERA_PUBLIC_PORT)"
PW="$(env_get RESPONDER_ADMIN_PASSWORD)"
umask 077
printf 'Camoy %s\nDecoy MCP endpoint: http://127.0.0.1:%s/mcp\nDashboard:          http://127.0.0.1:9000   user: admin   password: %s\n' \
  "$VERSION" "$PORT" "$PW" >ACCESS.txt
if [ "$OK" = yes ]; then STATE="is running"; else STATE="is installed and still starting (give it a minute)"; fi
cat <<EOF

  Camoy $VERSION $STATE.

  Decoy MCP endpoint  http://127.0.0.1:$PORT/mcp
  Dashboard           http://127.0.0.1:9000   user: admin   password: $PW
  See it work         docker run --rm --network chimera_edge $(env_get CHIMERA_IMAGE) demo --url http://$(env_get CHIMERA_NET_PREFIX).0.2:8080/mcp
  Settings            $DIR/.env   (then run this installer again)
  Remove it           bash "$DIR/uninstall-mac.sh"

  The decoy listens on this Mac only. To let other machines reach it, set CHIMERA_LISTEN=0.0.0.0 and
  CHIMERA_PUBLIC_BASE_URL to this Mac's address in .env, then run the installer again.
EOF
