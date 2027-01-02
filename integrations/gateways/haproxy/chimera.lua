-- Chimera for HAProxy (2.6+, Lua). Asks Chimera about every MCP request before it reaches the real server.
--   allowed            -> continues to the real server
--   anything else      -> Chimera's reply goes back to the agent (needs approval, refused, or the decoy's answer)
--   Chimera unreachable-> all requests are refused
local CHIMERA = os.getenv("CHIMERA_URL") or "http://host.docker.internal:18080"
-- `chimera gateway-token` (on by default since 2.9.0); set CHIMERA_GATEWAY_TOKEN in HAProxy's environment
local GATEWAY_TOKEN = os.getenv("CHIMERA_GATEWAY_TOKEN") or "REPLACE_WITH_GATEWAY_TOKEN"

local function header(txn, name)
  local h = txn.http:req_get_headers()[name]
  return h and h[0] or ""
end

core.register_action("chimera", {"http-req"}, function(txn)
  local body = txn.sf:req_body() or ""
  local declared_length = tonumber(header(txn, "content-length"))
  if not declared_length or declared_length ~= #body or header(txn, "content-encoding") ~= "" then
    return txn:done(txn:reply({status = 400, body = "Unable to inspect complete MCP request"}))
  end
  local res = core.httpclient():post{
    url = CHIMERA .. "/v1/forward" .. (txn.sf:path() or "/"),
    body = body,
    timeout = 500,
    headers = {
      ["content-type"] = {"application/json"}, ["x-chimera-decoy"] = {"answer"},
      ["accept"] = {header(txn, "accept")}, ["x-agent-id"] = {header(txn, "x-agent-id")},
      ["authorization"] = {header(txn, "authorization")}, ["user-agent"] = {header(txn, "user-agent")},
      ["x-chimera-client-ip"] = {txn.sf:src() or ""}, ["x-chimera-gateway-token"] = {GATEWAY_TOKEN},
    },
  }
  local status = res and res.status or 0
  if status == 0 or status >= 500 then  -- Chimera down or broken
    local reply = txn:reply({status = 503, headers = {["content-type"] = {"application/json"}},
      body = '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}'})
    return txn:done(reply)
  end
  local h = res.headers or {}
  local route = h["x-chimera-route"] and h["x-chimera-route"][0]
  if status == 200 and route == "real" then return end
  local ctype = h["content-type"] and h["content-type"][0] or "application/json"
  txn:done(txn:reply({status = status, body = res.body or "",
    headers = {["content-type"] = {ctype}}}))
end)
