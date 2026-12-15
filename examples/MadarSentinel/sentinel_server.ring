/*
* Module: sentinel_server.ring
* Description: Hardened HTTPLib daemon & Reverse Proxy for MadarSentinel.
*              - Internal API: POST /api/inspect, GET /api/status, GET /api/incidents
*              - Protected SOC Dashboard: GET /_sentinel/soc (Secret required)
*              - Optional Reverse Proxy (--upstream 127.0.0.1:3000) forwarding
*                ALLOW traffic and returning 403/TARPIT for threats.
*/

load "httplib.ring"
load "libcurl.ring"
load "jsonlib.ring"
load "sentinel_app.ring"

cSentinelSecret = "madar-sentinel-dev-secret"
nPort           = 8090
cUpstreamTarget = ""
cAiTarget       = ""
bOutboundAi     = false
bTrustProxy     = false
oApp            = NULL
oServer         = NULL

func main() {
    bUseFast = true
    nArgs = len(sysargv)
    for i = 1 to nArgs {
        cArg = lower(trim(sysargv[i]))
        if cArg = "--fast-mode" {
            bUseFast = true
        }
        if cArg = "--full-mode" {
            bUseFast = false
        }
        if cArg = "--trust-proxy" {
            bTrustProxy = true
        }
        if cArg = "--port" and i < nArgs {
            nPort = 0 + sysargv[i + 1]
            if nPort <= 0 { nPort = 8090 }
        }
        if cArg = "--upstream" and i < nArgs {
            cUpstreamTarget = trim(sysargv[i + 1])
            cUpstreamTarget = substr(cUpstreamTarget, "http://", "")
        }
        if cArg = "--outbound-ai" {
            bOutboundAi = true
        }
        if cArg = "--ai-target" and i < nArgs {
            cAiTarget = trim(sysargv[i + 1])
            bOutboundAi = true
        }
    }

    cEnvSecret = trim(sysget("MADAR_SENTINEL_SECRET"))
    if len(cEnvSecret) > 0 {
        cSentinelSecret = cEnvSecret
    else
        ? "[WARNING] MADAR_SENTINEL_SECRET not set! Using dev secret (NOT for production)."
    }

    oApp = new SentinelApp(bUseFast)
    oServer = new Server()

    # Protected Internal Sentinel Endpoints
    oServer.route(:Get,  "/_sentinel/soc",    :handleSocDashboard)
    oServer.route(:Get,  "/api/status",       :handleStatus)
    oServer.route(:Get,  "/api/incidents",    :handleIncidents)
    oServer.route(:Post, "/api/inspect",      :handleInspect)
    oServer.route(:Post, "/api/custom-secret",:handleAddCustomSecret)
    oServer.route(:Post, "/api/policy",       :handleSetPolicy)
    oServer.route(:Get, "/favicon.ico", func { 
                oServer.response().setStatus(204);
                oServer.setContent("", "text/plain") 
                })
    if bOutboundAi and len(cAiTarget) > 0 {
        # OpenAI-compatible Outbound AI Privacy & Injection Proxy (/v1/*)
        oServer.route(:Get,  "/v1/.*", :handleOutboundAiGet)
        oServer.route(:Post, "/v1/.*", :handleOutboundAiPost)
    }
    if len(cUpstreamTarget) > 0 {
        # Reverse Proxy Catch-All for Protected Upstream App (including /)
        oServer.route(:Get,  "/",   :handleProxyGet)
        oServer.route(:Get,  "/.*", :handleProxyGet)
        oServer.route(:Post, "/.*", :handleProxyPost)
    else
        oServer.route(:Get, "/", :handleSocDashboard)
    }

    cModeStr = "full-cognitive (Tier 0 + 1 + 2)"
    if bUseFast { cModeStr = "fast-mode (Tier 0 + Tier 1)" }
    ? "===================================================================="
    ? f"  MadarSentinel Daemon listening on http://127.0.0.1:{nPort}"
    ? f"  Mode: {cModeStr}"
    ? f"  VectorDB Active: {oApp.oRadar.bHasVectorDB} | BaseKB: {oApp.oRadar.baseCount()}"
    ? f"  SOC Dashboard: http://127.0.0.1:{nPort}/_sentinel/soc?secret={cSentinelSecret}"
    if len(cUpstreamTarget) > 0 {
        ? f"  Reverse Proxy Upstream: http://{cUpstreamTarget} (trust-proxy={bTrustProxy})"
    }
    if bOutboundAi and len(cAiTarget) > 0 {
        ? f"  Outbound AI Bodyguard: /v1/* -> {cAiTarget}"
    }
    ? "===================================================================="

    oServer.listen("127.0.0.1", nPort)
}

