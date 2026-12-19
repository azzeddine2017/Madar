/*
* Entrypoint: aegis_server.ring
* Description: Live Reverse Proxy, Event Ingestor, and War-Room SOC Server
*              for MadarAegis using RingHTTPLib + libcurl.
*              Usage: ring aegis_server.ring [--port 8095] [--upstream 127.0.0.1:3000] [--llm]
*/

load "httplib.ring"
load "libcurl.ring"
load "simplejson.ring"
load "madar_ai.ring"
load "aegis_app.ring"

nPort           = 8095
cAegisSecret    = "madar-aegis-dev-secret"
cUpstreamTarget = ""
cTopoPath       = "aegis_topology.json"
cStatePath      = "data/aegis_state.json"
cLlmPath        = ""
oApp            = NULL
oServer         = NULL

func main() {
    cEnvSec = trim(sysget("MADAR_AEGIS_SECRET"))
    if len(cEnvSec) > 0 {
        cAegisSecret = cEnvSec
    else
        ? "[WARNING] MADAR_AEGIS_SECRET not set! Using dev secret (NOT for production)."
    }
    nArgs = len(sysargv)
    for i = 1 to nArgs {
        cArg = lower(trim(sysargv[i]))
        if cArg = "--port" and i < nArgs {
            nPort = 0 + sysargv[i + 1]
            if nPort <= 0 { nPort = 8095 }
        }
        if cArg = "--upstream" and i < nArgs {
            cUpstreamTarget = trim(sysargv[i + 1])
            cUpstreamTarget = substr(cUpstreamTarget, "http://", "")
        }
        if cArg = "--topology" and i < nArgs {
            cTopoPath = trim(sysargv[i + 1])
        }
        if cArg = "--state" and i < nArgs {
            cStatePath = trim(sysargv[i + 1])
        }
        if cArg = "--llm" {
            cLlmPath = discoverCarrierModel()
        }
    }

    oApp = new MadarAegisApp(cLlmPath, cStatePath)
    if fexists(cTopoPath) {
        oApp.initFromEnvironment(cTopoPath, ".")
    else
        oApp.seedDefaultTopology()
        oApp.initFromEnvironment("", ".")
    }

    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)

    oServer = new Server()
    oServer.route(:Get,  "/_aegis/soc",     :handleSocDashboard)
    oServer.route(:Get,  "/_aegis/status",  :handleStatus)
    oServer.route(:Post, "/_aegis/ingest",  :handleIngest)
    oServer.route(:Post, "/_aegis/copilot", :handleCopilot)
    oServer.route(:Get,  "/favicon.ico", func {
        oServer.response().setStatus(204)
        oServer.setContent("", "text/plain")
    })

    if len(cUpstreamTarget) > 0 {
        oServer.route(:Get,  "/",   :handleProxyGet)
        oServer.route(:Get,  "/.*", :handleProxyGet)
        oServer.route(:Post, "/.*", :handleProxyPost)
    else
        oServer.route(:Get, "/", :handleSocDashboard)
    }

    ? "===================================================================="
    ? f"  MadarAegis Guardian Server listening on http://127.0.0.1:{nPort}"
    ? f"  War-Room SOC: http://127.0.0.1:{nPort}/_aegis/soc?secret={cAegisSecret}"
    ? f"  Ingest API:   http://127.0.0.1:{nPort}/_aegis/ingest (Header: X-Aegis-Secret)"
    ? f"  M1 Nodes: {len(oApp.oM1.aNodes)} | ImmunityTickets: {len(aTickets)}"
    if len(cUpstreamTarget) > 0 {
        ? f"  Reverse Proxy Upstream: http://{cUpstreamTarget}"
    }
    ? "===================================================================="

    oServer.listen("127.0.0.1", nPort)
}

func verifyAegisSecret() {
    oReq = oServer.request()
    if oReq.has_header("X-Aegis-Secret") {
        if trim(oReq.get_header_value("X-Aegis-Secret")) = cAegisSecret {
            return true
        }
    }
    if oReq.has_header("Authorization") {
        if trim(oReq.get_header_value("Authorization")) = "Bearer " + cAegisSecret {
            return true
        }
    }
    if oReq.has_param("secret") {
        if trim(oReq.get_param_value("secret")) = cAegisSecret {
            return true
        }
    }
    oServer.response().setStatus(401)
    oServer.setContent('{"status":"error","message":"Unauthorized: valid X-Aegis-Secret, Bearer token, or ?secret= required"}', "application/json")
    return false
}

func handleSocDashboard() {
    if not verifyAegisSecret() { return }
    cHtml = buildWarRoomHTML()
    oServer.response().setStatus(200)
    oServer.setContent(cHtml, "text/html; charset=utf-8")
}

