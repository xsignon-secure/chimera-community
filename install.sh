#!/usr/bin/env bash
# Camoy: one-line installer.
#
#   curl -fsSL https://raw.githubusercontent.com/xsignon-secure/Camoy-community/main/install.sh | sudo bash
#
# Free to use under the Camoy Community Licence (LICENSE). Pro and Enterprise features switch on with
# a licence key from XSignOn (`sudo chimera-ctl licence`).
#
# Works on a fresh Linux server on any cloud or on-prem: Ubuntu, Debian, RHEL, Rocky, Alma,
# Oracle Linux, Amazon Linux, Fedora. Installs Docker if needed, generates fresh secrets,
# starts the decoy + Blue Team responder as a systemd service, and prints how to reach them.
# Re-running it upgrades in place and keeps your configuration.
#
# Optional settings (pass as environment variables, e.g. `curl ... | sudo CHIMERA_PROFILE=full bash`):
#   CHIMERA_PROFILE        aws-prod-root (default) | internal-admin | full
#   CHIMERA_SERVER_NAME    name the decoy announces (default: prod-iam-broker)
#   CHIMERA_PUBLIC_URL     how attackers reach the decoy (default: http://<public IP>:<port>)
#   CHIMERA_PORT           decoy port (default: 8000)
#   CHIMERA_MODE           responder mode: approve (default) | dry_run | auto
#   CHIMERA_ISOLATION_TTL  hours before an isolated address is released automatically (default: 168, 0 = never)
#   CHIMERA_DISCORD_WEBHOOK / CHIMERA_SLACK_WEBHOOK   send alerts and the dashboard link there
#   CHIMERA_NTFY           yes: free phone push alerts via the ntfy app (a secret ntfy.sh topic is generated);
#                          or a full topic URL such as https://ntfy.example.com/my-topic for a self-hosted server
#   CHIMERA_SPLUNK_HEC_URL / CHIMERA_SPLUNK_HEC_TOKEN / CHIMERA_SPLUNK_INDEX
#                          send every event and incident to Splunk (HTTP Event Collector); pair with the
#                          Camoy Honeypot app from integrations/splunk
#   CHIMERA_SENTINEL_TENANT_ID / _CLIENT_ID / _CLIENT_SECRET / _DCE_URL / _DCR_ID
#                          send them to Microsoft Sentinel; the values come from integrations/sentinel
#   CHIMERA_ELASTIC_URL / CHIMERA_ELASTIC_API_KEY   send them to Elasticsearch or OpenSearch
#                          (or CHIMERA_ELASTIC_USERNAME / CHIMERA_ELASTIC_PASSWORD); see integrations/elastic
#   CHIMERA_TEAMS_WEBHOOK  Microsoft Teams Workflows webhook for alerts
#   CHIMERA_PAGERDUTY_KEY  PagerDuty Events API v2 integration key: pages on-call for serious incidents
#   CHIMERA_LOKI_URL (+ CHIMERA_LOKI_USERNAME / CHIMERA_LOKI_PASSWORD)   Grafana Loki or Grafana Cloud Logs
#   CHIMERA_GRAYLOG_GELF_URL   Graylog GELF HTTP input, e.g. http://graylog:12201
#   CHIMERA_DATADOG_API_KEY (+ CHIMERA_DATADOG_SITE, e.g. datadoghq.eu)   Datadog Logs
#   CHIMERA_SUMO_URL       Sumo Logic HTTP source URL
#   CHIMERA_SECOPS_CREDENTIALS / CHIMERA_SECOPS_CUSTOMER_ID (+ CHIMERA_SECOPS_REGION)
#                          Google SecOps: path to the ingestion service-account key file, and your customer id
#   CHIMERA_JIRA_URL / CHIMERA_JIRA_PROJECT / CHIMERA_JIRA_TOKEN (+ CHIMERA_JIRA_EMAIL for Jira Cloud)
#                          one Jira issue per serious incident
#   CHIMERA_OPSGENIE_KEY (+ CHIMERA_OPSGENIE_URL)   Opsgenie / Jira Service Management alerts
#   CHIMERA_TUNNEL         no (default): dashboard only on 127.0.0.1:9000 (reach it over SSH or VPN)
#                          yes: also a public HTTPS dashboard link via a free Cloudflare quick tunnel (anyone
#                          with the link reaches the sign-in page; protected by the dashboard password only)
#   CHIMERA_VERSION        release tag of the download kit to install (default: main, the latest release)
#   CHIMERA_VERIFY         yes (default): refuse to run a Camoy image that is not signed by this project's
#                          release workflow (Sigstore keyless signature, checked with a pinned cosign)
#                          no: skip the check (only for releases older than 1.2.1, which were not signed)
#   CHIMERA_DIR            install directory (default: /opt/chimera)
#   CHIMERA_NONINTERACTIVE 1: never ask questions (cloud-init and scripts never get asked anyway)
#
# After installing, `sudo chimera-ctl setup` connects everything above from a menu instead.
set -Eeuo pipefail

