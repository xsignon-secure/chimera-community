// Chimera for Cloudflare Workers: put this Worker in front of your MCP server.
// Settings (wrangler.toml [vars]): CHIMERA_URL = your Chimera decision service, REAL_MCP_URL = your MCP server.
// Secret: CHIMERA_GATEWAY_TOKEN, from `chimera gateway-token` (wrangler secret put CHIMERA_GATEWAY_TOKEN).
//   allowed          -> forwarded to the real server (streaming kept)
//   anything else    -> Chimera's reply goes back to the agent (needs approval, refused, or the decoy's answer)
//   Chimera down     -> all requests are refused
const PAUSED = '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}';

// Returns null when the call may go to the real server, otherwise the Response to send the agent.
export async function decide(chimeraUrl, body, headers, clientIp, timeoutMs = 500, gatewayToken = "") {
  let d;
  try {
    const res = await fetch(chimeraUrl.replace(/\/$/, "") + "/v1/decide", {
      method: "POST", body, signal: AbortSignal.timeout(timeoutMs),
      headers: {
        "Content-Type": "application/json", "Accept": headers.get("accept") ?? "",
        "X-Agent-ID": headers.get("x-agent-id") ?? "", "Authorization": headers.get("authorization") ?? "",
        "User-Agent": headers.get("user-agent") ?? "", "X-Chimera-Client-IP": clientIp ?? "",
        ...(gatewayToken ? { "X-Chimera-Gateway-Token": gatewayToken } : {}),
      },
    });
    if (res.status !== 200) throw new Error(`chimera ${res.status}`);
    d = await res.json();
    if (!d || !["allow", "deny", "hold", "decoy"].includes(d.decision)) throw new Error("invalid decision");
  } catch {
    return new Response(PAUSED, { status: 503, headers: { "Content-Type": "application/json" } });
  }
  if (d.decision === "allow") return null;
  return new Response(d.body, {
    status: d.status || 403,
    headers: { "Content-Type": d.content_type || "application/json" },
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== "/mcp" && url.pathname !== "/mcp/") return new Response(null, { status: 404 });
    if (request.method !== "POST") return new Response(null, { status: 405 });
    const body = request.method === "POST" ? await request.text() : "";
    const ip = request.headers.get("cf-connecting-ip");
    const blocked = await decide(env.CHIMERA_URL, body, request.headers, ip, 500, env.CHIMERA_GATEWAY_TOKEN ?? "");
    if (blocked) return blocked;
    const real = new URL(url.pathname + url.search, env.REAL_MCP_URL);
    return fetch(real, { method: request.method, headers: request.headers, body: body || undefined });
  },
};