func handleSocDashboard() {
    if not verifySecretOrQuery() { return }
    cHtml = buildDashboardHTML()
    oServer.response().setStatus(200)
    oServer.setContent(cHtml, "text/html; charset=utf-8")
}

func handleStatus() {
    if not verifySecretOrQuery() { return }
    oServer.response().setStatus(200)
    oServer.setContent(oApp.getStatusJSON(), "application/json")
}

func handleIncidents() {
    if not verifySecretOrQuery() { return }
    oServer.response().setStatus(200)
    oServer.setContent(oApp.getIncidentsJSON(), "application/json")
}

func handleAddCustomSecret() {
    if not verifySecretOrQuery() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json2list(cBody) catch }
    cTerm = trim(getField(aReq, "term", ""))
    if len(cTerm) < 3 {
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Term must be at least 3 characters"}', "application/json")
        return
    }
    oApp.oVault.addCustomSecret(cTerm)
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","custom_secrets_count":' + len(oApp.oVault.aCustomSecrets) + '}', "application/json")
}

func handleSetPolicy() {
    if not verifySecretOrQuery() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json2list(cBody) catch }
    cPol = getField(aReq, "policy", "")
    if not oApp.setPolicyMode(cPol) {
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Invalid policy (use smart-mask, strict-block, audit-only)"}', "application/json")
        return
    }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","policy_mode":"' + oApp.cPolicyMode + '"}', "application/json")
}

func handleInspect() {
    if not verifySecret() { return }

    cBody = trim(oServer.request().body())
    if len(cBody) = 0 {
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Empty request body"}', "application/json")
        return
    }

    aReq = []
    try {
        aReq = json2list(cBody)
    catch
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Malformed JSON payload"}', "application/json")
        return
    }

    cIP          = getField(aReq, "ip", "0.0.0.0")
    cSessionId   = getField(aReq, "session_id", "")
    cMethod      = getField(aReq, "method", "GET")
    cPath        = getField(aReq, "path", "/")
    cHeadersText = getField(aReq, "headers", "")
    cPayload     = getField(aReq, "payload", "")
    nTsNs        = nanotime()

    cVerdictJSON = oApp.inspectRequest(cIP, cSessionId, cMethod, cPath, cHeadersText, cPayload, nTsNs)
    oServer.response().setStatus(200)
    oServer.setContent(cVerdictJSON, "application/json")
}

func handleProxyGet() {
    handleProxyCommon("GET", "")
}

func handleProxyPost() {
    cBody = oServer.request().body()
    handleProxyCommon("POST", cBody)
}