# The public download kit (installer, compose files, docs). Camoy's source code is not in it.
REPO="${CHIMERA_REPO:-xsignon-secure/Camoy-community}"
CH_REF="${CHIMERA_VERSION:-main}"
DIR="${CHIMERA_DIR:-/opt/chimera}"
PORT="${CHIMERA_PORT:-8000}"
TUNNEL="${CHIMERA_TUNNEL:-no}"
VERIFY="${CHIMERA_VERIFY:-yes}"
# Pinned by digest so a re-pointed tag can never change what runs here.
CLOUDFLARED_IMAGE="cloudflare/cloudflared:2026.10.7@sha256:4955524aeaa379e154023d5a027c250f7b35041a2e7e950cf13f144bc9b9c5ba"

LOG=/var/log/chimera-install.log

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }
trap 'die "install failed at line $LINENO (details: $LOG)"' ERR

[ "$(id -u)" -eq 0 ] || die "run as root: curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | sudo bash"
[ "$(uname -s)" = Linux ] || die "Camoy's installer supports Linux servers only"
touch "$LOG" && chmod 600 "$LOG"
exec > >(tee -a "$LOG") 2>&1
case "$PORT" in '' | *[!0-9]*) die "CHIMERA_PORT must be a number" ;; esac
case "$VERIFY" in yes | no) ;; *) die "CHIMERA_VERIFY must be yes or no" ;; esac
case "${CHIMERA_MODE:-dry_run}" in approve | dry_run | auto) ;; *) die "CHIMERA_MODE must be approve, dry_run or auto" ;; esac

# Read the distro in a subshell so /etc/os-release cannot overwrite our variables (it defines VERSION, NAME...).
OS=$(. /etc/os-release 2>/dev/null; echo "${ID:-unknown} ${ID_LIKE:-}")
DISTRO=$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-Linux}")
say "Installing Camoy ($CH_REF) on $DISTRO into $DIR"

pkg_install() {
  if command -v apt-get >/dev/null; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >/dev/null
  elif command -v dnf >/dev/null; then
    dnf install -y -q "$@" >/dev/null
  elif command -v yum >/dev/null; then
    yum install -y -q "$@" >/dev/null
  else
    die "no supported package manager (apt, dnf, yum) found"
  fi
}

# 1. Base tools.
if command -v apt-get >/dev/null; then apt-get update -qq >/dev/null; fi
for tool in curl tar python3; do command -v "$tool" >/dev/null || pkg_install "$tool"; done

# 2. Small servers (1 GB) need swap to pull and start comfortably. Best effort only.
MEM_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
if [ "$MEM_MB" -lt 2000 ] && ! swapon --show 2>/dev/null | grep -q .; then
  if [ ! -f /swapfile ] && fallocate -l 2G /swapfile 2>/dev/null && chmod 600 /swapfile \
     && mkswap /swapfile >/dev/null && swapon /swapfile 2>/dev/null; then
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
    say "Added 2 GB swap (server has ${MEM_MB} MB RAM)"
  else
    warn "could not enable swap; continuing"
  fi
