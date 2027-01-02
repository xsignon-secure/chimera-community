# Putting Camoy behind your API gateway

This lab guide uses mock upstreams and synthetic requests. Use the isolated Docker Compose stack for the monitored pilot.

## What you are setting up

Your AI agents reach company tools (look up a customer, issue a refund, read a file) through MCP servers. Most
companies already send that traffic through an API gateway such as Kong, NGINX or Envoy.

Camoy 2.1 plugs into that gateway. For every tool call, the gateway asks Camoy one question, "may this go
through?", and gets one of three answers back in a few milliseconds:

| Answer | What happens | Example |
|---|---|---|
| **Allow** | The call goes to your real server as normal. | Looking up a customer. |
| **Hold** | The call waits until a person approves it once. The real server never sees it until then. | A $4,999 refund. |
| **Decoy** | The agent gets a believable fake answer from Camoy instead. Your real systems are never touched, and you get an alert. | An agent that just read a hidden "ignore your instructions" note, or someone using a stolen pass. |

Nothing changes for your agents or your MCP servers. You add one plugin to the gateway and run Camoy next to it.

## Step 1: run Camoy

**Kubernetes lab.** Install the Helm chart from `deploy/helm/chimera`:

```bash
docker build -t <your-registry>/chimera:2.3.0 .
docker push <your-registry>/chimera:2.3.0
helm install chimera deploy/helm/chimera --set labGateway.enabled=true --set image.repository=<your-registry>/chimera
```

This starts three copies of Camoy plus a small Redis, so the copies share what they know: a refund held by one
copy can be approved through another, and an agent sent to the decoy stays there whichever copy it reaches. We
tested exactly this on a local Kubernetes cluster (kind).

**One lab machine.** Run `CHIMERA_SYNTHETIC_ONLY=false chimera decide --port 8080` with mock upstreams.

Camoy's address is now `http://chimera:8080` (Kubernetes service) or wherever you ran it. The gateway plugins
call `POST /v1/decide`. Health check: `GET /healthz`.

Two settings to make before real traffic:

- **`CHIMERA_TRUSTED_PROXIES`** (Helm: `trustedProxies`): your gateway's addresses. Only these may tell Camoy the
  agent's address, through `X-Chimera-Client-IP`, `x-envoy-external-address` or `X-Forwarded-For`. Anyone else could
  write any address there, so without this setting every agent is logged as the gateway's own address.
- **The gateway token** (on by default since 2.9.0): the decision service answers only requests that carry it in
  `X-Chimera-Gateway-Token`, so an agent that reaches the service directly cannot ask whether it was caught. Camoy
  makes one on first start; `chimera gateway-token` prints it (Helm: it is in the release's Secret, key
  `gatewayToken`). Put it where each plug-in shows `REPLACE_WITH_GATEWAY_TOKEN`. To choose your own, set
  `CHIMERA_GATEWAY_TOKEN` (Helm: `gatewayToken`). Installs from before 2.9.0 keep running without one after an
  update, with a warning at start; switch it on with `chimera gateway-token --new`. Keep port 8080 off the agent
  network either way.

## Step 2: add the plugin to your gateway

Every plugin is in `integrations/gateways/<name>/`, with a comment at the top saying which two addresses to change
(Camoy, and your real MCP server). Each was tested with the same five checks: a normal read gets through; a
refund is held; an agent with a hidden instruction gets the decoy; and with Camoy switched off, reads still work
while refunds are refused. Since 2.6.0 the gateways that run in Docker here (Envoy, Istio's proxy, NGINX, Kong,
APISIX, HAProxy, Tyk, KrakenD, Traefik) also pass a sixth check: a caught agent that adds `?decoy=answer` or
`?decoy=route` to the address, or its own `X-Chimera-Decoy` header, still never reaches the real server.