func handleProxyCommon(cMethod, cPayload) {
    oReq = oServer.request()

    cPath = oReq.path()
    if len(cPath) = 0 {
        cPath = "/"
        try {
            cMatched = oReq.matches(0)
            if len(cMatched) > 0 { cPath = cMatched }
        catch
        }
    }

    # Extract real client IP natively; only override with proxy headers when --trust-proxy is enabled
    cIP = oReq.remote_addr()
    if len(cIP) = 0 { cIP = "0.0.0.0" }
    if bTrustProxy {
        if oReq.has_header("X-Real-IP") {
            cIP = oReq.get_header_value("X-Real-IP")
        elseif oReq.has_header("X-Forwarded-For")
            aFwd = split(oReq.get_header_value("X-Forwarded-For"), ",")
            if len(aFwd) > 0 { cIP = trim(aFwd[1]) }
        }
    }

    # Full arbitrary URI + query string from native Request::target() / raw_query()
    cFullUri = oReq.target()
    if len(cFullUri) = 0 {
        cQuery = oReq.raw_query()
        cFullUri = cPath
        if len(cQuery) > 0 { cFullUri += "?" + cQuery }
    }

    # Collect all incoming headers for Tier 0 inspection (capped at 8192 bytes)
    cHeadersText = ""
    nMaxHdrBytes = 8192
    aHdrs = oReq.headers()
    for aPair in aHdrs {
        if islist(aPair) and len(aPair) >= 2 {
            cLine = aPair[1] + ": " + aPair[2] + "\n"
            if len(cHeadersText) + len(cLine) <= nMaxHdrBytes {
                cHeadersText += cLine
            else
                exit
            }
        }
    }

    aVerdict = oApp.inspectDetailed(cIP, cIP, cMethod, cFullUri, cHeadersText, cPayload, nanotime())
    cVerdict = aVerdict[1]

    if cVerdict = "BLOCK" {
        oServer.response().setStatus(403)
        oServer.setContent('{"error":"Blocked by MadarSentinel","category":"' + aVerdict[3] + '"}', "application/json")
        return
    }
    if cVerdict = "TARPIT" {
        oServer.response().setStatus(aVerdict[6])
        oServer.setContent(aVerdict[5], "application/json")
        return
    }

    # ALLOW -> Forward to protected upstream preserving status and content-type
    try {
        oCli = new Client(cUpstreamTarget)
        if cMethod = "GET" {
            oRes = oCli.get_response(cFullUri)
        else
            cOutCT = "application/json"
            if oReq.has_header("Content-Type") {
                cOutCT = oReq.get_header_value("Content-Type")
            }
            oRes = oCli.post_response(cFullUri, cPayload, cOutCT)
        }
        if oRes.is_valid() {
            nUpStatus = oRes.status()
            if nUpStatus <= 0 { nUpStatus = 200 }
            cRespCT = oRes.get_header_value("Content-Type")
            if len(cRespCT) = 0 { cRespCT = "application/json" }
            oServer.response().setStatus(nUpStatus)
            oServer.setContent(oRes.body(), cRespCT)
        else
            oServer.response().setStatus(502)
            oServer.setContent('{"error":"Upstream unavailable"}', "application/json")
        }
    catch
        oServer.response().setStatus(502)
        oServer.setContent('{"error":"Upstream unavailable"}', "application/json")
    }
}

func verifySecret() {
    if oServer.request().has_header("X-Sentinel-Secret") {
        if oServer.request().get_header_value("X-Sentinel-Secret") = cSentinelSecret {
            return true
        }
    }
    if oServer.request().has_header("Authorization") {
        if oServer.request().get_header_value("Authorization") = "Bearer " + cSentinelSecret {
            return true
        }
    }
    oServer.response().setStatus(401)
    oServer.setContent('{"status":"error","message":"Unauthorized: Missing or invalid secret"}', "application/json")
    return false
}

func verifySecretOrQuery() {
    if oServer.request().has_param("secret") {
        if oServer.request().get_param_value("secret") = cSentinelSecret {
            return true
        }
    }
    return verifySecret()
}

func getField(aMap, cKey, cDefault) {
    if islist(aMap) {
        for aPair in aMap {
            if islist(aPair) and len(aPair) >= 2 and aPair[1] = cKey {
                return "" + aPair[2]
            }
        }
    }
    return cDefault
}

func handleOutboundAiGet() {
    handleOutboundAiCommon("GET", "")
}

func handleOutboundAiPost() {
    cBody = oServer.request().body()
    handleOutboundAiCommon("POST", cBody)
}

