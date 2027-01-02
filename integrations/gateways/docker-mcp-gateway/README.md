# Camoy for Docker MCP Gateway

[Docker MCP Gateway](https://github.com/docker/mcp-gateway) (`docker mcp gateway run`) can ask an outside service
before every tool call. Point that at Camoy and nothing else changes: no plug-in to build, no change to your
servers or agents.

```bash
docker mcp gateway run --servers=<your servers> \
  --interceptor=before:http:http://chimera:8080/v1/interceptor/docker
```

Camoy's decision service (`chimera decide --port 8080`) answers each call:

| Camoy's decision | What the agent gets |
| --- | --- |
| allow | The real tool runs as usual. |
| hold (needs approval) | "Needs approval" with the approval id. The real server never sees the call. |
| decoy | A believable answer from the decoy. The real server never sees the call. |
| deny, or a request Camoy can't read | "This tool call is not allowed by policy." |
| Camoy can't be reached | The gateway refuses the call. Nothing runs while the check is down. |

Add the gateway token (the output of `chimera gateway-token`, on by default since Camoy 2.9.0) to the address,
since the gateway can't send extra headers:
`--interceptor=before:http:http://chimera:8080/v1/interceptor/docker?token=<token>`.

Camoy sees the tool's own name (`issue_refund`), so tool tiers work as usual. `catalog.yaml` here is the lab's
one-server catalog; use your own catalog as before.

## Use it over stdio

Docker MCP Gateway 0.44.3 can't hand a call to any interceptor when it serves clients over its HTTP transports
(`--transport=streaming` or `sse`): it fails to encode the request and refuses every tool call. Nothing gets
through, but nothing works either. Over stdio, the way Docker Desktop and most MCP clients start it, it works.

## Tested

Real Docker MCP Gateway 0.44.3, built from source and run locally over stdio with the catalog in this folder.

All five checks passed on 26 December 2026: a read reaches the real server, a refund is held and never reaches it,
a hidden instruction is answered by the decoy, and with Camoy stopped both reads and refunds are refused.
