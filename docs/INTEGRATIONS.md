# Integrations

Chimera's responder sends every honeypot event, incident change and sensor-health change to the tools
below.

**The easy way:** run `sudo chimera-ctl setup` on the server and pick the tool from the menu (or
`sudo chimera-ctl connect splunk`, `connect jira`...). It asks for each value, checks it before anything
restarts, and sends a test record straight away. `sudo chimera-ctl test` (or **Integrations > Send a
test** in the dashboard) checks everything connected at any time.

For scripted installs, pass the installer settings shown below (your other settings are kept), or add the
`RESPONDER_*` line to `/opt/chimera/.env` and run `chimera-ctl restart`.

Each destination has its own queue (up to 10,000 records) and retries with backoff, so an outage of one
tool never delays another, and records refused as bad data are logged and skipped instead of blocking the
queue. `chimera_siem_sent`, `chimera_siem_dropped` and `chimera_siem_queued` on the metrics page show
each destination's state.

Splunk, Microsoft Sentinel and Elastic / OpenSearch have their own guides with dashboards and rules:
[Splunk](../integrations/splunk), [Sentinel](../integrations/sentinel), [Elastic](../integrations/elastic).

Every record carries the same fields in every tool: `record_type` (`event`, `incident` or `sensor`),
`severity`, `src_ip`, `tool`, `mitre_attack`, `mitre_atlas`, `canary_ids`, `client_name`, `incident_id`,
`incident_status`, `url` (link to the incident in the Chimera dashboard) and more.

## Log stores

### Grafana Loki / Grafana Cloud Logs

```bash
curl -fsSL https://raw.githubusercontent.com/xsignon-secure/chimera-community/main/install.sh | sudo \
  CHIMERA_LOKI_URL=https://logs-prod-012.grafana.net CHIMERA_LOKI_USERNAME=<user id> CHIMERA_LOKI_PASSWORD=<token> bash
```

Self-hosted Loki needs only `CHIMERA_LOKI_URL=http://loki:3100` (and `RESPONDER_LOKI_TENANT` if it is
multi-tenant). Labels are kept low-cardinality: `job="chimera"`, `record_type`, `severity`, `host`. Query
details with `| json`, for example:

```logql
{job="chimera", record_type="event"} | json | severity="critical"
sum by (src_ip) (count_over_time({job="chimera", record_type="event"} | json [24h]))
```

Tested live against Loki 3.5.

### Graylog

In Graylog, open **System > Inputs**, launch a **GELF HTTP** input (port 12201 by default), then:

```bash
... | sudo CHIMERA_GRAYLOG_GELF_URL=http://graylog.corp.example:12201 bash
```

Every Chimera field becomes a Graylog field (`record_type`, `src_ip`, `incident_status`...; lists are
comma-separated), and the GELF `level` follows severity (critical 2, high 3, medium 4). Search with
`record_type:event AND level:<=3`. Tested live against Graylog 6.3.

### Datadog

```bash
... | sudo CHIMERA_DATADOG_API_KEY=<api key> CHIMERA_DATADOG_SITE=datadoghq.eu bash
```

`CHIMERA_DATADOG_SITE` is your Datadog site: `datadoghq.com` (default), `us3.datadoghq.com`,
`us5.datadoghq.com`, `datadoghq.eu`, `ap1.datadoghq.com` or `ddog-gov.com`. Logs arrive with
`source:chimera service:chimera`, a status that follows severity, `network.client.ip` set to the attacker
and the full record under `chimera.*`. Cloud SIEM rules can match on `source:chimera @chimera.record_type:event`.

### Sumo Logic

Create **Manage Data > Collection > Hosted Collector > HTTP Logs & Metrics** source, copy its URL, then:

```bash
... | sudo CHIMERA_SUMO_URL=https://endpoint4.collection.sumologic.com/receiver/v1/http/<code> bash
```

Records arrive as JSON with `_sourceCategory=security/chimera`:
`_sourceCategory=security/chimera | json auto | where record_type = "event"`.

### Google SecOps (Chronicle)

Chimera uses the SecOps Ingestion API with an ingestion service-account key (your Google SecOps
representative or the SecOps settings page provides it) and your SecOps customer id.

1. Create a custom log type, for example `CHIMERA_HONEYPOT`, with a JSON parser (or ask Google to
   enable one). Records are one JSON object per log line.
2. Install with the key file on the Chimera server; the installer stores it base64-encoded in `.env`:

   ```bash
   ... | sudo CHIMERA_SECOPS_CREDENTIALS=/root/secops-ingestion.json CHIMERA_SECOPS_CUSTOMER_ID=<uuid> \
     CHIMERA_SECOPS_REGION=europe bash
   ```

   Leave the region empty for the US instance. Use `RESPONDER_SECOPS_LOG_TYPE` if you picked another name.

Not tested against a live SecOps tenant.

## Paging and ticketing

These only hear about things worth a human's attention: incidents of high or critical severity (opened,
waiting for approval, isolated or failed) and a silent sensor. When the incident is released or dismissed,
or the sensor recovers, the page closes or the ticket gets a comment.

### PagerDuty

`CHIMERA_PAGERDUTY_KEY=<Events API v2 integration key>`. One page per incident, resolved automatically.
EU accounts: `RESPONDER_PAGERDUTY_URL=https://events.eu.pagerduty.com`.

### Opsgenie / Jira Service Management

Add an **API** integration to a team and copy its key:

```bash
... | sudo CHIMERA_OPSGENIE_KEY=<integration key> bash
```

EU accounts: `CHIMERA_OPSGENIE_URL=https://api.eu.opsgenie.com`. Teams already moved to Jira Service
Management operations: `CHIMERA_OPSGENIE_URL=https://api.atlassian.com/jsm/ops/integration` with that
integration's key. Alerts are P1 for critical incidents and P2 otherwise, deduplicated per incident, and
closed when the incident is released or dismissed.

### Jira

One issue per serious incident, in the project you choose, labelled `chimera` and `chimera-<incident>`.
Later changes (isolated, released, dismissed) are added as comments, and Chimera finds the issue again
by its label after a restart, so it never opens a duplicate.

```bash
# Jira Cloud: an API token from id.atlassian.com
... | sudo CHIMERA_JIRA_URL=https://acme.atlassian.net CHIMERA_JIRA_EMAIL=soc-bot@acme.com \
  CHIMERA_JIRA_TOKEN=<api token> CHIMERA_JIRA_PROJECT=SEC bash
# Jira Data Center: a personal access token, no email
... | sudo CHIMERA_JIRA_URL=https://jira.acme.com CHIMERA_JIRA_TOKEN=<pat> CHIMERA_JIRA_PROJECT=SEC bash
```

The account needs permission to create issues and add comments in that project.
`RESPONDER_JIRA_ISSUE_TYPE` changes the issue type (default `Task`).

### Microsoft Teams, Slack, Discord, phone

See the installer options in the [README](../README.md#-install-in-one-line).
