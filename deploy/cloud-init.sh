#!/bin/bash
# Project Chimera: paste this whole file as "user data" when you create a Linux server, and
# Chimera installs itself on first boot. Nothing else to run.
#
#   AWS EC2        Advanced details > User data
#   Azure          Advanced > Custom data
#   Google Cloud   Management > Automation > Startup script
#   DigitalOcean   Advanced options > Add initialization scripts (user data)
#   Hetzner        Cloud config;  Linode/Akamai: Add user data;  Vultr: Cloud-init user data
#   Oracle Cloud   Show advanced options > Management > Cloud-init script
#
# Any Ubuntu, Debian, RHEL/Rocky/Alma, Amazon Linux or Fedora image works; 1 GB RAM is enough.
# Then allow inbound TCP 8000 in the cloud firewall (keep 9000 closed).
#
# Optional: fill in where the dashboard link should be sent once the server is up.
# The password is never sent; it stays on the server (sudo chimera-ctl access).
SLACK_WEBHOOK=""      # https://hooks.slack.com/services/...
DISCORD_WEBHOOK=""    # https://discord.com/api/webhooks/...
TEAMS_WEBHOOK=""      # Teams "Post to a channel when a webhook request is received" URL
PHONE_ALERTS="yes"    # free push alerts via the ntfy app; the topic is in ACCESS.txt on the server

set -euo pipefail
export CHIMERA_NONINTERACTIVE=1
[ -n "$SLACK_WEBHOOK" ] && export CHIMERA_SLACK_WEBHOOK="$SLACK_WEBHOOK"
[ -n "$DISCORD_WEBHOOK" ] && export CHIMERA_DISCORD_WEBHOOK="$DISCORD_WEBHOOK"
[ -n "$TEAMS_WEBHOOK" ] && export CHIMERA_TEAMS_WEBHOOK="$TEAMS_WEBHOOK"
[ "$PHONE_ALERTS" = yes ] && export CHIMERA_NTFY=yes
for i in 1 2 3 4 5 6; do
  # First boot can start before the network is fully up.
  curl -fsSL https://raw.githubusercontent.com/xsignon-secure/chimera-community/main/install.sh -o /root/chimera-install.sh && break
  sleep $((i * 10))
done
bash /root/chimera-install.sh