func handleStatus() {
    if not verifyAegisSecret() { return }
    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)
    cJson = '{"status":"ok","nodes":' + len(oApp.oM1.aNodes) +
            ',"edges":' + len(oApp.oM1.aEdges) +
            ',"shadow_edges":' + len(oApp.oM1.getShadowEdges()) +
            ',"immunity_tickets":' + len(aTickets) +
            ',"trapped_sessions":' + len(oApp.oM5.oShadowRouter.aTrappedSessions) +
            ',"applied_gates":' + len(oApp.oM6.aAppliedGates) +
            ',"episodes":' + oApp.oM2.oMemory.count() + '}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleIngest() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    if not islist(aReq) {
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Invalid JSON"}', "application/json")
        return
    }
    cSess   = getJsonStr(aReq, "session_id", "S_INGEST")
    cSrc    = getJsonStr(aReq, "source_node", "public_api")
    cEp     = getJsonStr(aReq, "endpoint", "/ingest")
    cPay    = getJsonStr(aReq, "payload", "")
    nLat    = getJsonNum(aReq, "latency_ms", 12.0)
    bErr    = (getJsonNum(aReq, "is_error", 0) = 1)

    oRes = oApp.ingestTelemetry(cSess, cSrc, cEp, cPay, nLat, bErr)
    oApp.savePersistentState()
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","zone":"' + oRes[:zone] + '","action":"' + oRes[:action] + '"}', "application/json")
}

func handleCopilot() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    cCmd  = getJsonStr(aReq, "command", "help")
    bConf = (getJsonNum(aReq, "confirm", 0) = 1)
    oRes  = oApp.oM6.handleCommand(cCmd, bConf)
    oApp.savePersistentState()
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","message":"' + escJsonStr(oRes[:message]) + '"}', "application/json")
}

func handleProxyGet() {
    handleProxyCommon("GET", "")
}

func handleProxyPost() {
    handleProxyCommon("POST", oServer.request().body())
}

func handleProxyCommon(cMethod, cPayload) {
    oReq  = oServer.request()
    cPath = oReq.path()
    if len(cPath) = 0 { cPath = "/" }

    cFullUri = oReq.target()
    if len(cFullUri) = 0 {
        cQuery = oReq.raw_query()
        cFullUri = cPath
        if len(cQuery) > 0 { cFullUri += "?" + cQuery }
    }

    cIP = oReq.remote_addr()
    if len(cIP) = 0 { cIP = "127.0.0.1" }
    cSess = cIP
    if oReq.has_header("X-Session-Id") {
        cSessHdr = trim(oReq.get_header_value("X-Session-Id"))
        if len(cSessHdr) > 0 { cSess = cSessHdr }
    }

    cTargetNode = oApp.mapEndpointToNode(cPath)
    if oApp.oDiscover != NULL {
        oApp.oDiscover.observeRuntimeTraffic(oApp.oM1, "public_api", cTargetNode, "PROXY_" + cMethod)
    }

    cInspectPay = cMethod + " " + cFullUri + " " + cPayload
    oRes = oApp.processEvent(cSess, cPath, cInspectPay, 10.0, false, cTargetNode)

    if oRes[:shadow] != NULL {
        oApp.savePersistentState()
        oServer.response().setStatus(oRes[:shadow][:status])
        oServer.setContent(oRes[:shadow][:body], "application/json")
        return
    }

    # Forward exact URI + query string to real upstream preserving status & Content-Type
    try {
        oCli = new Client(cUpstreamTarget)
        if cMethod = "GET" {
            oUpRes = oCli.get_response(cFullUri)
        else
            cOutCT = "application/json"
            if oReq.has_header("Content-Type") {
                cOutCT = oReq.get_header_value("Content-Type")
            }
            oUpRes = oCli.post_response(cFullUri, cPayload, cOutCT)
        }
        if oUpRes.is_valid() {
            nUpStatus = oUpRes.status()
            if nUpStatus <= 0 { nUpStatus = 200 }
            cRespCT = oUpRes.get_header_value("Content-Type")
            if len(cRespCT) = 0 { cRespCT = "application/json" }
            cRespBody = oUpRes.body()

            # Feed 4xx/5xx error telemetry into M3 ORACLE momentum
            if nUpStatus >= 400 {
                oApp.oM3.observeEvent(cSess, cPath, cFullUri, 15.0, true, ["ORACLE_PROBING"], false, oApp.oM1, cTargetNode)
            }

            oLeak = oApp.inspectOutbound(cSess, cRespBody)
            if oLeak[:leaked] {
                oApp.savePersistentState()
                oServer.response().setStatus(403)
                oServer.setContent('{"status":"blocked","reason":"CANARY_LEAK_DETECTED"}', "application/json")
                return
            }
            oServer.response().setStatus(nUpStatus)
            oServer.setContent(cRespBody, cRespCT)
        else
            oServer.response().setStatus(502)
            oServer.setContent('{"status":"error","message":"Upstream unavailable"}', "application/json")
        }
    catch
        oServer.response().setStatus(502)
        oServer.setContent('{"status":"error","message":"Upstream unavailable"}', "application/json")
    }
}