/*
# Function: handleOutboundAiCommon
# Description: Outbound AI Privacy Proxy (/v1/*). Redacts local secrets/PII
#              before forwarding to cloud AI, inspects response, and re-hydrates.
*/
func handleOutboundAiCommon(cMethod, cPayload) {
    oReq = oServer.request()
    cFullUri = oReq.target()
    if len(cFullUri) = 0 { cFullUri = oReq.path() }
    if len(cFullUri) = 0 { cFullUri = "/v1/chat/completions" }

    cSessionId = oReq.remote_addr()
    if oReq.has_header("X-Sentinel-Session") {
        cSessionId = oReq.get_header_value("X-Sentinel-Session")
    }
    if len(cSessionId) = 0 { cSessionId = "default" }

    # 1. Redact outbound prompt secrets/PII (strict zero-secret-logging)
    cRedactedPayload = cPayload
    bWantsStream = false
    if len(cPayload) > 0 {
        aRed = oApp.oVault.redact(cPayload, cSessionId)
        if aRed[2] > 0 {
            if oApp.cPolicyMode = "strict-block" {
                oApp.recordRedaction(aRed[2], aRed[3])
                oServer.response().setStatus(403)
                oServer.setContent('{"error":"Blocked by MadarSentinel (strict-block): Sensitive secret detected in outbound prompt"}', "application/json")
                return
            elseif oApp.cPolicyMode = "smart-mask"
                cRedactedPayload = aRed[1]
                oApp.recordRedaction(aRed[2], aRed[3])
            else
                # audit-only: record count/category without modifying payload
                oApp.recordRedaction(aRed[2], aRed[3])
            }
        }
        if substr(cRedactedPayload, '"stream":true') > 0 or substr(cRedactedPayload, '"stream": true') > 0 {
            bWantsStream = true
            cRedactedPayload = substr(cRedactedPayload, '"stream":true', '"stream":false')
            cRedactedPayload = substr(cRedactedPayload, '"stream": true', '"stream": false')
        }
    }

    # 2. Forward redacted request to AI target
    cAuthHdr = ""
    if oReq.has_header("Authorization") {
        cAuthHdr = oReq.get_header_value("Authorization")
    }
    cOutCT = "application/json"
    if oReq.has_header("Content-Type") {
        cOutCT = oReq.get_header_value("Content-Type")
    }

    nRespStatus = 200
    cRespCT     = "application/json"
    cRespBody   = ""
    bOk         = false

    try {
        if left(lower(cAiTarget), 8) = "https://" {
            # Cross-platform HTTPS forwarding via libcurl
            oCurl = curl_easy_init()
            oHdrs = curl_slist_append(NULL, "Content-Type: " + cOutCT)
            if len(cAuthHdr) > 0 {
                oHdrs = curl_slist_append(oHdrs, "Authorization: " + cAuthHdr)
            }
            cUrl = cAiTarget
            if right(cUrl, 1) = "/" and left(cFullUri, 1) = "/" {
                cUrl = left(cUrl, len(cUrl) - 1)
            }
            curl_easy_setopt(oCurl, CURLOPT_HTTPHEADER, oHdrs)
            curl_easy_setopt(oCurl, CURLOPT_URL, cUrl + cFullUri)
            curl_easy_setopt(oCurl, CURLOPT_TIMEOUT, 60)
            if cMethod = "POST" {
                curl_easy_setopt(oCurl, CURLOPT_POST, 1)
                curl_easy_setopt(oCurl, CURLOPT_POSTFIELDS, cRedactedPayload)
            }
            cRespBody = curl_easy_perform_silent(oCurl)
            curl_slist_free_all(oHdrs)
            curl_easy_cleanup(oCurl)
            bOk = true
        else
            # Local/HTTP forwarding via native RingHTTPLib Client
            cHostPort = substr(cAiTarget, "http://", "")
            if right(cHostPort, 1) = "/" { cHostPort = left(cHostPort, len(cHostPort) - 1) }
            oCli = new Client(cHostPort)
            if substr(lower(cAuthHdr), "bearer ") = 1 {
                oCli.set_bearer_token_auth(trim(substr(cAuthHdr, 8)))
            }
            if cMethod = "GET" {
                oRes = oCli.get_response(cFullUri)
            else
                oRes = oCli.post_response(cFullUri, cRedactedPayload, cOutCT)
            }
            if oRes.is_valid() {
                nRespStatus = oRes.status()
                if nRespStatus <= 0 { nRespStatus = 200 }
                cCT = oRes.get_header_value("Content-Type")
                if len(cCT) > 0 { cRespCT = cCT }
                cRespBody = oRes.body()
                bOk = true
            }
        }
    catch
        bOk = false
    }

    if not bOk {
        oServer.response().setStatus(502)
        oServer.setContent('{"error":"AI upstream unavailable"}', "application/json")
        return
    }

    # 3. Inspect inbound AI response for control-token / HTML injection
    if substr(lower(cRespCT), "text/html") > 0 {
        aCleaned = oApp.oHtmlSanitizer.clean(cRespBody)
        cRespBody = aCleaned[1]
        if aCleaned[2] { oApp.recordInjectionCleaned(cFullUri, aCleaned[3]) }
    else
        cSan = oApp.oSanitizer.sanitizeText(cRespBody)
        if cSan != cRespBody {
            oApp.recordInjectionCleaned(cFullUri, ["CONTROL_TOKEN_IN_AI_RESP"])
            cRespBody = cSan
        }
    }

    # 4. Re-hydrate local placeholders back to original secrets (JSON-escaped for JSON responses)
    bIsJsonResp = (substr(lower(cRespCT), "application/json") > 0)
    cFinalBody = oApp.oVault.rehydrate(cRespBody, cSessionId, bIsJsonResp)
    if bWantsStream and nRespStatus >= 200 and nRespStatus < 300 {
        # Convert OpenAI completion JSON ("message" -> "delta") for OpenAI SDK / Cursor streaming
        cStreamChunk = substr(cFinalBody, '"message":', '"delta":')
        cStreamChunk = substr(cStreamChunk, '"message" :', '"delta":')
        cStreamChunk = substr(cStreamChunk, '"chat.completion"', '"chat.completion.chunk"')
        cLF = char(10)
        cStreamChunk = substr(cStreamChunk, char(13), "")
        cStreamChunk = substr(cStreamChunk, cLF, " ")
        cFinalBody = "data: " + cStreamChunk + cLF + cLF + "data: [DONE]" + cLF + cLF
        cRespCT = "text/event-stream; charset=utf-8"
    }
    oServer.response().setStatus(nRespStatus)
    oServer.setContent(cFinalBody, cRespCT)
}

