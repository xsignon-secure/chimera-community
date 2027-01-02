// Chimera for AWS API Gateway (HTTP API or REST API, Lambda proxy integration, payload format 2.0).
// API Gateway's own authorizers cannot see the request body, so this Lambda does the check and the forwarding:
//   API Gateway route ANY /mcp  ->  this Lambda  ->  Chimera /v1/decide  ->  your real MCP server.
// Environment: CHIMERA_URL, REAL_MCP_URL, CHIMERA_GATEWAY_TOKEN (from `chimera gateway-token`). Runtime: Node.js 20+.
const PAUSED = '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}';

export async function handler(event) {
  const path = event.rawPath ?? event.path ?? "/mcp";
  const method = event.requestContext?.http?.method ?? event.httpMethod ?? "POST";
  if (path !== "/mcp" && path !== "/mcp/") return { statusCode: 404 };
  if (method !== "POST") return { statusCode: 405 };
  const h = Object.fromEntries(Object.entries(event.headers ?? {}).map(([k, v]) => [k.toLowerCase(), v]));
  const body = event.body ? (event.isBase64Encoded ? Buffer.from(event.body, "base64").toString() : event.body) : "";
  let d;
  try {
    const res = await fetch(process.env.CHIMERA_URL.replace(/\/$/, "") + "/v1/decide", {
      method: "POST", body, signal: AbortSignal.timeout(500),
      headers: {
        "Content-Type": "application/json", "Accept": h.accept ?? "", "X-Agent-ID": h["x-agent-id"] ?? "",
        "Authorization": h.authorization ?? "", "User-Agent": h["user-agent"] ?? "",
        "X-Chimera-Client-IP": event.requestContext?.http?.sourceIp ?? "",
        ...(process.env.CHIMERA_GATEWAY_TOKEN ? { "X-Chimera-Gateway-Token": process.env.CHIMERA_GATEWAY_TOKEN } : {}),
      },
    });
    if (res.status !== 200) throw new Error(`chimera ${res.status}`);
    d = await res.json();
    if (!d || !["allow", "deny", "hold", "decoy"].includes(d.decision)) throw new Error("invalid decision");
  } catch {
    return { statusCode: 503, headers: { "content-type": "application/json" }, body: PAUSED };
  }
  if (d.decision !== "allow") {
    return { statusCode: d.status || 403, body: d.body,
             headers: { "content-type": d.content_type || "application/json" } };
  }
  const fwd = { ...h };
  for (const k of ["host", "content-length", "connection"]) delete fwd[k];
  const real = await fetch(new URL(path + (event.rawQueryString ? `?${event.rawQueryString}` : ""), process.env.REAL_MCP_URL),
                           { method, headers: fwd, body: body || undefined });
  return { statusCode: real.status, headers: Object.fromEntries(real.headers), body: await real.text() };
}