fi

# 3. Docker Engine + Compose v2.
if ! command -v docker >/dev/null; then
  say "Installing Docker"
  case "$OS" in
    *ubuntu*) pkg_install docker.io docker-compose-v2; pkg_install docker-buildx || true ;;
    *) curl -fsSL https://get.docker.com | sh >/dev/null ;;
  esac
fi
systemctl enable --now docker >/dev/null 2>&1 || service docker start >/dev/null 2>&1 || true
if ! docker compose version >/dev/null 2>&1; then
  case "$OS" in
    *ubuntu*) pkg_install docker-compose-v2 ;;
    *debian*) pkg_install docker-compose-plugin || curl -fsSL https://get.docker.com | sh >/dev/null ;;
    *) pkg_install docker-compose-plugin ;;
  esac
fi
docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is not available"
for _ in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
docker info >/dev/null 2>&1 || die "Docker is installed but not running"

# 4. Camoy's download kit (a release tarball: no git needed). Your .env and data are kept on upgrade.
say "Downloading Camoy"
mkdir -p "$DIR"
TMP=$(mktemp -d)
curl -fsSL "https://github.com/$REPO/archive/$CH_REF.tar.gz" | tar -xz -C "$TMP" --strip-components=1
cp -a "$TMP"/. "$DIR"/
rm -rf "$TMP"
cd "$DIR"

# 5. Configuration with fresh random secrets (generated here, never sent anywhere).
gen() { python3 -c "import secrets; print(secrets.token_urlsafe(${1:-24}))"; }
FIRST_INSTALL=no
if [ ! -f .env ]; then
  FIRST_INSTALL=yes
  say "Generating configuration"
  if [ -n "${CHIMERA_PUBLIC_URL:-}" ]; then
    PUBLIC_URL="${CHIMERA_PUBLIC_URL%/}"
  else
    IP=""
    for svc in https://checkip.amazonaws.com https://api.ipify.org https://ifconfig.me; do
      IP=$(curl -fsS -m 5 "$svc" 2>/dev/null | tr -d '[:space:]') && [ -n "$IP" ] && break
    done
    [ -n "$IP" ] || IP=$(hostname -I 2>/dev/null | awk '{print $1}')
    PUBLIC_URL="http://${IP}:${PORT}"
  fi
  umask 077
  cat > .env <<EOF
# Generated by install.sh on $(date -u +%Y-%m-%dT%H:%MZ). See .env.example for every option.
CHIMERA_WEBHOOK_SECRET=$(gen 48)
CHIMERA_SEED=$(gen)
CHIMERA_CANARY_SECRET=$(gen)
CHIMERA_PUBLIC_BASE_URL=${PUBLIC_URL}
CHIMERA_PUBLIC_PORT=${PORT}
CHIMERA_PROFILE=${CHIMERA_PROFILE:-aws-prod-root}
# Decoy disguise: the name and version the fake server shows attackers (not Camoy's own version).
CHIMERA_SERVER_NAME=${CHIMERA_SERVER_NAME:-prod-iam-broker}
CHIMERA_SERVER_VERSION=3.2.1
CHIMERA_ALERT_MIN_SEVERITY=medium
RESPONDER_ADMIN_PASSWORD=$(gen)
RESPONDER_MODE=${CHIMERA_MODE:-dry_run}
RESPONDER_TRIGGER_SEVERITY=high
RESPONDER_ACTIONS=blocklist
RESPONDER_FEED_TOKEN=$(gen)
RESPONDER_ISOLATION_TTL_HOURS=${CHIMERA_ISOLATION_TTL:-168}
RESPONDER_PUBLIC_URL=http://127.0.0.1:9000
EOF
  [ -n "${CHIMERA_DISCORD_WEBHOOK:-}" ] && echo "RESPONDER_DISCORD_WEBHOOK_URL=${CHIMERA_DISCORD_WEBHOOK}" >> .env
  [ -n "${CHIMERA_SLACK_WEBHOOK:-}" ] && echo "RESPONDER_SLACK_WEBHOOK_URL=${CHIMERA_SLACK_WEBHOOK}" >> .env
  umask 022
