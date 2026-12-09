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
    cPath = "/"
    try {
        cMatched = oServer.request().matches(0)
        if len(cMatched) > 0 { cPath = cMatched }
    catch
    }

    # Extract real client IP (only trust X-Real-IP / X-Forwarded-For behind trusted proxy)
    cIP = "direct_client"
    if bTrustProxy {
        if oServer.request().has_header("X-Real-IP") {
            cIP = oServer.request().get_header_value("X-Real-IP")
        elseif oServer.request().has_header("X-Forwarded-For")
            aFwd = split(oServer.request().get_header_value("X-Forwarded-For"), ",")
            if len(aFwd) > 0 { cIP = trim(aFwd[1]) }
        }
    elseif oServer.request().has_header("REMOTE_ADDR")
        cIP = oServer.request().get_header_value("REMOTE_ADDR")
    }

    # Rebuild Query String from request parameters
    cQuery = buildQueryString()
    cFullUri = cPath
    if len(cQuery) > 0 { cFullUri += "?" + cQuery }

    # Collect key headers for inspection
    cHeadersText = ""
    aHdrNames = ["User-Agent", "Content-Type", "X-Audit-Mode"]
    for cHName in aHdrNames {
        if oServer.request().has_header(cHName) {
            cHeadersText += cHName + ": " + oServer.request().get_header_value(cHName) + "\n"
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

    # ALLOW -> Forward to protected upstream
    try {
        if cMethod = "GET" {
            oCli = new Client(cUpstreamTarget)
            cResp = oCli.download(cFullUri)
            oServer.response().setStatus(200)
            oServer.setContent(cResp, "application/json")
        else
            cOutCT = "application/json"
            if oServer.request().has_header("Content-Type") {
                cOutCT = oServer.request().get_header_value("Content-Type")
            }
            oCurl = curl_easy_init()
            oCurlHdrs = curl_slist_append(NULL, "Content-Type: " + cOutCT)
            curl_easy_setopt(oCurl, CURLOPT_HTTPHEADER, oCurlHdrs)
            curl_easy_setopt(oCurl, CURLOPT_URL, "http://" + cUpstreamTarget + cFullUri)
            curl_easy_setopt(oCurl, CURLOPT_POST, 1)
            curl_easy_setopt(oCurl, CURLOPT_POSTFIELDS, cPayload)
            cResp = curl_easy_perform_silent(oCurl)
            curl_easy_cleanup(oCurl)
            oServer.response().setStatus(200)
            oServer.setContent(cResp, "application/json")
        }
    catch
        oServer.response().setStatus(502)
        oServer.setContent('{"error":"Upstream unavailable"}', "application/json")
    }
}

func buildQueryString() {
    aKeys = ["f", "p", "q", "id", "page", "limit", "sort", "url", "query", "search", "filter", "user_id", "token"]
    cQ = ""
    for k in aKeys {
        if oServer.request().has_param(k) {
            if len(cQ) > 0 { cQ += "&" }
            cQ += k + "=" + oServer.request().get_param_value(k)
        }
    }
    return cQ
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
        f'</div><h2>Runtime Status</h2><pre>{cStatus}</pre>' +
        f'<h2>Recent Threat Incidents</h2><pre>{cIncidents}</pre></div></body></html>'
    return cHtml
}
