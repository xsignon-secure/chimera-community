# Camoy for Obot

[Obot](https://github.com/obot-platform/obot)'s MCP gateway can send every MCP message to a filter webhook before it
reaches the server. Add Camoy as that filter: nothing to install, and your servers and agents stay as they are.

In Obot, go to **MCP Servers > Filters > Add New Filter** and set:

- **URL**: `http://chimera:8080/v1/webhook/obot` (Camoy's decision service, `chimera decide --port 8080`)
- **Secret**: the gateway token (`chimera gateway-token`, on by default since Camoy 2.9.0). Camoy refuses any
  message that isn't signed with it.
- **Selectors**: the MCP servers to protect, with tool calls selected.

| Camoy's decision | What the agent gets |
| --- | --- |
| allow | The real tool runs as usual. |
| hold (needs approval) | The call is refused with Camoy's "needs approval" message. The real server never sees it. |
| deny or decoy | "This tool call is not allowed by policy." Obot filters can block a call but can't answer for it, so a caught agent is blocked rather than given the decoy's answer. |
| Camoy can't be reached | Obot treats a failed filter call as a refusal. |

Obot doesn't apply filters to its own system MCP servers, or to the parts of a composite server (it filters the
composite instead).

## Tested on a live Obot

Real Obot (its published image, pulled 2 January 2027, digest `sha256:a23b9e2a…`), run in Docker with the
stand-in MCP server added as a remote server and set up through Obot's API. All seven checks passed with the gateway token on: a read reaches
the server, a refund is held and never reaches it, a hidden instruction is blocked, a planted `?decoy=` changes
nothing, asking Camoy directly without the token gets no answer, and with Camoy stopped everything is refused.

Two things the live run showed:

- Obot calls a filter from its own containers, so the filter URL must be an address those containers can reach
  (not `127.0.0.1` of the Obot host).
- Obot also sends the server's answers through the filter, with the request's method still on them. Camoy 2.9.0
  lets those through (a message that names a tool is still checked); earlier versions refused them, so every
  allowed call failed on its way back. Use Camoy 2.9.0 or later with Obot.
