-- Chimera for Kong (3.x). Asks Chimera about every MCP request in the access phase.
--   allow           -> Kong proxies to the real server as usual
--   anything else   -> Chimera's reply goes back to the agent (needs approval, refused, or the decoy's answer)
--   Chimera down    -> all requests are refused
local http = require "resty.http"
local cjson = require "cjson.safe"

local PAUSED = '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}'

local Chimera = {PRIORITY = 1500, VERSION = "2.1.0"}

function Chimera:access(conf)
  local body = kong.request.get_raw_body()
  if not body then return kong.response.exit(400, "Unable to inspect complete MCP request") end
  local h = kong.request.get_header
  local client = http.new()
  client:set_timeout(conf.timeout_ms)
  local res = client:request_uri(conf.url .. "/v1/decide", {
    method = "POST", body = body,
    headers = {
      ["Content-Type"] = "application/json", ["Accept"] = h("accept") or "",
      ["X-Agent-ID"] = h("x-agent-id") or kong.client.get_consumer() and kong.client.get_consumer().username or "",
      ["Authorization"] = h("authorization") or "", ["User-Agent"] = h("user-agent") or "",
      ["X-Chimera-Client-IP"] = kong.client.get_forwarded_ip(),
      ["X-Chimera-Gateway-Token"] = conf.gateway_token,
    },
  })
  local d = res and res.status == 200 and cjson.decode(res.body)
  if type(d) ~= "table" then
    return kong.response.exit(503, PAUSED, {["Content-Type"] = "application/json"})
  end
  if d.decision == "allow" then return end
  return kong.response.exit(d.status or 403, d.body or "",
    {["Content-Type"] = d.content_type or "application/json"})
end

return Chimera