else
  say "Keeping existing configuration ($DIR/.env)"
fi
# Settings added in later releases; existing installs gain them on update.
grep -q '^RESPONDER_METRICS_TOKEN=' .env || echo "RESPONDER_METRICS_TOKEN=$(gen)" >> .env
if [ -n "${CHIMERA_NTFY:-}" ] && ! grep -q '^RESPONDER_NTFY_URL=' .env; then
  case "$CHIMERA_NTFY" in
    http://*|https://*) NTFY_URL="$CHIMERA_NTFY" ;;
    *) NTFY_URL="https://ntfy.sh/chimera-$(python3 -c 'import secrets; print(secrets.token_hex(12))')" ;;
  esac
  echo "RESPONDER_NTFY_URL=${NTFY_URL}" >> .env
fi
# SIEM forwarding. Values passed on the command line replace earlier ones, so rerunning the
# installer is how you add or rotate them.
set_env() {
  [ -n "$2" ] || return 0
  case "$2" in *[[:space:]]*) die "$1 must not contain spaces" ;; esac
  (umask 077; { grep -v "^$1=" .env || true; echo "$1=$2"; } > .env.tmp) && mv .env.tmp .env
}
set_env RESPONDER_SPLUNK_HEC_URL "${CHIMERA_SPLUNK_HEC_URL:-}"
set_env RESPONDER_SPLUNK_HEC_TOKEN "${CHIMERA_SPLUNK_HEC_TOKEN:-}"
set_env RESPONDER_SPLUNK_INDEX "${CHIMERA_SPLUNK_INDEX:-}"
set_env RESPONDER_SPLUNK_VERIFY_TLS "${CHIMERA_SPLUNK_VERIFY_TLS:-}"
set_env RESPONDER_SENTINEL_TENANT_ID "${CHIMERA_SENTINEL_TENANT_ID:-}"
set_env RESPONDER_SENTINEL_CLIENT_ID "${CHIMERA_SENTINEL_CLIENT_ID:-}"
set_env RESPONDER_SENTINEL_CLIENT_SECRET "${CHIMERA_SENTINEL_CLIENT_SECRET:-}"
set_env RESPONDER_SENTINEL_DCE_URL "${CHIMERA_SENTINEL_DCE_URL:-}"
set_env RESPONDER_SENTINEL_DCR_ID "${CHIMERA_SENTINEL_DCR_ID:-}"
set_env RESPONDER_ELASTIC_URL "${CHIMERA_ELASTIC_URL:-}"
set_env RESPONDER_ELASTIC_API_KEY "${CHIMERA_ELASTIC_API_KEY:-}"
set_env RESPONDER_ELASTIC_USERNAME "${CHIMERA_ELASTIC_USERNAME:-}"
set_env RESPONDER_ELASTIC_PASSWORD "${CHIMERA_ELASTIC_PASSWORD:-}"
set_env RESPONDER_ELASTIC_VERIFY_TLS "${CHIMERA_ELASTIC_VERIFY_TLS:-}"
set_env RESPONDER_TEAMS_WEBHOOK_URL "${CHIMERA_TEAMS_WEBHOOK:-}"
set_env RESPONDER_PAGERDUTY_ROUTING_KEY "${CHIMERA_PAGERDUTY_KEY:-}"
set_env RESPONDER_LOKI_URL "${CHIMERA_LOKI_URL:-}"
set_env RESPONDER_LOKI_USERNAME "${CHIMERA_LOKI_USERNAME:-}"
set_env RESPONDER_LOKI_PASSWORD "${CHIMERA_LOKI_PASSWORD:-}"
set_env RESPONDER_GRAYLOG_GELF_URL "${CHIMERA_GRAYLOG_GELF_URL:-}"
set_env RESPONDER_DATADOG_API_KEY "${CHIMERA_DATADOG_API_KEY:-}"
set_env RESPONDER_DATADOG_SITE "${CHIMERA_DATADOG_SITE:-}"
set_env RESPONDER_SUMO_URL "${CHIMERA_SUMO_URL:-}"
if [ -n "${CHIMERA_SECOPS_CREDENTIALS:-}" ]; then
  [ -r "$CHIMERA_SECOPS_CREDENTIALS" ] || die "cannot read CHIMERA_SECOPS_CREDENTIALS ($CHIMERA_SECOPS_CREDENTIALS)"
  set_env RESPONDER_SECOPS_CREDENTIALS_B64 "$(base64 -w0 < "$CHIMERA_SECOPS_CREDENTIALS")"