func buildDashboardHTML() {
    cStatus = oApp.getStatusJSON()
    cIncidents = oApp.getIncidentsJSON()
    cBaseUrl = f"http://127.0.0.1:{nPort}/v1"
    cMcpJson = '{"mcpServers":{"madar-sentinel":{"command":"ring","args":["examples/MadarSentinel/mcp/mcp_guard.ring","--policy","smart-mask"]}}}'
    cHtml = '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>MadarSentinel SOC Dashboard</title>' +
        '<style>body{font-family:system-ui,sans-serif;background:#0b1120;color:#e2e8f0;margin:0;padding:24px;}' +
        '.card{background:#1e293b;border:1px solid #334155;border-radius:12px;padding:24px;max-width:1040px;margin:0 auto 20px;}' +
        'h1,h2,h3{margin-top:0;color:#38bdf8;}.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:12px;margin:16px 0;}' +
        '.stat{background:#0f172a;padding:14px;border-radius:8px;border:1px solid #334155;}' +
        '.stat-label{font-size:12px;color:#94a3b8;}.stat-val{font-size:22px;font-weight:700;color:#38bdf8;margin-top:4px;}' +
        '.row{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:12px 0;}' +
        'input[type=text]{background:#0f172a;color:#e2e8f0;border:1px solid #475569;border-radius:8px;padding:8px 12px;flex:1;min-width:220px;}' +
        'button{background:#0284c7;color:#fff;border:none;border-radius:8px;padding:8px 14px;cursor:pointer;font-weight:600;}' +
        'button:hover{background:#0369a1;}button.active{background:#10b981;}button.warn{background:#ef4444;}' +
        'pre{background:#0f172a;padding:14px;border-radius:8px;overflow-x:auto;color:#34d399;font-size:13px;}</style></head><body>' +
        '<div class="card"><h1>MadarSentinel - Autonomous AI Firewall (Live SOC)</h1>' +
        '<div class="row"><span><strong>Protection Policy:</strong></span>' +
        '<button id="btn-smart-mask" onclick="setPolicy(' + "'" + 'smart-mask' + "'" + ')">Smart Mask</button>' +
        '<button id="btn-strict-block" onclick="setPolicy(' + "'" + 'strict-block' + "'" + ')">Strict Block</button>' +
        '<button id="btn-audit-only" onclick="setPolicy(' + "'" + 'audit-only' + "'" + ')">Audit Only</button>' +
        '<span id="policy-msg" style="color:#94a3b8;font-size:13px;"></span></div>' +
        '<div class="grid">' +
        f'<div class="stat"><div class="stat-label">Total Requests</div><div class="stat-val" id="s-total">{oApp.nTotalReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Allowed</div><div class="stat-val" id="s-allow">{oApp.nAllowedReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Tarpit Trapped</div><div class="stat-val" id="s-tarpit">{oApp.nTarpitReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Blocked</div><div class="stat-val" id="s-block">{oApp.nBlockedReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Secrets Redacted</div><div class="stat-val" id="s-redact">{oApp.nSecretsRedacted}</div></div>' +
        f'<div class="stat"><div class="stat-label">Injections Cleaned</div><div class="stat-val" id="s-inj">{oApp.nInjectionsCleaned}</div></div>' +
        '</div>' +
        '<h3>Custom Secret Keywords (Zero-Secret-Logging Vault)</h3>' +
        '<div class="row"><input type="text" id="custom-term" placeholder="Enter company, project, or client name to auto-redact...">' +
        '<button onclick="addCustomSecret()">Add Secret</button>' +
        f'<span id="custom-count" style="color:#34d399;font-size:13px;">Active custom terms: {len(oApp.oVault.aCustomSecrets)}</span></div>' +
        '</div>' +
        '<div class="card"><h2>Connect Your Tools in 10 Seconds</h2>' +
        '<p style="color:#94a3b8;font-size:14px;">Point Cursor, VS Code Continue, OpenWebUI, or OpenAI SDK to your local AI Bodyguard:</p>' +
        f'<div class="row"><pre id="env-cmd" style="flex:1;margin:0;">OPENAI_BASE_URL={cBaseUrl}</pre>' +
        '<button onclick="copyText(' + "'" + 'env-cmd' + "'" + ',this)">Copy Base URL</button></div>' +
        '<p style="color:#94a3b8;font-size:14px;margin-top:14px;">Claude Desktop / Cursor MCP Config (<code>mcp_guard.ring</code>):</p>' +
        f'<div class="row"><pre id="mcp-cfg" style="flex:1;margin:0;">{cMcpJson}</pre>' +
        '<button onclick="copyText(' + "'" + 'mcp-cfg' + "'" + ',this)">Copy MCP JSON</button></div></div>' +
        '<div class="card"><h2>Runtime Status</h2><pre id="status-pre">' + cStatus + '</pre>' +
        '<h2>Recent Threat & Redaction Events</h2><pre id="inc-pre">' + cIncidents + '</pre></div>' +
        '<script>' +
        'const qSec=new URLSearchParams(location.search).get("secret")||"";' +
        'function apiUrl(p){return p+(qSec?"?secret="+encodeURIComponent(qSec):"");}' +
        'function copyText(id,btn){const t=document.getElementById(id).textContent;navigator.clipboard.writeText(t).then(()=>{const o=btn.textContent;btn.textContent="Copied!";setTimeout(()=>btn.textContent=o,1500);});}' +
        'function highlightPolicy(m){["smart-mask","strict-block","audit-only"].forEach(k=>{const b=document.getElementById("btn-"+k);if(b)b.className=(k===m?"active":"");});}' +
        'async function setPolicy(m){const r=await fetch(apiUrl("/api/policy"),{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({policy:m})});if(r.ok){const d=await r.json();highlightPolicy(d.policy_mode);document.getElementById("policy-msg").textContent="Active: "+d.policy_mode;}}' +
        'async function addCustomSecret(){const inp=document.getElementById("custom-term");const term=inp.value.trim();if(term.length<3)return;const r=await fetch(apiUrl("/api/custom-secret"),{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({term})});if(r.ok){const d=await r.json();inp.value="";document.getElementById("custom-count").textContent="Active custom terms: "+d.custom_secrets_count;}}' +
        'async function refreshSOC(){try{const [sR,iR]=await Promise.all([fetch(apiUrl("/api/status")),fetch(apiUrl("/api/incidents"))]);if(sR.ok){const s=await sR.json();document.getElementById("s-total").textContent=s.total_requests;document.getElementById("s-allow").textContent=s.allowed;document.getElementById("s-tarpit").textContent=s.tarpit;document.getElementById("s-block").textContent=s.blocked;document.getElementById("s-redact").textContent=s.secrets_redacted;document.getElementById("s-inj").textContent=s.injections_cleaned;document.getElementById("custom-count").textContent="Active custom terms: "+s.custom_secrets_count;highlightPolicy(s.policy_mode);document.getElementById("status-pre").textContent=JSON.stringify(s,null,2);}if(iR.ok){const inc=await iR.json();document.getElementById("inc-pre").textContent=JSON.stringify(inc,null,2);}}catch(e){}}' +
        'highlightPolicy("' + oApp.cPolicyMode + '");setInterval(refreshSOC,2000);' +
        '</script></body></html>'
    return cHtml
}