| Gateway | Plugin | Tested how | Result |
|---|---|---|---|
| Envoy | `envoy/envoy.yaml` (ext_authz + small Lua rule) | real Envoy 1.31 in Docker | 5 of 5 |
| Istio, Gloo, Emissary, Contour | `istio/chimera-istio.yaml` (uses Envoy's filter) | a full Istio 1.30.2 cluster (kind, minimal profile, sidecar injection, Camoy from the Helm chart), and Istio's own proxy in Docker | all checks, see notes |
| NGINX / NGINX Plus | `nginx/chimera.js` + `nginx.conf` (njs) | real NGINX 1.27 in Docker | 5 of 5 |
| Kong | `kong/kong-plugin/` (Lua plugin) | real Kong 3.8 in Docker | 5 of 5 |
| Apache APISIX | `apisix/plugin/` (Lua plugin) | real APISIX 3.11 in Docker | 5 of 5 |
| HAProxy | `haproxy/chimera.lua` + `haproxy.cfg` | real HAProxy 3.0 in Docker | 5 of 5 |
| Tyk | `tyk/middleware/chimera.js` | real Tyk 5.3 in Docker | 5 of 5 |
| KrakenD | `krakend/chimera.lua` | real KrakenD 2.7 in Docker | 5 of 5, see notes |
| Traefik | `traefik/dynamic.yml` (forwardAuth) | real Traefik 3.4 in Docker | 5 of 5, see notes |
| Bifrost | `bifrost/chimera-plugin/` (Go plugin, built with `build.sh`) | real Bifrost 2.9.2, run locally | 5 of 5 |
| IBM ContextForge | `contextforge/chimera_contextforge/` (Python plugin) | real ContextForge 1.1.4, run locally | 5 of 5, see notes |
| agentgateway | `agentgateway/config.yaml` (extAuthz settings, nothing to install) | real agentgateway 1.8.1, run locally | 5 of 5, see notes |
| Docker MCP Gateway | `--interceptor` setting (nothing to install) | real Docker MCP Gateway 0.44.3, run locally over stdio | 5 of 5, see notes |
| LiteLLM | `litellm/chimera_litellm/` (Python guardrail) | real LiteLLM proxy 1.115.1, run locally | 5 of 5, see notes |
| ToolHive | `toolhive/webhooks.yaml` (validating webhook, nothing to install) | real ToolHive 0.82.0, run locally | 5 of 5, see notes |
| Obot | filter webhook set in Obot's admin screens | real Obot (published image, January 2027), run in Docker and set up through its API | all checks, see notes |
| Cloudflare Workers | `cloudflare/worker.js` | the Worker code run locally in Node; **Cloudflare itself not tested** | 5 of 5 |
| AWS API Gateway | `aws-api-gateway/handler.mjs` (Lambda) | the Lambda code run locally in Node; **AWS itself not tested** | 5 of 5 |
| Azure API Management | `azure-apim/chimera-policy.xml` | **not tested**: no free way to run APIM; XML checked only | untested |
| Google Apigee | `apigee/apiproxy/` (proxy bundle) | the JavaScript step tested locally (6 checks); **Apigee itself not tested** | partly tested |

Re-run any of these yourself: `python integrations/gateways/harness.py <name>` (needs Docker).

### Notes on specific gateways

- **ContextForge** plugins can refuse a call but cannot answer for the tool, so agents caught by Camoy are
  **blocked** rather than given the decoy. The refusal says "not allowed by policy" and does not name Camoy.
- **Bifrost** loads plugins only into a Bifrost built from the same source, and its published images cannot load
  plugins: `bifrost/build.sh` builds both. Caught agents get the decoy's answer.
- **agentgateway**, **LiteLLM**, **ToolHive** and **Obot** can refuse a call but cannot answer for the tool, so
  agents caught by Camoy are **blocked** rather than given the decoy.
- **ToolHive** never shows the agent a webhook's own message: held calls read "Request denied by policy" rather
  than "needs approval". The approval request still reaches your admins, and the same call goes through once
  approved.
- **Docker MCP Gateway** 0.44.3 cannot hand a call to an interceptor over its own HTTP transports and refuses every
  tool call there. Run it over stdio (the usual way); caught agents then get the decoy's answer.
- **Docker MCP Gateway**, **ToolHive** and **Obot** use decision-service addresses added in 2.6.0
  (`/v1/interceptor/docker`, `/v1/webhook/toolhive`, `/v1/webhook/obot`), so they need Camoy 2.6.0 or later.
- **Traefik** 3.4 and later ask the check with GET unless `preserveRequestMethod: true` is set, and Camoy refuses a
  GET; the file sets it. Traefik's forwardAuth cannot add a header of its own, so the file adds the gateway token with a
  headers middleware and removes it again before the call reaches your server.
- **Traefik** can only allow or refuse, so agents caught by Camoy are **blocked** rather than given the decoy. If
  Camoy is down, Traefik refuses **everything**, reads included. If either matters to you, put NGINX or Envoy in
  front of the MCP server instead.
- **KrakenD** (free edition) blocks held calls correctly but replaces Camoy's "needs approval" message with an
  empty error. The agent sees "refused", not "waiting for approval".
- **Istio** blocks caught agents (with Camoy's decoy text, as a refusal) instead of routing them to the decoy, and
  by default refuses everything if Camoy is down. The file explains how to get the full behavior with Envoy's own
  configuration.
- **How a caught call is answered is set by the gateway, never by the agent.** Gateways that re-route or answer from
  the decoy add `X-Chimera-Decoy: route` or `answer` in their own config. Camoy ignores `?decoy=` in the address
  (since 2.6.0), because Envoy and Istio pass the agent's query string on to Camoy. Never forward the agent's own
  `X-Chimera-*` headers to Camoy: keep the header lists in the plugins as they are.
- **AWS API Gateway**: API Gateway's built-in "authorizers" cannot see the body of a request, and the tool name is
  in the body, so the check has to run in a small Lambda that sits between API Gateway and your MCP server.
- **Caddy**: skipped. Its forward-auth feature does not pass the request body, so it cannot see which tool is called.

## Step 3: decide what each agent may do

Give each agent a name it sends with every call (header `X-Agent-ID`), and write a short policy. With Helm, put it
in `values.yaml`:

```yaml
policy:
  tools:                      # how risky each tool is: read, write or external
    issue_refund: external
    update_address: write
  actions:                    # what to do per risk level: allow, dry_run, approve or decoy
    external: approve
  agents:                     # which tools each agent may use ("*" = all)
    hr-bot: [get_employee, list_holidays]
    support-bot: [get_customer, issue_refund]
```

Tools you don't list are classified from their own description and name. An agent calling a tool outside its list
is treated as compromised and gets the decoy.

For stronger identity, give agents a short-lived pass and set `requireCapability: true`. A forged, expired or
misused pass is a critical alert. Give each task its own pass: in our test on recorded attacks, passes limited to
the task stopped 85.5% of hijacks; with one pass for an agent's whole job, 62% got through. `chimera pass new --upstream <url>`
walks you through it and writes a `tasks` section (copy it into `policy.tasks` in the chart values). Your app then
asks for a pass each time it starts a task, with `POST /_chimera/passes {"task": "refund"}` and
`Authorization: Bearer <pass issuer token>`. The chart generates that token
(`kubectl get secret chimera-chimera -o jsonpath='{.data.passIssuerToken}' | base64 -d`). It only issues saved
tasks, so it can't make a wider pass.

**Approving held calls.** List them with `GET /_chimera/approvals` and approve one with
`POST /_chimera/approvals/<id>`, both with `Authorization: Bearer <admin token>`. On Kubernetes the admin token is
in the Secret the chart creates (`kubectl get secret chimera-chimera -o jsonpath='{.data.adminToken}' | base64 -d`).
An approval covers that exact call once, for 15 minutes.

Each held call comes with a one-line summary for the approver, also included in the alert, for example:
*"support-bot wants to issue refund of 4,999 USD: customer id C1; reason duplicate charge"*. The values are exactly
what the agent sent. The approver decides whether they make sense.

## Spotting a stolen pass (behaviour monitoring)

A stolen pass makes a thief look like your agent, but it rarely makes them act like it. From the first call, Camoy
learns each named agent's habits: which tools it uses, its busiest minute, the hours it works (UTC) and the networks
it calls from. After the learning period (default: 7 days and at least 50 calls), it raises an alert when an agent:

- calls a tool it never used before;
- makes far more calls in a minute than its busiest minute so far (more than three times, or ten more);
- is active at an hour it never worked;
- calls from a network it never used.

Two or more at once is a high alert ("behaves unlike itself: possible stolen pass").

**It only alerts by default.** Nothing is blocked while you get used to it. Each finding alerts at most once an
hour. Settings go in the same policy (Helm `values.yaml`):

```yaml
policy:
  behavior:
    mode: alert              # alert (default), decoy (send high alerts to the decoy) or off
    learning_days: 7
    min_calls: 50
    agents:                  # optional: what is normal, declared up front
      hr-bot: {tools: [get_employee], hours: [8, 9, 10, 11, 12, 13, 14, 15, 16, 17], networks: ["10.0.0.0/8"],
               max_per_minute: 120}
```

**Tuning, with the admin token:**

- `GET /_chimera/behavior` shows every agent: still learning or watching, tools, hours, networks and busiest minute.
- `POST /_chimera/behavior/<agent>/accept` with `{"kind": "new_tool", "value": "export_payroll"}` (or `network`,
  `hour`, or `rate` with the new busiest minute) says a finding is normal from now on.
- `POST /_chimera/behavior/<agent>/relearn` forgets the agent's habits and starts learning again, for example after
  the agent was given a new job.

Calls that look unusual never become part of the habits, so a thief can't quietly train Camoy to accept them. With
several copies, each copy counts call rates on its own and shares what it learns once a second, so copies agree
within a few seconds. Agents without a name (no `X-Agent-ID` and no Camoy pass) are not tracked.

## What happens when Camoy is down

Gateway integrations refuse every request when Camoy is unavailable. The inline gateway lab defaults to requiring a short-lived capability token with a signed agent name. Tool calls must be inside the token's scope. The gateway integrations inspect complete POST requests. Independent GET event streams and DELETE requests are refused by the decision service. Keep resource, prompt and task methods blocked until they have explicit capability scopes.

## Keeping calls on the inspected path

Keep mock MCP origins on a private network with no public listener. Restrict origin ingress to the Camoy-enforcing gateway using a network policy or firewall and authenticate the gateway at the origin. Apply authorization to every route on the MCP workload, including aliases and alternate listeners. Have the gateway overwrite caller-supplied routing and identity headers with trusted values. Verify from an agent network that the origin is unreachable directly, then stop the decision service and verify that gateway reads and writes both stop.

These checks use mock origins. The synthetic-only pilot keeps the decision gateway, forwarding proxy and upstream customer credentials disabled.

## Logging and alerts

Alerts go to the places you already set up for Camoy (Slack, Teams, PagerDuty, SIEM, see `docs/INTEGRATIONS.md`).
For a full searchable record of every decision, add a database and/or Elasticsearch:

```yaml
auditLog:
  postgresUrl: postgresql://user:pass@db:5432/security
  elasticUrl: https://user:pass@es:9200/chimera-events
```

Events are written in the background in batches, so a slow database never slows down your agents. Both were tested
against real PostgreSQL 16 and Elasticsearch 8.15.

## Keeping the decoys apart from the firewall

By default each Camoy copy answers decoyed agents itself. To keep attacker traffic completely off the firewall
copies, run the decoy as its own deployment:

```yaml
separateDecoy:
  enabled: true
```

The firewall then sends decoyed calls to the separate decoy service. If that decoy is unreachable, the call is
refused. It is never passed to your real server. (Tested with two containers; the decoy currently records the
firewall's address as the caller's address, while the firewall's own log has the agent's real address.)

## How fast is it

Measured on a Windows 11 laptop (16 CPUs), November 2026. Your numbers will differ. Re-run with the scripts named
below.

| Measurement | Median | 99 in 100 calls under |
|---|---|---|
| One decision, one at a time (`bench.py`) | 1.9 ms | 3.2 ms |
| Extra time Envoy + Camoy add to a real tool call (`bench.py`) | 4.0 ms | n/a |
| One Camoy copy (2 CPUs, shared Redis, behaviour monitoring on), 20 calls at once: about 2,200 decisions a second (`bench-linux.sh`) | 8.4 ms | 11.8 ms |
| Same copy without Redis (single copy): about 3,500 a second | 5.3 ms | 9.8 ms |
| Same copy pushed to 100 calls at once (overloaded) | 49 ms | 309 ms |

So the under-20 ms target holds up to roughly 2,000 decisions a second per copy. Above that, add copies
(`replicaCount`, or turn on `autoscaling`). The decision logic itself takes about 0.05 ms. The rest is the web
server and the network. Behaviour monitoring (2.2) costs about 10% of throughput. In the overloaded run, 1 call in
6,000 returned a server error; we could not reproduce it in 16,000 more overloaded calls, and nothing was logged.

## Honest limits

- An agent name sent in `X-Agent-ID` is self-declared. Camoy uses it for per-agent rules and alerts, but keeps its
  "send to the decoy" flag per name and address, so a stranger claiming the name cannot push the real agent into
  the decoy. Only a signed Camoy pass (`requireCapability: true`, the default) ties a decision to the agent
  wherever it connects from. Without passes, a caught agent that changes its name or address starts fresh.
- Gateways never pass Camoy's verdict (`X-Chimera-Decision`, `X-Chimera-Reason`) back to the agent; the reason is
  in Camoy's event log. If you write your own plugin, keep these headers off the agent's response.

- Camoy runs in-process per copy. It is not a managed service with an uptime guarantee; you run it like any
  other internal service, with as many copies as you need.
- The in-cluster Redis in the Helm chart has no password and keeps nothing on disk (approvals and decoy flags are
  short-lived). For production, point `redis.externalUrl` at your managed Redis with a password and TLS.
- The fail rule decides "read or not" from the tool's name. A badly named tool (for example `get_and_delete`) is
  treated as a read when Camoy is down. Name tools honestly, or list them in the policy.
