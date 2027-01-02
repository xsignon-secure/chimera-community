# Camoy for ToolHive

[ToolHive](https://github.com/stacklok/toolhive) (`thv`) can ask an outside service about every MCP request before
it reaches the server. Point that at Camoy: nothing to install, and your servers and agents stay as they are.

```bash
thv run <your server> --webhook-config webhooks.yaml
```

`webhooks.yaml` here has the entry: Camoy's decision service (`chimera decide --port 8080`) at
`/v1/webhook/toolhive`, with `failure_policy: fail`. ToolHive asks for HTTPS, so put Camoy behind your usual TLS
front and set `tls_config.ca_bundle_path` if it uses a private certificate authority.

| Camoy's decision | What the agent gets |
| --- | --- |
| allow | The real tool runs as usual. |
| hold (needs approval) | "Request denied by policy." The real server never sees the call, and the approval request still goes to your admins. |
| deny or decoy | "Request denied by policy." ToolHive can block a call but can't answer for it, so a caught agent is blocked rather than given the decoy's answer. |
| Camoy can't be reached | "Request denied by policy." Nothing runs while the check is down. |

ToolHive never passes a webhook's own message to the agent, so the agent doesn't see "needs approval" or the
approval id. Once an admin approves, the agent's same call goes through.

Put the gateway token (the output of `chimera gateway-token`, on by default since Camoy 2.9.0) in a file, with no
newline at the end, and name that file in `hmac_secret_ref` (or store it as a ToolHive secret and give its name).
Camoy then refuses any request that isn't signed with it, or that is more than five minutes old. Camoy gets the
signed-in user from ToolHive as the agent's name; list ToolHive's address in `CHIMERA_TRUSTED_PROXIES` to log the
agent's own address.

## Tested

Real ToolHive 0.82.0, built from source and run locally, proxying a remote MCP server with this webhook entry (plain
http to Camoy in the lab).

All five checks passed on 26 December 2026: a read reaches the real server, a refund is blocked and never reaches
it, a hidden instruction is blocked, and with Camoy stopped both reads and refunds are refused.
