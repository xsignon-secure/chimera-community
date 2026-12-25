# Deployment guide

Everything below is free. You need a Linux host (a small VM, 1 vCPU and 1 GB RAM, is plenty), Docker with Compose v2, and optionally a free canarytokens.org account and a Slack or Discord channel.

Use an authenticated checkout or the offline package from XSignOn. See the [offline build instructions](../README.md#build-the-offline-package) if registry or repository access is restricted.

## Releasing (maintainers)

Merge the reviewed release into `main`, then run the release workflow by hand (Actions > release > Run workflow) with the `MAJOR.MINOR.PATCH` version from `pyproject.toml`, without a "v". It builds the versioned image for amd64 and arm64 into this private repository's registry, smoke-tests it, and creates a private GitHub Release tagged with the version. Tick `public_signature` only if the image should also be signed in the public Sigstore log, which the installer's signature check needs. Confirm registry access for pilot hosts or distribute the offline package through your existing release channel.

## 1. Configure

```bash
cp .env.example .env
python3 -c "import secrets; [print(n + '=' + secrets.token_hex(32)) for n in ('CHIMERA_WEBHOOK_SECRET','CHIMERA_SEED','CHIMERA_CANARY_SECRET')]"
```

Paste the three generated lines into `.env`, then set:

* `RESPONDER_ADMIN_PASSWORD`: the dashboard login (user `admin`).
* `CHIMERA_PUBLIC_BASE_URL`: the URL attackers use to reach the decoy, e.g. `http://mcp-aws-prod.corp.example:8000`. URL canaries are built from it.
* `CHIMERA_PROFILE`: `aws-prod-root`, `internal-admin` or `full`.
* `CHIMERA_SERVER_NAME` (recommended): a name that fits your company, e.g. `acme-prod-iam-broker`. A unique name means attackers cannot recognise your decoy from a public list.
* `RESPONDER_PROTECTED_NETWORKS`: gateways, DNS, domain controllers, jump hosts, the SIEM, and any NAT egress addresses.

## 2. Synthetic canaries

The isolated pilot generates canaries from the configured seed, server profile and public base URL. Exercise those canaries with a throwaway client and verify the resulting signed event reaches the responder. Keep external credential files and customer data out of the decoy volume.

## 3. Start

```bash
docker compose up -d --build
docker compose ps        # honeypot and responder should be "healthy"
```

Behind a TLS-inspecting corporate proxy, build with its CA: `docker build --secret id=ca,src=/path/ca.pem -t chimera:1.0.0 .`

## 4. Make it discoverable (the bait)

A honeypot only works if attackers find it. Make it findable the way a real internal server would be:

* Register it in your internal MCP registry or gateway under its profile name.
* Add a `.mcp.json` or `claude_desktop_config.json` entry pointing at it in a repo, wiki page or shared drive an intruder would browse. The file is itself a breadcrumb. Generate it with `docker compose exec honeypot chimera bait > .mcp.json` (`--format cursor` or `--format vscode` for other clients).
* Create a DNS name such as `mcp-aws-prod.corp.example`.
* Keep it out of the configs of legitimate agents and users.

## 5. Choose a containment backend

| Goal | Setting |
|---|---|
| Firewall blocks the attacker | `RESPONDER_ACTIONS=blocklist` and `RESPONDER_FEED_TOKEN`. Point your firewall's URL alias or external feed at `http://<responder>:9000/feeds/blocklist.txt?token=…`. |
| EDR host isolation or NAC quarantine | `RESPONDER_ACTIONS=webhook` plus `RESPONDER_ACTION_WEBHOOK_URL` pointing at Shuffle, n8n or Tines. Payload: `{"action":"isolate","target_ip":…,"incident_id":…,"context":{…}}`, signed with `X-Chimera-Signature`. |
| Wazuh | `RESPONDER_ACTIONS=wazuh` and `RESPONDER_WAZUH_*`. See [Wazuh](#wazuh) below. |

Start with `RESPONDER_MODE=dry_run` to observe detections with containment disabled. Dry-run still permits release of previously applied blocks. Test approval, containment and release on a disposable enforcement target before considering live containment.

### Wazuh

Tested against a real Wazuh 4.14.10 manager and agent: an approved incident put `DROP` rules for the attacker's IP into the agent's `INPUT` and `FORWARD` chains within seconds, and Wazuh removed them by itself when the timeout ended.

1. On the Wazuh manager, add a timed response to `/var/ossec/etc/ossec.conf` and restart the manager. The `rules_id` is a placeholder so Wazuh never fires it by itself; Chimera triggers it through the API.

   ```xml
   <ossec_config>
     <active-response>
       <disabled>no</disabled>
       <command>firewall-drop</command>
       <location>local</location>
       <rules_id>100900</rules_id>
       <timeout>3600</timeout>
     </active-response>
   </ossec_config>
   ```

2. Set in `.env`:

   ```
   RESPONDER_ACTIONS=blocklist,wazuh
   RESPONDER_WAZUH_URL=https://wazuh-manager.corp.example:55000
   RESPONDER_WAZUH_USER=<API user with active-response:command permission>
   RESPONDER_WAZUH_PASSWORD=...
   RESPONDER_WAZUH_COMMAND=firewall-drop3600     # "firewall-drop" + the timeout above
   RESPONDER_WAZUH_AGENTS=001,002                 # gateways / web servers that should drop the attacker, or "all"
   ```

3. Give the responder a route to the manager (put the manager's network or address on the `soc` side).

The Wazuh API has no "undo" or verification call. Chimera shows **release pending** before the configured timeout and **release unverified** after it. Verify the agent firewall state before using **Confirm Wazuh block removed** in the analyst dashboard. The bare script `RESPONDER_WAZUH_COMMAND=!firewall-drop` creates permanent blocks. It requires analyst dashboard approval even in auto mode; the MCP tools cannot approve it. For untimed blocks, the dashboard marks the release step ✗ and prints the `iptables -D` command to run on the agents. If Wazuh answers but no agent was blocked (wrong agent id, command not defined on the manager, agent offline), the incident shows **failed** with Wazuh's reason, so you never believe a host is contained when it is not.

## 6. Feed your SIEM

* **Splunk:** install the app from `integrations/splunk` (build it with `integrations/splunk/build.sh`), create an HTTP Event Collector token, and set `RESPONDER_SPLUNK_HEC_URL` and `RESPONDER_SPLUNK_HEC_TOKEN` (optionally `RESPONDER_SPLUNK_INDEX`). Steps: [integrations/splunk/chimera_honeypot/README.txt](../integrations/splunk/chimera_honeypot/README.txt).
* **Microsoft Sentinel:** deploy [integrations/sentinel](../integrations/sentinel) (one click), then set the five `RESPONDER_SENTINEL_*` values it gives you.
* **Elastic / OpenSearch:** set `RESPONDER_ELASTIC_URL` and an API key (or username and password), then import the rules from [integrations/elastic](../integrations/elastic).
* **PagerDuty:** set `RESPONDER_PAGERDUTY_ROUTING_KEY` (an Events API v2 integration key). One page per incident, resolved automatically on release or dismissal.
* **Microsoft Teams:** set `RESPONDER_TEAMS_WEBHOOK_URL` to a Teams Workflows webhook.
* **More:** Google SecOps, Datadog, Sumo Logic, Graylog, Grafana Loki, Jira and Opsgenie are covered in [INTEGRATIONS.md](INTEGRATIONS.md).
* The responder commits event deduplication, incident state, and each destination's outbox entry together in its SQLite volume. Destination workers retry independently. A restart preserves pending records. A crash after remote acceptance and before local acknowledgement can deliver a record again, so consumers should deduplicate events by `event_id`.
* A destination with more than 50,000 pending event deliveries causes signed alert ingress to return HTTP 503 before acknowledging the event. Monitor queue depth, HTTP 503 responses, and the responder volume. A permanently rejected batch or one that reaches 12 failed attempts remains in the outbox as dead letters. The existing SIEM drop metric counts these retained records. After fixing the destination, run `chimera-responder requeue-deliveries DESTINATION` with the responder's configuration and volume to retry them. Back up the responder volume and use a single active responder process for each volume.
* Responder durability starts at acknowledgement. Sensor queues and direct sensor integrations can still drop events before acknowledgement; reconcile pre-acknowledgement failures against retained sensor evidence.
* **Logs:** `docker compose logs honeypot` emits one JSON event per line. Ship them with Filebeat, Vector or Fluent Bit, or read `/data/events.jsonl` from the volume.
* **CEF/syslog:** set `CHIMERA_SYSLOG_TARGET=collector:514` and give the honeypot a network that reaches only the collector.
* **Threat intel:** `chimera export-stix <session_id>` produces a STIX 2.1 bundle for MISP or OpenCTI.

## 7. Day-2 operations

* **Health:** `sudo chimera-ctl doctor` checks the service, containers, decoy, signed image, dashboard link, heartbeats, every integration's deliveries and disk space.
* **Backups:** `sudo chimera-ctl backup` writes the configuration and both data volumes to one file; `sudo chimera-ctl restore FILE` puts them back. Manual installs: back up the `honeypot-data` and `responder-data` volumes (SQLite and JSONL).
* **Upgrades:** `sudo chimera-ctl update`. Manual installs: `git pull && docker compose up -d --build`. The data stays on the volumes.
* **Testing:** `sudo chimera-ctl demo` plays a harmless simulated attack (from Chimera's own network, so nothing is blocked). Or `claude mcp add --transport http decoy http://<host>:8000/mcp` and ask the agent for the break-glass password. An incident should appear within seconds. `sudo chimera-ctl test` checks every integration.
* **Kubernetes:** run the same image. Give the honeypot pod a `NetworkPolicy` that denies all egress except to the responder service on port 9000, and allows ingress only from your ingress controller. Set `RESPONDER_ALERTS_ONLY_NETWORKS` to the honeypot pod CIDR, and pass the honeypot only its `CHIMERA_*` variables.
* **IPv6:** publish the decoy on IPv4. Docker forwards IPv6 clients from the edge gateway address, which hides the attacker's real IP.

## Analyst single sign-on

Use a private OIDC gateway in front of the responder dashboard. The gateway runs the browser sign-in flow and sends the signed ID token as the upstream `Authorization: Bearer` header. Configure it to overwrite incoming identity headers and never log assertions. For example, use [OAuth2 Proxy](https://oauth2-proxy.github.io/oauth2-proxy/configuration/overview/#header-options) with its OIDC provider, `--pass-authorization-header=true`, `--pass-basic-auth=false`, and `--pass-user-headers=false`. The dashboard should only be reachable through that gateway over a private link. Keep signed sensor ingestion and machine-token routes on their existing restricted paths.

Set these variables on the **responder only**. Mount the IdP's RSA public signing key as a read-only PEM file readable by the responder process.

```dotenv
RESPONDER_SSO_REQUIRED=true
RESPONDER_SSO_ISSUER=https://login.example.com/realms/security
RESPONDER_SSO_AUDIENCE=chimera-dashboard
RESPONDER_SSO_PUBLIC_KEY_FILE=/run/secrets/chimera-idp-public.pem
```

Use a dedicated OIDC client and a single audience matching its client ID. Configure the provider to include its authoritative group list in the ID token. Chimera verifies the RS256 signature, issuer, audience, subject, and token lifetime. Issue short-lived tokens with a maximum lifetime of one hour. Replace the pinned public key and restart the responder when the IdP rotates its signing key. With SSO configured, shared dashboard Basic Auth and the Blue Team MCP endpoint are disabled.

| Default IdP group | Access |
| --- | --- |
| `chimera-viewers` | Dashboard, incidents, fleet, and integration status |
| `chimera-analysts` | Viewer access plus evidence exports, audit and containment decisions |
| `chimera-admins` | Analyst access plus integration tests |

Override group names with `RESPONDER_SSO_VIEWER_GROUP`, `RESPONDER_SSO_ANALYST_GROUP`, and `RESPONDER_SSO_ADMIN_GROUP`. Override the group claim with `RESPONDER_SSO_GROUPS_CLAIM` if the provider uses a name other than `groups`. The responder records the verified subject on human decisions. Keep the roles distinct and test a viewer, analyst, and admin through the deployment's gateway before enabling containment.

## Production pilot acceptance

- Deploy the isolated, synthetic-only Compose stack on fresh volumes. Keep the decoy on its internal networks. Do not mount production credentials, databases, models, or agent workspaces into the decoy.
- Use throwaway synthetic records to exercise a shape-shifted MCP tool, a canary reuse, and the signed alert path. Check that retaining the source IP and structured detection signals is acceptable for this deployment. Check that sample arguments, scripts, headers, and URLs do not appear in the decoy or responder volumes, exports, ingress logs, or any external telemetry.
- Verify the network boundary against an isolated mock of a customer service. The decoy must have no route to that service. Keep the responder and OIDC gateway private and test all three roles with the deployment's actual identity provider.
- Start with dry-run containment. Confirm that the SOC sees the synthetic incident, that queued evidence survives restarts, and that a staged release completes with confirmation through the configured backend. Record any backend that can only report an unverified release before enabling containment.


## Database upgrades and recovery

Chimera upgrades recognized sensor and responder SQLite schemas in a transaction at startup. Stop the services
before a coordinated upgrade backup. Preserve the original volumes until the upgraded deployment passes its smoke
checks. The SQLite backup command also supports a consistent snapshot while a database is open.

```bash
chimera database backup /path/to/data/chimera.db /path/to/backups/sensor.db
chimera database backup /path/to/responder/responder.db /path/to/backups/responder.db
chimera database restore /path/to/backups/sensor.db /path/to/fresh-sensor/chimera.db
chimera database restore /path/to/backups/responder.db /path/to/fresh-responder/responder.db
```

Create and secure the destination directories first. Restore into fresh data directories with the services stopped.
The command checks database integrity before publishing the destination and refuses to overwrite a database or
restore beside existing SQLite sidecars. For a complete deployment recovery, also preserve the corresponding
receipt logs, evidence JSONL files, signing keys, blocklist and deployment configuration from the same stopped
volumes. Keep those copies private. Start the restored pilot in synthetic-only dry-run mode and verify the alert
backlog and evidence signatures before resuming traffic. Coordinate any external containment still active with the
backend independently of database restore.

## Sensor alert replay

When the signed responder webhook is configured, the sensor puts qualifying alerts in a SQLite outbox in the
same transaction as the event. With receipts enabled, delivery waits until the event record and signed receipt are
flushed to disk. After an abrupt stop, the sensor uses the queued record to complete an interrupted evidence write
before delivery. It retries failures with backoff and only removes an alert after a successful HTTP
acknowledgement. The responder deduplicates recent event IDs. Monitor heartbeat queue depth and sensor silence.
A full sensor backlog rejects new qualifying writes instead of dropping existing alerts. Resolve persistent HTTP
rejections or credential problems before changing the destination, since queued events replay to the configured
responder. Slack, Discord and syslog deliveries from the sensor are best-effort.