fi
set_env RESPONDER_SECOPS_CUSTOMER_ID "${CHIMERA_SECOPS_CUSTOMER_ID:-}"
set_env RESPONDER_SECOPS_REGION "${CHIMERA_SECOPS_REGION:-}"
set_env RESPONDER_JIRA_URL "${CHIMERA_JIRA_URL:-}"
set_env RESPONDER_JIRA_EMAIL "${CHIMERA_JIRA_EMAIL:-}"
set_env RESPONDER_JIRA_API_TOKEN "${CHIMERA_JIRA_TOKEN:-}"
set_env RESPONDER_JIRA_PROJECT "${CHIMERA_JIRA_PROJECT:-}"
set_env RESPONDER_OPSGENIE_API_KEY "${CHIMERA_OPSGENIE_KEY:-}"
set_env RESPONDER_OPSGENIE_URL "${CHIMERA_OPSGENIE_URL:-}"
chmod 600 .env

# 6. Optional public HTTPS link to the dashboard (off unless CHIMERA_TUNNEL=yes). The decoy never sees this tunnel.
if [ "$TUNNEL" = yes ]; then
  cat > docker-compose.override.yml <<'EOF'
services:
  tunnel:
    image: __CLOUDFLARED_IMAGE__
    command: ["tunnel", "--no-autoupdate", "--url", "http://responder:9000"]
    networks: [soc]
    restart: unless-stopped
    depends_on: [responder]
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
EOF
  sed -i "s|__CLOUDFLARED_IMAGE__|${CLOUDFLARED_IMAGE}|" docker-compose.override.yml
else
  rm -f docker-compose.override.yml
fi

# 7. Open the decoy port in the host firewall (cloud firewalls are separate: see the summary).
if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
  ufw allow "${PORT}/tcp" >/dev/null
elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
  firewall-cmd -q --permanent --add-port="${PORT}/tcp" && firewall-cmd -q --reload
elif command -v iptables >/dev/null && iptables -S INPUT 2>/dev/null | grep -qE -- '-j (REJECT|DROP)'; then
  # e.g. Oracle Cloud images, which reject everything but SSH.
  iptables -C INPUT -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$PORT" -j ACCEPT
  if command -v netfilter-persistent >/dev/null; then netfilter-persistent save >/dev/null 2>&1 || true
  elif command -v apt-get >/dev/null; then
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections
    pkg_install iptables-persistent && netfilter-persistent save >/dev/null 2>&1 || true
  fi
fi

