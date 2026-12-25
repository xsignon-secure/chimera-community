local typedefs = require "kong.db.schema.typedefs"
return {
  name = "chimera",
  fields = {
    {protocols = typedefs.protocols_http},
    {config = {type = "record", fields = {
      {url = {type = "string", required = true, default = "http://chimera:8080"}},  -- Chimera decision service
      {timeout_ms = {type = "integer", default = 500}},
    }}},
  },
}