func buildWarRoomHTML() {
    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)
    cTicketHtml = ""
    for oT in aTickets {
        cTicketHtml += "<li><b>" + escapeHtml(oT[:ticket_id]) + "</b> [" + escapeHtml(oT[:severity]) + "] " + escapeHtml(oT[:target]) + " &rarr; Missing Gate: <code>" + escapeHtml(oT[:missing_m1_gate]) + "</code></li>"
    }
    if cTicketHtml = "" { cTicketHtml = "<li>None detected (Topology hardened)</li>" }

    cBriefHtml = ""
    for cB in oApp.aBriefings {
        cBriefHtml += "<li><code>" + escapeHtml(cB) + "</code></li>"
    }
    if cBriefHtml = "" { cBriefHtml = "<li>No active incidents.</li>" }

    return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>MadarAegis War-Room</title>' +
           '<style>body{font-family:system-ui,sans-serif;background:#0d1117;color:#c9d1d9;margin:24px;}' +
           '.card{background:#161b22;border:1px solid #30363d;border-radius:8px;padding:16px;margin-bottom:16px;}' +
           'h1,h2{color:#58a6ff;margin-top:0;}code{background:#21262d;padding:2px 6px;border-radius:4px;}' +
           'input,button{padding:8px;border-radius:6px;border:1px solid #30363d;background:#0d1117;color:#fff;}' +
           'button{background:#238636;cursor:pointer;}</style></head><body>' +
           '<h1>MadarAegis — Autonomous War-Room</h1>' +
           '<div class="card"><h2>System Telemetry</h2>' +
           '<p>Nodes: <b>' + len(oApp.oM1.aNodes) + '</b> | Edges: <b>' + len(oApp.oM1.aEdges) +
           '</b> | Trapped Sessions: <b>' + len(oApp.oM5.oShadowRouter.aTrappedSessions) +
           '</b> | Applied Gates: <b>' + len(oApp.oM6.aAppliedGates) + '</b></p></div>' +
           '<div class="card"><h2>ImmunityTickets</h2><ul>' + cTicketHtml + '</ul></div>' +
           '<div class="card"><h2>Recent War-Room Briefings</h2><ul>' + cBriefHtml + '</ul></div>' +
           '<div class="card"><h2>[M6] Sysadmin Copilot</h2>' +
           '<input id="cmd" style="width:70%" placeholder="e.g. self-audit, what-if fetch_url -> exec_shell, apply gate IMM-1"/> ' +
           '<button onclick="runCmd(false)">Run</button> <button onclick="runCmd(true)">Confirm</button>' +
           '<pre id="out" style="margin-top:12px;white-space:pre-wrap;"></pre></div>' +
           '<script>const sec=new URLSearchParams(location.search).get("secret")||"";async function runCmd(c){const r=await fetch("/_aegis/copilot?secret="+encodeURIComponent(sec),{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({command:document.getElementById("cmd").value,confirm:c?1:0})});const j=await r.json();document.getElementById("out").textContent=j.message;}</script>' +
           '</body></html>'
}

func escapeHtml(cStr) {
    if not isstring(cStr) { return "" }
    cOut = substr(cStr, "&", "&amp;")
    cOut = substr(cOut, "<", "&lt;")
    cOut = substr(cOut, ">", "&gt;")
    cOut = substr(cOut, '"', "&quot;")
    cOut = substr(cOut, "'", "&#39;")
    return cOut
}

func discoverCarrierModel() {
    aCandidates = [
        "../../models/madar-carrier-v3-0.5b-q8_0.gguf",
        "../../models/madar-carrier-v3-0.5b-q4_0.gguf"
    ]
    for cPath in aCandidates {
        if fexists(cPath) { return cPath }
    }
    return ""
}

func getJsonStr(aMap, cKey, cDef) {
    if not islist(aMap) { return cDef }
    for item in aMap {
        if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
            return "" + item[2]
        }
    }
    return cDef
}

func getJsonNum(aMap, cKey, nDef) {
    if not islist(aMap) { return nDef }
    for item in aMap {
        if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
            return 0.0 + item[2]
        }
    }
    return nDef
}

func escJsonStr(cStr) {
    cOut = substr(cStr, "\", "\\")
    cOut = substr(cOut, '"', '\"')
    cOut = substr(cOut, nl, "\n")
    return cOut
}
