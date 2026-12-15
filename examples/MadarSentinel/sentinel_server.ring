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
    oServer.route(:Get,  "/_sentinel/soc", :handleSocDashboard)
    oServer.route(:Get,  "/api/status",    :handleStatus)
    oServer.route(:Get,  "/api/incidents", :handleIncidents)
    oServer.route(:Post, "/api/inspect",   :handleInspect)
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
    if not verifySecret() { return }
    oServer.response().setStatus(200)
    oServer.setContent(oApp.getStatusJSON(), "application/json")
}

func handleIncidents() {
    if not verifySecret() { return }
    oServer.response().setStatus(200)
    oServer.setContent(oApp.getIncidentsJSON(), "application/json")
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
        cRedactedPayload = aRed[1]
        if aRed[2] > 0 {
            oApp.recordRedaction(aRed[2], aRed[3])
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
        cLF = char(10)
        cFinalBody = "data: " + cFinalBody + cLF + cLF + "data: [DONE]" + cLF + cLF
        cRespCT = "text/event-stream; charset=utf-8"
    }
    oServer.response().setStatus(nRespStatus)
    oServer.setContent(cFinalBody, cRespCT)
}

func buildDashboardHTML() {
    cStatus = oApp.getStatusJSON()
    cIncidents = oApp.getIncidentsJSON()
    cHtml = '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>MadarSentinel SOC Dashboard</title>' +
        '<meta http-equiv="refresh" content="3">' +
        '<style>body{font-family:system-ui,sans-serif;background:#0b1120;color:#e2e8f0;margin:0;padding:24px;}' +
        '.card{background:#1e293b;border:1px solid #334155;border-radius:12px;padding:24px;max-width:960px;margin:0 auto;}' +
        'h1,h2{margin-top:0;color:#38bdf8;}.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;margin:16px 0;}' +
        '.stat{background:#0f172a;padding:14px;border-radius:8px;border:1px solid #334155;}' +
        '.stat-label{font-size:12px;color:#94a3b8;}.stat-val{font-size:22px;font-weight:700;color:#38bdf8;margin-top:4px;}' +
        'pre{background:#0f172a;padding:14px;border-radius:8px;overflow-x:auto;color:#34d399;font-size:13px;}</style></head><body>' +
        '<div class="card"><h1>MadarSentinel - Autonomous API Firewall (Live SOC)</h1><div class="grid">' +
        f'<div class="stat"><div class="stat-label">Total Requests</div><div class="stat-val">{oApp.nTotalReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Allowed</div><div class="stat-val">{oApp.nAllowedReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Tarpit Trapped</div><div class="stat-val">{oApp.nTarpitReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Blocked</div><div class="stat-val">{oApp.nBlockedReqs}</div></div>' +
        f'<div class="stat"><div class="stat-label">Secrets Redacted</div><div class="stat-val">{oApp.nSecretsRedacted}</div></div>' +
        f'<div class="stat"><div class="stat-label">Injections Cleaned</div><div class="stat-val">{oApp.nInjectionsCleaned}</div></div>' +
        f'</div><h2>Runtime Status</h2><pre>{cStatus}</pre>' +
        f'<h2>Recent Threat Incidents</h2><pre>{cIncidents}</pre></div></body></html>'
    return cHtml
}
