# Chimera for Elastic and OpenSearch

Chimera's responder writes every honeypot event, incident change and sensor-health change to
Elasticsearch (self-managed, free Basic licence, or Elastic Cloud) or OpenSearch through the `_bulk`
API. Documents follow the Elastic Common Schema (ECS): `source.ip`, `event.*`, `threat.technique.*`,
`observer.*`, with the full Chimera record under `chimera.*`.

Tested live against Elasticsearch 8.19, Kibana 8.19 (all five rules below raised alerts) and OpenSearch 2.19.

## Elasticsearch / Elastic Cloud

1. Create an API key that can only write Chimera's data stream (Kibana > Dev Tools):

   ```
   POST /_security/api_key
   {
     "name": "chimera",
     "role_descriptors": {
       "chimera_writer": {
         "indices": [{ "names": ["logs-chimera.honeypot-*"], "privileges": ["create_doc", "auto_configure"] }]
       }
     }
   }
   ```

2. Re-run the Chimera installer with the URL and the `encoded` value from the reply:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/xsignon-secure/chimera-community/main/install.sh | sudo \
     CHIMERA_ELASTIC_URL=https://<your-deployment>:9200 CHIMERA_ELASTIC_API_KEY=<encoded> bash
   ```

3. Import the detection rules: Security > Rules > Detection rules > **Import rules** > `detection-rules.ndjson`.

Data lands in the `logs-chimera.honeypot-default` data stream, which Elastic's built-in `logs` template maps
automatically. Honeypot events have `event.kind: alert`, so they also show under Security > Alerts as
external alerts, and attacker addresses appear in the Network and Explore views.

| Rule | Severity |
|---|---|
| Chimera - Fake credential used | high |
| Chimera - Critical honeypot activity | critical |
| Chimera - Honeypot contacted | medium |
| Chimera - Incident awaiting approval | medium |
| Chimera - Honeypot sensor silent | medium |

## OpenSearch

1. Install the index template once, so addresses are mapped as IPs and the data stream is created:

   ```bash
   curl -u admin -H 'Content-Type: application/json' -X PUT https://<opensearch>:9200/_index_template/chimera \
     --data-binary @opensearch-index-template.json
   ```

2. Re-run the installer with `CHIMERA_ELASTIC_URL=https://<opensearch>:9200` and
   `CHIMERA_ELASTIC_USERNAME` / `CHIMERA_ELASTIC_PASSWORD` for a user that may write `logs-chimera.honeypot-*`.

3. In OpenSearch Dashboards, create an index pattern for `logs-chimera.honeypot-*` with `@timestamp` as the
   time field. Use Alerting monitors on the same queries as the table above if you want notifications.

## Notes

* A private CA? Keep `RESPONDER_ELASTIC_VERIFY_TLS=true` and mount the CA, or set it to `false` only on a
  trusted network.
* If Elasticsearch is down, Chimera queues up to 10,000 records and retries with backoff; documents rejected
  for bad data are logged and skipped, and only the ones refused for load (429/5xx) are retried.
* `build.py` generates the two files here; a test fails if they are out of date.
