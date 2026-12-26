# Chimera for agentgateway

[agentgateway](https://agentgateway.dev) (a Linux Foundation project) calls an outside authorisation service for
each request. [`config.yaml`](config.yaml) points that call at Chimera's decision service for every MCP tool call.
No plugin to build: it is configuration only.

| Chimera's answer | What the agent gets |
|---|---|
| allow | the call goes to the real MCP server as usual |
| hold | HTTP 403 with "needs approval" and the request number; the real server never sees the call |
| deny or decoy | HTTP 403; the real server never sees the call |
| Chimera unreachable | every tool call is refused (HTTP 503) |

agentgateway can allow or refuse but cannot answer for a tool, so an agent that Chimera catches is **refused**
rather than given the decoy's answer. The 403 carries the decoy's fake answer as its body, so a client that shows
error bodies still sees believable data; the alert, the reason and the evidence are in Chimera as usual.

## Set up

1. Copy the `extAuthz` block from [`config.yaml`](config.yaml) into your agentgateway configuration (top-level
   `mcp.policies`, or the `policies` of your MCP route).
2. Change `host` to your Chimera decision service (`chimera decide`, port 8080 by default). If you set
   `CHIMERA_GATEWAY_TOKEN`, uncomment the `x-chimera-gateway-token` line and put the same value there.
3. Keep `failureMode.denyWithStatus`, so tool calls stop rather than go through when Chimera is unreachable.

Chimera receives the tool's name on its own server (after agentgateway's multiplexing) and its arguments, plus the
agent's `Authorization`, `X-Agent-Id` and `User-Agent` headers. Only `tools/call` goes to Chimera; `initialize`,
`tools/list` and other methods pass straight through.

## Tested

Real agentgateway 1.8.1 (release binary), run locally.

All five checks passed on 26 December 2026: a read reaches the real server, a refund
is held and never reaches it, a hidden instruction is refused, and with Chimera stopped both reads and refunds are
refused. The lab copy of the configuration adds only IPv4 side ports and a session key.
