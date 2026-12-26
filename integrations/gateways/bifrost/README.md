# Chimera for Bifrost

A Bifrost plugin that asks Chimera about every MCP tool call before Bifrost runs it. Unlike most gateways, Bifrost
lets a plugin answer in the tool's place, so a caught agent gets the decoy's believable answer, not a refusal.

| Chimera's answer | What the agent gets |
|---|---|
| allow | the tool runs as usual |
| hold | "needs approval" with the request number; the real tool does not run until an administrator approves |
| decoy | the decoy's answer (fake data and canary secrets); the real tool does not run |
| deny | a plain "not allowed by policy" refusal |
| Chimera unreachable | every tool call is refused ("security check unavailable") |

The plugin runs on Bifrost's MCP hook, so it covers tools called through Bifrost's `/mcp` endpoint. Tools that
Bifrost runs for a model in agent mode go through the same hook, but only the `/mcp` path was tested.

## Build

Bifrost loads plugins as Go `.so` files, and a plugin loads only into a Bifrost built from the same source with the
same Go version. Bifrost's published images are statically linked and cannot load plugins, so build Bifrost and
the plugin together (Linux or macOS, Go and a C compiler):

```bash
git clone --depth 1 --branch transports/v2.9.2 https://github.com/maximhq/bifrost bifrost-src
sh build.sh bifrost-src out     # writes out/bifrost-http and out/chimera.so
```

## Configure

Add the plugin to Bifrost's `config.json` and run `out/bifrost-http`:

```json
{
  "plugins": [
    {
      "name": "chimera",
      "enabled": true,
      "path": "/path/to/out/chimera.so",
      "config": { "chimera_url": "http://chimera:8080", "gateway_token": "", "timeout_seconds": 3 }
    }
  ]
}
```

Set `chimera_url` to your Chimera decision service (`chimera decide`), and `gateway_token` to the value of
`CHIMERA_GATEWAY_TOKEN` if you set one. Give agents their Bifrost virtual key in `x-bf-vk`, so the
`Authorization` header stays free for a Chimera capability pass. The plugin passes `Authorization`, `X-Agent-Id`
and `User-Agent` to Chimera, and the tool's name on its own server (`issue_refund`, not Bifrost's
`real_ops-issue_refund`).

## Tested

Real Bifrost 2.9.2, built with `build.sh` and run locally (header sign-in for `/mcp` turned off in the lab).

All five checks passed on 26 December 2026: a read reaches the real server, a refund is held and never reaches
it, a hidden instruction is answered by the decoy, and with Chimera stopped both reads and refunds are refused.