# 8. Images: pull the published release and check its signature, or build from source if it is not published.
say "Fetching container images (first run takes a few minutes)"
# The image this version ships with. Any digest pinned in .env by an earlier run is ignored here and
# replaced only once the new image is verified, so a failed upgrade leaves the running install untouched.
IMG="${CHIMERA_IMAGE:-$(grep -oE 'ghcr\.io/[a-z0-9._/-]+/chimera(-community)?:[A-Za-z0-9._-]+' docker-compose.yml | head -1)}"
export CHIMERA_IMAGE="$IMG"
if docker compose pull -q 2>/dev/null; then
  if [ "$VERIFY" = yes ]; then
    say "Verifying the signature of $IMG"
    [ -x scripts/verify-image.sh ] || die "this Camoy version predates signed releases (1.2.1). Install 1.2.1 or later, or set CHIMERA_VERIFY=no."
    DIGEST=$(scripts/verify-image.sh "$IMG" 2>>"$LOG") \
      || die "$IMG is not signed by the Camoy release workflow, so it was not started. Releases before 1.2.1 are unsigned: install 1.2.1 or later, or set CHIMERA_VERIFY=no to skip this check."
    # Run exactly the bytes that were verified, even if the tag is moved later.
    REPO_IMG="${IMG%@*}"; REPO_IMG="${REPO_IMG%:*}"
    sed -i '/^CHIMERA_IMAGE=/d' .env
    echo "CHIMERA_IMAGE=${REPO_IMG}@${DIGEST}" >> .env
    export CHIMERA_IMAGE="${REPO_IMG}@${DIGEST}"
    docker compose pull -q
    say "Signature verified: ${REPO_IMG}@${DIGEST}"
  else
    warn "CHIMERA_VERIFY=no: running $IMG without checking its signature"
    sed -i '/^CHIMERA_IMAGE=/d' .env
  fi
elif [ ! -f Dockerfile ]; then
  die "could not download $IMG. Check this server can reach ghcr.io, then run the installer again."
else
  warn "published image not available; building from source instead"
  sed -i '/^CHIMERA_IMAGE=/d' .env
  export CHIMERA_IMAGE="chimera:local"
  docker compose pull -q ingress
  docker compose build -q honeypot
  echo "CHIMERA_IMAGE=${CHIMERA_IMAGE}" >> .env
fi

# 9. Start on every boot, and write ACCESS.txt (+ notify) once the dashboard link is known.
cat > "$DIR/announce.sh" <<'EOF'
#!/bin/bash
# Started by chimera.service. Brings the stack up and records how to reach the dashboard.
set -u
cd "$(dirname "$0")"
docker compose up -d --remove-orphans
URL=""
if [ -f docker-compose.override.yml ]; then
  for _ in $(seq 1 36); do
    # Quick-tunnel names are hyphenated words; this skips api.trycloudflare.com in error lines.
    URL="$(docker compose logs tunnel 2>/dev/null | grep -oE 'https://[a-z0-9]+(-[a-z0-9]+)+\.trycloudflare\.com' | tail -1)"
    [ -n "$URL" ] && break
    sleep 5
  done
fi
if [ -n "$URL" ]; then
  if ! grep -q "^RESPONDER_PUBLIC_URL=${URL}$" .env; then
    sed -i "s|^RESPONDER_PUBLIC_URL=.*|RESPONDER_PUBLIC_URL=${URL}|" .env
    docker compose up -d responder
  fi
else
  URL="ssh -L 9000:127.0.0.1:9000 <user>@<this server>, then open http://127.0.0.1:9000"
fi
PW="$(grep '^RESPONDER_ADMIN_PASSWORD=' .env | cut -d= -f2-)"
DECOY="$(grep '^CHIMERA_PUBLIC_BASE_URL=' .env | cut -d= -f2-)/mcp"
umask 077
printf 'Dashboard: %s\nUser:      admin\nPassword:  %s\nDecoy MCP: %s\n' "$URL" "$PW" "$DECOY" > ACCESS.txt
NTFY="$(grep '^RESPONDER_NTFY_URL=' .env | cut -d= -f2-)"
[ -n "$NTFY" ] && printf 'Phone alerts: install the ntfy app and subscribe to %s (keep it secret)\n' "$NTFY" >> ACCESS.txt
MT="$(grep '^RESPONDER_METRICS_TOKEN=' .env | cut -d= -f2-)"
[ -n "$MT" ] && printf 'Metrics: http://127.0.0.1:9000/metrics with header "Authorization: Bearer %s"\n' "$MT" >> ACCESS.txt
for KEY in RESPONDER_DISCORD_WEBHOOK_URL RESPONDER_SLACK_WEBHOOK_URL; do
  HOOK="$(grep "^${KEY}=" .env | cut -d= -f2-)"
  [ -n "$HOOK" ] || continue
  MSG="Camoy is running on $(hostname). Dashboard: ${URL} (user admin). Decoy MCP endpoint: ${DECOY}. The password is in ACCESS.txt on the server."
  python3 - "$KEY" "$HOOK" "$MSG" <<'PY' || true
