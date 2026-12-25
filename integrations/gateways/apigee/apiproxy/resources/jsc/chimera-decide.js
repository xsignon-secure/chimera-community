// Chimera for Google Apigee: reads Chimera's answer (from SC-Chimera) and decides whether to stop the call.
//   allowed          -> chimera.block = false, the call goes to your MCP server
//   anything else    -> chimera.block = true, RF-Chimera sends Chimera's reply to the agent
//   Chimera down     -> all requests are refused
var PAUSED = '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}';

function block(status, body, contentType, decision) {
  context.setVariable("chimera.block", "true");
  context.setVariable("chimera.status", String(status));
  context.setVariable("chimera.body", body);
  context.setVariable("chimera.contentType", contentType);
  context.setVariable("chimera.decision", decision);
}

var d = null;
if (String(context.getVariable("chimeraResponse.status.code")) === "200") {
  try { d = JSON.parse(context.getVariable("chimeraResponse.content")); } catch (e) { d = null; }
}
context.setVariable("chimera.block", "false");
if (!d || ["allow", "deny", "hold", "decoy"].indexOf(d.decision) < 0) {
  block(503, PAUSED, "application/json", "unavailable");
} else if (d.decision !== "allow") {
  block(d.status || 403, d.body || "", d.content_type || "application/json", d.decision);
}
