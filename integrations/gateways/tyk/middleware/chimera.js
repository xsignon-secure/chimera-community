// Chimera for Tyk (JSVM "pre" middleware). Asks Chimera about every MCP request before it is proxied.
//   allowed          -> Tyk proxies to the real server as usual
//   anything else    -> Chimera's reply goes back to the agent (needs approval, refused, or the decoy's answer)
//   Chimera down     -> all requests are refused
var CHIMERA = "http://host.docker.internal:18080";   // your Chimera decision service
var GATEWAY_TOKEN = "REPLACE_WITH_GATEWAY_TOKEN";    // from `chimera gateway-token` (on by default since 2.9.0)

function chimeraHeader(request, name) {
    var v = request.Headers[name];
    return v && v.length ? v[0] : "";
}

var chimeraCheck = new TykJS.TykMiddleware.NewMiddleware({});

chimeraCheck.NewProcessRequest(function (request, session, spec) {
    var body = request.Body || "";
    var res = null;
    try {
        res = JSON.parse(TykMakeHttpRequest(JSON.stringify({
            Method: "POST", Domain: CHIMERA, Resource: "/v1/forward/mcp", Body: body,
            Headers: {
                "Content-Type": "application/json", "X-Chimera-Decoy": "answer",
                "Accept": chimeraHeader(request, "Accept"), "X-Agent-Id": chimeraHeader(request, "X-Agent-Id"),
                "Authorization": chimeraHeader(request, "Authorization"),
                "User-Agent": chimeraHeader(request, "User-Agent"), "X-Chimera-Client-Ip": request.RemoteAddr || "",
                "X-Chimera-Gateway-Token": GATEWAY_TOKEN
            }
        })));
    } catch (e) {
        res = null;
    }
    var code = res ? res.Code : 0;
    if (!code || code >= 500) {
        request.ReturnOverrides.ResponseCode = 503;
        request.ReturnOverrides.ResponseBody =
            '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}';
        request.ReturnOverrides.ResponseHeaders = {"Content-Type": "application/json"};
        return chimeraCheck.ReturnData(request, {});
    }
    var h = res.Headers || {};
    var route = (h["X-Chimera-Route"] || [""])[0];
    if (code === 200 && route === "real") return chimeraCheck.ReturnData(request, {});
    request.ReturnOverrides.ResponseCode = code;
    request.ReturnOverrides.ResponseBody = res.Body;
    request.ReturnOverrides.ResponseHeaders = {
        "Content-Type": (h["Content-Type"] || ["application/json"])[0]
    };
    return chimeraCheck.ReturnData(request, {});
});