import json, sys, urllib.request
key, hook, msg = sys.argv[1:]
body = {"content": msg, "allowed_mentions": {"parse": []}} if "DISCORD" in key else {"text": msg}
req = urllib.request.Request(hook, data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "User-Agent": "chimera-installer"})
urllib.request.urlopen(req, timeout=15)
PY
done
EOF
chmod 700 "$DIR/announce.sh"

cat > /etc/systemd/system/chimera.service <<EOF
[Unit]
Description=Camoy MCP honeypot
After=docker.service network-online.target
Requires=docker.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=$DIR
ExecStart=$DIR/announce.sh
ExecStop=/bin/sh -c 'docker compose down'
TimeoutStartSec=900

[Install]
WantedBy=multi-user.target
EOF

# 10. chimera-ctl: setup menu, health check, demo and day-to-day control.
CTL="$DIR/scripts/chimera-ctl"
if [ ! -f "$CTL" ]; then  # versions before 1.5.0 did not ship it
  mkdir -p "$DIR/scripts"
  curl -fsSL "https://raw.githubusercontent.com/$REPO/main/scripts/chimera-ctl" -o "$CTL"
fi
sed "s|__CHIMERA_DIR__|$DIR|" "$CTL" > /usr/local/bin/chimera-ctl
chmod 755 /usr/local/bin/chimera-ctl

systemctl daemon-reload
systemctl enable chimera.service >/dev/null 2>&1
say "Starting Camoy"
systemctl restart chimera.service

# 11. Health check and summary.
ok=0
for _ in $(seq 1 30); do
  if curl -fsS -m 3 -o /dev/null "http://127.0.0.1:${PORT}/healthz" 2>/dev/null \
     || curl -sS -m 3 -o /dev/null -w '%{http_code}' -X POST "http://127.0.0.1:${PORT}/mcp" 2>/dev/null | grep -qE '^[2-4]'; then
    ok=1; break
  fi
  sleep 2
done
[ "$ok" = 1 ] || warn "decoy did not answer on port $PORT yet; check: chimera-ctl status"

trap - ERR
DECOY="$(grep '^CHIMERA_PUBLIC_BASE_URL=' .env | cut -d= -f2-)/mcp"
cat <<EOF

  Camoy is running.

  Decoy MCP endpoint   ${DECOY}
  Blue Team dashboard  see: sudo chimera-ctl access   (user admin)
  Connect your tools   sudo chimera-ctl setup           (Slack, Teams, phone, Splunk, Sentinel, Jira...)
  See it work          sudo chimera-ctl demo            (a harmless simulated attack)
  Check health         sudo chimera-ctl doctor
  Plant the bait       sudo chimera-ctl bait            (prints a ready .mcp.json)
  Everything else      chimera-ctl help

  Cloud firewall: allow inbound TCP ${PORT} to this server (AWS security group,
  Azure NSG, GCP firewall rule, Oracle security list). Keep 9000 closed.

EOF

# 12. First install from a terminal: offer the guided setup and the demo right away.
# Skipped for upgrades, cloud-init and other unattended runs (or CHIMERA_NONINTERACTIVE=1).
if [ "$FIRST_INSTALL" = yes ] && [ -z "${CHIMERA_NONINTERACTIVE:-}" ] && { : </dev/tty; } 2>/dev/null; then
  read -rp "Connect alerts and your security tools now? [Y/n] " a </dev/tty || a=n
  case "$a" in n | N | no) ;; *) /usr/local/bin/chimera-ctl setup || true ;; esac
  read -rp "Run a harmless demo attack to see Camoy work end to end? [Y/n] " a </dev/tty || a=n
  case "$a" in n | N | no) ;; *) /usr/local/bin/chimera-ctl demo -y || true ;; esac
fi
