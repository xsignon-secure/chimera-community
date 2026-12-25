# Removing Chimera completely

Chimera changes nothing outside its own folder, its Docker containers, volumes, networks and images, and (on a
Linux server set up with the installer) one systemd service and the `chimera-ctl` command. With the default
response action (`blocklist`), blocked attackers are kept in Chimera's own data, not in the host firewall.

**If you turned on the optional `wazuh` or `webhook` response actions**, Chimera also asked other systems to block
addresses. Release open isolations in the dashboard first. Wazuh blocks made with a command that has no timeout
(for example `!firewall-drop`) stay on each agent until removed there (`iptables -D INPUT -s <ip> -j DROP`). Blocks
sent by webhook must be removed in the system that received them.

Before removing, keep a copy of the recorded events if you may need them as evidence:

```bash
sudo chimera-ctl backup chimera-backup.tar.gz      # installer setups
# or: docker compose cp responder:/data ./chimera-data-copy
```

## Docker Compose setup (local package or folder)

Run these in the Chimera folder:

```bash
docker compose down -v --rmi local    # stops and deletes containers, recorded events (volumes), networks, locally built image
docker image rm chimera:2.5.0         # the Chimera image, if it was loaded from the package
docker image rm nginx:1.30.6-alpine   # optional: the web front image, if nothing else uses it
```

Then delete the folder. It holds `.env` with the generated secrets.

Check that nothing is left. Each command should print nothing:

```bash
docker ps -a --filter name=chimera -q
docker volume ls -q | grep chimera
docker network ls --format '{{.Name}}' | grep chimera
```

We ran exactly these steps on a fresh install on 2026-11-21. Containers, volumes, networks and image were all
gone, and so was the folder.

## Linux server set up with install.sh

```bash
sudo chimera-ctl uninstall       # stops the service, deletes containers and recorded events, removes the
                                 # systemd unit and the chimera-ctl command
sudo docker image rm $(sudo docker images -q 'ghcr.io/*/chimera') 2>/dev/null
sudo rm -rf /opt/chimera         # the folder with .env and the code (default location)
```

## Kubernetes (Helm)

```bash
helm uninstall chimera                     # firewall copies, Redis, decoy, service, config
kubectl delete secret chimera-chimera      # only if you want to drop the shared keys too (the chart keeps them)
```

Also remove the gateway plugin (next section), or the gateway will keep asking a Chimera that is gone.

## Gateway plugins (2.1+)

Remove the Chimera lines you added to the gateway: the ext_authz and Lua filters (Envoy, Istio), the `js_content`
location (NGINX), the plugin entry (Kong, APISIX, Tyk, KrakenD), the `http-request lua.chimera` line (HAProxy), the
forwardAuth middleware (Traefik), the Worker route (Cloudflare), the Lambda integration (AWS), or the policy (Azure,
Apigee). Reload the gateway.

**Remove the plugin before stopping Chimera.** While the plugin is still there and Chimera is gone, the gateway
follows the safety rule: reads still work, but risky actions are refused.

## Optional pieces

- Background audit log (2.1+): drop the `chimera_events` table in PostgreSQL and the Chimera index in Elasticsearch
  if you no longer need the record.
- Alert integrations (Slack, Teams, PagerDuty, Jira...): delete the webhook or key you created for Chimera in
  those tools.
- Planted bait (`.mcp.json` files, knowledge-base bait documents, decoy URLs in configs): remove them from where
  they were placed. Once Chimera is gone they point at nothing.
