# Camoy for Obot

[Obot](https://github.com/obot-platform/obot)'s MCP gateway can send every MCP message to a filter webhook before it
reaches the server. Add Camoy as that filter: nothing to install, and your servers and agents stay as they are.

In Obot, go to **MCP Servers > Filters > Add New Filter** and set:

- **URL**: `http://chimera:8080/v1/webhook/obot` (Camoy's decision service, `chimera decide --port 8080`)
- **Secret**: the same value as `CHIMERA_GATEWAY_TOKEN`, if you set one. Camoy then refuses any message that
  isn't signed with it.
- **Selectors**: the MCP servers to protect, with tool calls selected.

| Camoy's decision | What the agent gets |
| --- | --- |
| allow | The real tool runs as usual. |
| hold (needs approval) | The call is refused with Camoy's "needs approval" message. The real server never sees it. |
| deny or decoy | "This tool call is not allowed by policy." Obot filters can block a call but can't answer for it, so a caught agent is blocked rather than given the decoy's answer. |
| Camoy can't be reached | Obot treats a failed filter call as a refusal. |

Obot doesn't apply filters to its own system MCP servers, or to the parts of a composite server (it filters the
composite instead).

## Not yet tested on a live Obot

This follows Obot's documented filter webhook (a JSON-RPC message in, HTTP 200 to allow, anything else to refuse,
and an HMAC-SHA256 signature of the body in `X-Obot-Signature-256`). Camoy's side is covered by its own tests. A
live Obot run is still to do: Obot runs its MCP servers from container images that couldn't be downloaded in our
test lab. Until then, try it on a test server first.
