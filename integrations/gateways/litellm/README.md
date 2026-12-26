# Chimera for LiteLLM

The [LiteLLM proxy](https://github.com/BerriAI/litellm) is also an MCP gateway. Chimera joins it as a guardrail
that runs before every MCP tool call (`mode: pre_mcp_call`). Your servers, keys and agents stay as they are.

1. Put the `chimera_litellm` folder on the proxy's `PYTHONPATH` (or copy it next to your config).
2. Add the guardrail to your proxy config, as in `config.yaml` here:

```yaml
guardrails:
  - guardrail_name: tool-policy
    litellm_params:
      guardrail: chimera_litellm.ChimeraGuardrail
      mode: pre_mcp_call
      default_on: true
      chimera_url: http://chimera:8080
      # gateway_token: os.environ/CHIMERA_GATEWAY_TOKEN
```

Chimera's decision service (`chimera decide --port 8080`) answers each call:

| Chimera's decision | What the agent gets |
| --- | --- |
| allow | The real tool runs as usual. |
| hold (needs approval) | "Needs approval" with the approval id. The real server never sees the call. |
| deny or decoy | "This tool call is not allowed by policy." LiteLLM guardrails can block a call but can't answer for it, so a caught agent is blocked rather than given the decoy's answer. |
| Chimera can't be reached | "Security check unavailable: all tool calls are paused." Nothing runs while the check is down. |

Chimera sees the tool's own name (`issue_refund`, not LiteLLM's `real_ops-issue_refund`), so tool tiers work as
usual. The guardrail tells Chimera which agent is calling: an `X-Agent-Id` header from the agent if there is one,
otherwise the LiteLLM key's alias or user. A Chimera capability pass sent as the bearer token is passed on too.

## Tested

Real LiteLLM proxy 1.115.1 (`pip install "litellm[proxy]==1.115.1"`), run locally with the config in this folder.

All five checks passed on 26 December 2026: a read reaches the real server, a refund is held and never reaches it,
a hidden instruction is blocked, and with Chimera stopped both reads and refunds are refused.
