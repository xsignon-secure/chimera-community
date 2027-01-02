local typedefs = require "kong.db.schema.typedefs"
return {
  name = "chimera",
  fields = {
    {protocols = typedefs.protocols_http},
    {config = {type = "record", fields = {
      {url = {type = "string", required = true, default = "http://chimera:8080"}},  -- Chimera decision service
      {timeout_ms = {type = "integer", default = 500}},
      -- `chimera gateway-token`: proves to Camoy that the question comes from this gateway (on by default since 2.9.0)
      {gateway_token = {type = "string", required = false, referenceable = true}},  -- may be a {vault://...} reference
    }}},
  },
}
