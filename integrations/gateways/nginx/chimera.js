// Chimera for NGINX (njs). Asks Chimera about every MCP request, then lets it through to the real server,
// or answers with Chimera's response (needs approval, refused, or the decoy's answer).
// If Chimera cannot be reached: all requests are refused.
const CHIMERA = 'http://host.docker.internal:18080/v1/decide';  // set to your Chimera decision service
const GATEWAY_TOKEN = 'REPLACE_WITH_GATEWAY_TOKEN';  // from `chimera gateway-token` (on by default since 2.9.0)

async function handle(r) {
    const body = r.requestText || '';
    let d;
    try {
        const res = await ngx.fetch(CHIMERA, {
            method: 'POST', body: body,
            headers: {
                'Content-Type': 'application/json', 'Accept': r.headersIn['Accept'] || '',
                'X-Agent-ID': r.headersIn['X-Agent-ID'] || '', 'Authorization': r.headersIn['Authorization'] || '',
                'User-Agent': r.headersIn['User-Agent'] || '', 'X-Chimera-Client-IP': r.remoteAddress,
                'X-Chimera-Gateway-Token': GATEWAY_TOKEN,
            },
        });
        if (res.status !== 200) throw new Error('chimera status ' + res.status);
        d = await res.json();
        if (!d || ['allow', 'deny', 'hold', 'decoy'].indexOf(d.decision) < 0) throw new Error('invalid decision');
    } catch (e) {
        r.headersOut['Content-Type'] = 'application/json';
        r.return(503, '{"jsonrpc":"2.0","id":null,"error":{"code":-32000,"message":"Security check unavailable: all requests are paused"}}');
        return;
    }
    if (d.decision === 'allow') {
        r.internalRedirect('@real');  // the already-read body is sent on to the real server, streaming kept
        return;
    }
    r.headersOut['Content-Type'] = d.content_type || 'application/json';
    r.return(d.status || 403, d.body);
}

export default {handle};
