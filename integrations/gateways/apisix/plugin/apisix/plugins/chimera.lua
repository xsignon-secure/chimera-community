-- Chimera for Apache APISIX (3.x). Asks Chimera about every MCP request in the access phase.
--   allow           -> APISIX proxies to the real server as usual
--   anything else   -> Chimera's reply goes back to the agent (needs approval, refused, or the decoy's answer)
--   Chimera down    -> all requests are refused
local core = require("apisix.core")
local http = require("resty.http")

local PAUSED = '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}'

local schema = {
  type = "object",
  properties = {url = {type = "string"}, timeout_ms = {type = "integer", default = 500},
                -- `chimera gateway-token` (on by default since 2.9.0)
                gateway_token = {type = "string", default = ""}},
  required = {"url"},
}
local _M = {version = 0.1, priority = 2600, name = "chimera", schema = schema}

function _M.check_schema(conf) return core.schema.check(schema, conf) end

function _M.access(conf, ctx)
  local body = core.request.get_body(524288, ctx)
  if not body and ctx.var.request_method == "POST" then return 400, "Unable to inspect MCP request body" end
  body = body or ""
  local function h(n) return core.request.header(ctx, n) or "" end
  local client = http.new()
  client:set_timeout(conf.timeout_ms)
  local res = client:request_uri(conf.url .. "/v1/decide", {
    method = "POST", body = body,
    headers = {["Content-Type"] = "application/json", ["Accept"] = h("accept"), ["X-Agent-ID"] = h("x-agent-id"),
               ["Authorization"] = h("authorization"), ["User-Agent"] = h("user-agent"),
               ["X-Chimera-Client-IP"] = core.request.get_remote_client_ip(ctx),
               ["X-Chimera-Gateway-Token"] = conf.gateway_token ~= "" and conf.gateway_token or nil},
  })
  local d = res and res.status == 200 and core.json.decode(res.body)
  if type(d) ~= "table" then
    core.response.set_header("Content-Type", "application/json")
    return 503, PAUSED
  end
  if d.decision == "allow" then return end
  core.response.set_header("Content-Type", d.content_type or "application/json")
  return d.status or 403, d.body or ""
end

return _M
