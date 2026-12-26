# Chimera for IBM ContextForge

A ContextForge plugin that asks Chimera about every tool call before ContextForge runs it.

| Chimera's answer | What the agent gets |
|---|---|
| allow | the tool runs as usual |
| hold | "needs approval" with the request number; the real tool does not run until an administrator approves |
| deny or decoy | a plain "not allowed by policy" refusal |
| Chimera unreachable | every tool call is refused ("security check unavailable") |

ContextForge plugins can refuse a call but cannot answer in the tool's place, so an agent that Chimera catches is
**blocked** rather than given the decoy's answer (as with Traefik). The refusal does not mention Chimera, and the
alert, the reason and the evidence are in Chimera as usual.

## Install

1. Copy the `chimera_contextforge` folder to the ContextForge machine and put its parent folder on `PYTHONPATH`.
2. Add the entry from [`plugins-config.yaml`](plugins-config.yaml) to ContextForge's `plugins/config.yaml`.
   Set `chimera_url` to your Chimera decision service (`chimera decide`), and `gateway_token` if you set
   `CHIMERA_GATEWAY_TOKEN`.
3. Start ContextForge with `PLUGINS_ENABLED=true`.

The plugin sends Chimera the tool's name on its own MCP server (`issue_refund`, not ContextForge's prefixed
`real-ops-issue-refund`), its arguments, and the signed-in ContextForge user as the agent name. If ContextForge
passes through an `Authorization` header carrying a Chimera capability pass, or an `X-Agent-Id`, those are sent too.

## Tested

Real ContextForge 1.1.4 (`pip install mcp-contextforge-gateway==1.1.4`), run locally.

All five checks passed on 26 December 2026: a read reaches the real server, a refund
is held and never reaches it, a hidden instruction is blocked, and with Chimera stopped both reads and refunds are
refused.
