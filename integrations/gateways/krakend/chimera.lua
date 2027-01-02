-- Chimera for KrakenD (CE 2.x, Lua backend modifier). Asks Chimera about every MCP request.
--   allowed          -> sent to the real server
--   decoy            -> sent to Chimera's decoy instead
--   anything else    -> refused with Chimera's status and message (needs approval, refused)
--   Chimera down     -> all requests are refused
local CHIMERA = "http://host.docker.internal:18080"   -- your Chimera decision service
local GATEWAY_TOKEN = "REPLACE_WITH_GATEWAY_TOKEN"    -- from `chimera gateway-token` (on by default since 2.9.0)

function chimera_check(req)
  local body = req:body() or ""
  local ok, res = pcall(http_response.new, CHIMERA .. "/v1/forward/mcp", "POST", body, {
    ["Content-Type"] = "application/json", ["X-Chimera-Decoy"] = "route",
    ["Accept"] = req:headers("Accept") or "", ["X-Agent-ID"] = req:headers("X-Agent-Id") or "",
    ["Authorization"] = req:headers("Authorization") or "", ["User-Agent"] = req:headers("User-Agent") or "",
    ["X-Chimera-Gateway-Token"] = GATEWAY_TOKEN,
  })
  local status = ok and res and res:statusCode() or 0
  if status == 0 or status >= 500 then
    custom_error("Security check unavailable: all requests are paused", 503)
  end
  if status == 200 then
    local route = res:headers("X-Chimera-Route")
    if route == "decoy" then
      req:url(CHIMERA .. "/mcp")
      return
    end
    if route == "real" then return end
    return custom_error("Missing Chimera route decision", 503)
  end
  custom_error(res:body() or "refused by Chimera", status)
end
