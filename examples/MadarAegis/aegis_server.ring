/*
* Entrypoint: aegis_server.ring
* Description: Hardened RingHTTPLib Reverse Proxy, Event Ingestor, Attack Lab,
*              and Flicker-Free War-Room Cockpit for MadarAegis.
*              Usage: ring aegis_server.ring [--port 8095] [--protect 127.0.0.1:3000] [--llm] [--open]
*/

load "httplib.ring"
load "simplejson.ring"
load "madar_ai.ring"
load "aegis_app.ring"
load "core/aegis_server_helpers.ring"

nServerPort     = 8095
cAegisSecret    = ""
cSecretSource   = ""
cUpstreamTarget = ""
cTopoPath       = "aegis_topology.json"
cStatePath      = "data/aegis_state.json"
cLlmPath        = ""
cDeepLlmPath    = ""
bWantLLM        = false
bWantDebug      = false
bDevMode        = false
bTrustProxy     = false
bOpenBrowser    = false
oApp            = NULL
oServer         = NULL

func main() {
    nArgs = len(sysargv)
    for i = 1 to nArgs {
        cArg = lower(trim(sysargv[i]))
        if cArg = "--port" and i < nArgs {
            nServerPort = 0 + sysargv[i + 1]
            if nServerPort <= 0 { nServerPort = 8095 }
        }
        if (cArg = "--upstream" or cArg = "--protect") and i < nArgs {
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
            bWantLLM = true
            cLlmPath = discoverCarrierModel()
        }
        if cArg = "--deep-llm" and i < nArgs {
            cDeepLlmPath = trim(sysargv[i + 1])
        }
        if cArg = "--debug" {
            bWantDebug = true
        }
        if cArg = "--dev" {
            bDevMode = true
        }
        if cArg = "--trust-proxy" {
            bTrustProxy = true
        }
        if cArg = "--open" {
            bOpenBrowser = true
        }
    }

    oSecInfo      = resolveAegisSecret("data/.aegis_secret")
    cAegisSecret  = oSecInfo[:secret]
    cSecretSource = oSecInfo[:source]

    oApp = new MadarAegisApp(cLlmPath, cStatePath)
    oApp.bDebugMode = bWantDebug
    if len(cDeepLlmPath) > 0 { oApp.oM4.setDeepModelPath(cDeepLlmPath) }
    if fexists(cTopoPath) {
        oApp.initFromEnvironment(cTopoPath, ".")
    else
        oApp.seedDefaultTopology()
        oApp.initFromEnvironment("", ".")
    }

    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)

    oServer = new Server()
    oServer.route(:Get,  "/_aegis/soc",      :handleSocDashboard)
    oServer.route(:Get,  "/_aegis/status",   :handleStatus)
    oServer.route(:Post, "/_aegis/ingest",   :handleIngest)
    oServer.route(:Post, "/_aegis/copilot",  :handleCopilot)
    oServer.route(:Post, "/_aegis/simulate", :handleSimulate)
    oServer.route(:Post, "/_aegis/audit",    :handleAudit)
    oServer.route(:Post, "/_aegis/fuzz",     :handleFuzz)
    oServer.route(:Post, "/_aegis/scan",     :handleScan)
    oServer.route(:Post, "/_aegis/debug",    :handleToggleDebug)
    oServer.route(:Get,  "/_aegis/memory",         :handleMemoryList)
    oServer.route(:Post, "/_aegis/memory/delete",  :handleMemoryDelete)
    oServer.route(:Post, "/_aegis/memory/promote", :handleMemoryPromote)
    oServer.route(:Post, "/_aegis/memory/prune",   :handleMemoryPrune)
    oServer.route(:Get,  "/_aegis/callback/.*",    :handleCallbackNonce)
    oServer.route(:Get,  "/_aegis/callback",       :handleCallbackNonce)
    oServer.route(:Post, "/_aegis/purple",         :handlePurpleAudit)
    oServer.route(:Post, "/_aegis/assess",         :handleAuthorizedAssess)
    oServer.route(:Get,  "/_aegis/reports/.*",     :handleReportDownload)
    oServer.route(:Post, "/_aegis/config",         :handleConfig)
    oServer.route(:Post, "/_aegis/ai/config",      :handleAiConfig)
    oServer.route(:Post, "/_aegis/ai/test",        :handleAiTest)
    oServer.route(:Post, "/_aegis/gates/remove",   :handleRemoveGate)
    oServer.route(:Get,  "/favicon.ico", func {
        oServer.response().setStatus(204)
        oServer.setContent("", "text/plain")
    })

    oServer.route(:Get,  "/",   :handleDynamicGet)
    oServer.route(:Get,  "/.*", :handleDynamicGet)
    oServer.route(:Post, "/.*", :handleDynamicPost)

    cSocUrl = f"http://127.0.0.1:{nServerPort}/_aegis/soc?secret={cAegisSecret}"
    ? "===================================================================="
    ? f"  MadarAegis Guardian Cockpit listening on http://127.0.0.1:{nServerPort}"
    ? f"  War-Room URL: {cSocUrl}"
    ? f"  Secret Source: {cSecretSource} (data/.aegis_secret)"
    cModeLabel = "Standalone Cockpit + Ingest"
    if len(cUpstreamTarget) > 0 { cModeLabel = "Reverse Proxy -> http://" + cUpstreamTarget }
    ? f"  Mode: {cModeLabel}"
    if bWantLLM and not oApp.oM4.bHasLLM {
        ? "  [NOTICE] --llm requested, but no madar-carrier-v3-0.5b GGUF found in ../../models/ (running deterministic fallback)."
    elseif oApp.oM4.bHasLLM
        ? f"  [LLM] Attached (CPU, temp=0.0): {cLlmPath}"
    }
    if oApp.oAIProvider != NULL {
        ? "  " + oApp.oAIProvider.getStartupSummary()
    }
    ? f"  M1 Nodes: {len(oApp.oM1.aNodes)} | ImmunityTickets: {len(aTickets)}"
    ? "===================================================================="

    if bOpenBrowser {
        openDefaultBrowser(cSocUrl)
    }

    oServer.listen("127.0.0.1", nServerPort)
}

func openDefaultBrowser(cUrl) {
    if iswindows() {
        try { system('start "" "' + cUrl + '"') catch }
    elseif ismacosx()
        try { system('open "' + cUrl + '" >/dev/null 2>&1 &') catch }
    else
        try { system('xdg-open "' + cUrl + '" >/dev/null 2>&1 &') catch }
    }
}

func setSecurityHeaders() {
    oRes = oServer.response()
    oRes.set_header("X-Content-Type-Options", "nosniff")
    oRes.set_header("X-Frame-Options", "DENY")
    oRes.set_header("Referrer-Policy", "no-referrer")
    oRes.set_header("Content-Security-Policy", "default-src 'self' 'unsafe-inline'")
}

func verifyCsrfOrigin() {
    oReq = oServer.request()
    if upper(oReq.method()) = "POST" and oReq.has_header("Origin") {
        cOrigin = lower(trim(oReq.get_header_value("Origin")))
        if len(cOrigin) > 0 {
            bLocal = (substr(cOrigin, "http://127.0.0.1") = 1 or substr(cOrigin, "http://localhost") = 1 or
                      substr(cOrigin, "https://127.0.0.1") = 1 or substr(cOrigin, "https://localhost") = 1)
            if not bLocal {
                oServer.response().setStatus(403)
                oServer.setContent('{"status":"error","message":"CSRF Origin blocked"}', "application/json")
                return false
            }
        }
    }
    return true
}

func verifyAegisSecret() {
    setSecurityHeaders()
    if not verifyCsrfOrigin() { return false }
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
    oServer.response().setStatus(200)
    oServer.setContent(buildAegisStatusJSON(oApp, cUpstreamTarget, bDevMode), "application/json")
}

func handleConfig() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq  = []
    try { aReq = json_decode(cBody) catch }

    bHasUpstream = false
    bHasObserve  = false
    bObsVal      = oApp.bObserveOnly
    if islist(aReq) {
        for item in aReq {
            if islist(item) and len(item) >= 2 {
                if lower("" + item[1]) = "upstream" { bHasUpstream = true }
                if lower("" + item[1]) = "observe_only" {
                    bHasObserve = true
                    bObsVal = (item[2] = true or item[2] = 1 or lower("" + item[2]) = "true")
                }
            }
        }
    }

    if bHasUpstream {
        cRawUp = getJsonStr(aReq, "upstream", "")
        oVal = validateUpstreamConfig(cRawUp)
        if not oVal[:valid] {
            oServer.response().setStatus(400)
            oServer.setContent('{"status":"error","message":"' + escSJson(oVal[:reason]) + '"}', "application/json")
            return
        }
        cUpstreamTarget = oVal[:upstream]
        if len(cUpstreamTarget) > 0 and oApp.oProber != NULL {
            oApp.oProber.oScope.setAllowedHosts([cUpstreamTarget, "127.0.0.1:" + nServerPort])
        }
    }
    if bHasObserve {
        oApp.setObserveOnly(bObsVal)
        oApp.savePersistentState()
    }
    cMode = "standalone"
    if len(cUpstreamTarget) > 0 { cMode = "proxy" }
    cObsOut = "false"
    if oApp.bObserveOnly { cObsOut = "true" }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","mode":"' + cMode + '","upstream_target":"' + escSJson(cUpstreamTarget) + '","observe_only":' + cObsOut + '}', "application/json")
}

func handleRemoveGate() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq  = []
    try { aReq = json_decode(cBody) catch }
    cGate = getJsonStr(aReq, "gate", "")
    if len(trim(cGate)) = 0 {
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Missing gate parameter"}', "application/json")
        return
    }
    oRes = oApp.removeGate(cGate)
    cRemStr = "false"
    if oRes[:removed] { cRemStr = "true" }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","gate":"' + escSJson(cGate) + '","removed":' + cRemStr + ',"message":"' + escSJson(oRes[:message]) + '"}', "application/json")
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
    cSess = getJsonStr(aReq, "session_id", "S_INGEST")
    cSrc  = getJsonStr(aReq, "source_node", "public_api")
    cEp   = getJsonStr(aReq, "endpoint", "/ingest")
    cPay  = getJsonStr(aReq, "payload", "")
    nLat  = getJsonNum(aReq, "latency_ms", 12.0)
    bErr  = (getJsonNum(aReq, "is_error", 0) = 1)

    oRes = oApp.ingestTelemetry(cSess, cSrc, cEp, cPay, nLat, bErr)
    oApp.savePersistentState()
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","zone":"' + escSJson(oRes[:zone]) + '","action":"' + escSJson(oRes[:action]) + '"}', "application/json")
}

func handleToggleDebug() {
    if not verifyAegisSecret() { return }
    oApp.bDebugMode = not oApp.bDebugMode
    cDbg = "false"
    if oApp.bDebugMode { cDbg = "true" }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","debug_mode":' + cDbg + '}', "application/json")
}

func handleScan() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    cIp = getJsonStr(aReq, "ip", "127.0.0.1")
    oScan = oApp.oDiscover.scanTargetIP(cIp, ref(oApp.oM1), ref(oApp.oM2), ref(oApp.oM5), ref(oApp.oM4))
    oApp.savePersistentState()

    cPortsStr = "["
    for i = 1 to len(oScan[:open_ports]) {
        if i > 1 { cPortsStr += "," }
        cPortsStr += "" + oScan[:open_ports][i]
    }
    cPortsStr += "]"

    cJson = '{"status":"ok","ip":"' + escSJson(oScan[:ip]) +
            '","open_ports":' + cPortsStr +
            ',"nodes_added":' + oScan[:nodes_added] +
            ',"immunity_tickets":' + len(oScan[:tickets]) + '}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleAudit() {
    if not verifyAegisSecret() { return }
    bDeep = false
    if oServer.request().has_param("deep") and oServer.request().get_param_value("deep") = "1" {
        bDeep = true
    }
    cJson = runProactiveAuditJSON(oApp, bDeep)
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleFuzz() {
    if not verifyAegisSecret() { return }
    oFuzz = oApp.oM5.runEvolutionaryFuzz(oApp, [])
    oApp.recordEventAndDebug("FUZZ", "FUZZ_TWIN", "/_aegis/fuzz", "PROACTIVE", 0.0, "EVOLUTIONARY_FUZZ", false, false, 0.0, 0.0, 0.0, 0.0, "M5_MUTATOR", "", "", "", "", 0.0, "")
    cJson = '{"status":"ok","tested":' + oFuzz[:tested] + ',"bypasses_found":' + len(oFuzz[:bypasses]) + ',"vaccinated":' + oFuzz[:vaccinated] + '}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleMemoryList() {
    if not verifyAegisSecret() { return }
    oServer.response().setStatus(200)
    oServer.setContent(buildMemoryListJSON(oApp), "application/json")
}

func handleMemoryDelete() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    nId = floor(getJsonNum(aReq, "id", 0))
    bOk = oApp.oM2.oMemory.deleteEpisode(nId)
    if bOk { oApp.savePersistentState() }
    cOkStr = "false"
    if bOk { cOkStr = "true" }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","deleted":' + cOkStr + ',"id":' + nId + '}', "application/json")
}

func handleMemoryPromote() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    nId = floor(getJsonNum(aReq, "id", 0))
    bOk = oApp.oM2.oMemory.promoteToHardNegative(nId)
    if bOk { oApp.savePersistentState() }
    cOkStr = "false"
    if bOk { cOkStr = "true" }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","promoted":' + cOkStr + ',"id":' + nId + '}', "application/json")
}

func handleMemoryPrune() {
    if not verifyAegisSecret() { return }
    nPruned = oApp.oM2.oMemory.pruneDecayedEpisodes()
    if nPruned > 0 { oApp.savePersistentState() }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","pruned":' + nPruned + '}', "application/json")
}

func handleCallbackNonce() {
    oReq = oServer.request()
    cNonce = ""
    if oReq.has_param("nonce") {
        cNonce = trim(oReq.get_param_value("nonce"))
    else
        cP = oReq.path()
        nIdx = substr(cP, "/_aegis/callback/")
        if nIdx > 0 { cNonce = trim(substr(cP, nIdx + 17)) }
    }
    if len(cNonce) > 0 and oApp.oProber != NULL {
        oApp.oProber.recordCallbackNonce(cNonce)
    }
    oServer.response().setStatus(200)
    oServer.setContent("CALLBACK_RECEIVED:" + cNonce, "text/plain")
}

func handlePurpleAudit() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq  = []
    try { aReq = json_decode(cBody) catch }
    cTarget = getJsonStr(aReq, "target", "")
    if len(cTarget) = 0 {
        if len(cUpstreamTarget) > 0 {
            cTarget = "http://" + cUpstreamTarget
        else
            cTarget = f"http://127.0.0.1:{nServerPort}"
        }
    }
    oRes = oApp.oProber.runPurpleVerification(oApp, cTarget, [])
    oApp.savePersistentState()
    cFindingsJson = "["
    for i = 1 to len(oRes[:findings]) {
        oF = oRes[:findings][i]
        if i > 1 { cFindingsJson += "," }
        cFindingsJson += '{"playbook":"' + escSJson(oF[:playbook]) +
                          '","severity":"' + escSJson(oF[:severity]) +
                          '","endpoint":"' + escSJson(oF[:endpoint]) +
                          '","evidence":"' + escSJson(oF[:evidence]) +
                          '","shield_status":"' + escSJson(oF[:shield_status]) + '"}'
    }
    cFindingsJson += "]"
    cJson = '{"status":"ok","crawled_endpoints":' + oRes[:crawled_endpoints] +
            ',"requests_sent":' + oRes[:requests_sent] +
            ',"proven_count":' + oRes[:proven_count] +
            ',"shielded_count":' + oRes[:shielded_count] +
            ',"sarif_path":"' + escSJson(oRes[:sarif_path]) +
            '","findings":' + cFindingsJson + '}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleSimulate() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    cScenario = getJsonStr(aReq, "scenario", "")
    if len(trim(cScenario)) = 0 { cScenario = getJsonStr(aReq, "type", "ssrf_attack") }
    cCustSess = getJsonStr(aReq, "session_id", "")
    cCustEp   = getJsonStr(aReq, "endpoint", "")
    cCustPay  = getJsonStr(aReq, "payload", "")
    oSim = runAegisSimulate(oApp, cScenario, cCustSess, cCustEp, cCustPay)
    oApp.savePersistentState()

    cTrapStr = "false"
    if oSim[:trapped] { cTrapStr = "true" }
    cJson = '{"status":"ok","scenario":"' + escSJson(oSim[:scenario]) +
            '","zone":"' + escSJson(oSim[:zone]) +
            '","action":"' + escSJson(oSim[:action]) +
            '","trapped":' + cTrapStr +
            ',"canary":"' + escSJson(oSim[:canary]) +
            '","summary":"' + escSJson(oSim[:summary]) + '"}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleAuthorizedAssess() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq  = []
    try { aReq = json_decode(cBody) catch }
    cTarget   = getJsonStr(aReq, "target", "http://127.0.0.1:" + nServerPort)
    cScopeStr = getJsonStr(aReq, "scope", "")
    cAuthNote = getJsonStr(aReq, "auth_note", "")
    bAuth     = (getJsonNum(aReq, "authorized", 0) = 1)
    cProfile  = getJsonStr(aReq, "profile", "standard")
    bHeadless = (getJsonNum(aReq, "headless", 0) = 1)
    cTokA     = getJsonStr(aReq, "token_a", "")
    cTokB     = getJsonStr(aReq, "token_b", "")
    cCanA     = getJsonStr(aReq, "canary_a", "")

    if len(cScopeStr) > 0 {
        aRules = split(cScopeStr, ",")
        aClean = []
        for cR in aRules {
            cTr = trim(cR)
            if len(cTr) > 0 { aClean + cTr }
        }
        if len(aClean) > 0 { oApp.oProber.oScope.setAllowedHosts(aClean) }
    }
    oApp.oProber.oScope.setAuthorization(bAuth, cAuthNote)
    aAuthCfg = [:token_a = cTokA, :token_b = cTokB, :canary_a = cCanA]

    oRes = oApp.oProber.runAuthorizedAssessment(oApp, cTarget, aAuthCfg, cProfile, bHeadless, "data/reports")
    oApp.savePersistentState()

    if oRes[:status] = "DENIED" {
        oServer.response().setStatus(403)
        oServer.setContent('{"status":"denied","reason":"' + escSJson(oRes[:reason]) + '"}', "application/json")
        return
    }
    cJson = '{"status":"ok","crawled_endpoints":' + oRes[:crawled_endpoints] +
            ',"requests_sent":' + oRes[:requests_sent] +
            ',"proven_count":' + oRes[:proven_count] +
            ',"shielded_count":' + oRes[:shielded_count] +
            ',"ai_provider":"' + escSJson(oRes[:ai_provider]) +
            '","ai_model":"' + escSJson(oRes[:ai_model]) +
            '","ai_rounds":' + oRes[:ai_rounds] +
            ',"ai_reason":"' + escSJson(oRes[:ai_reason]) +
            '","report_html":"' + escSJson(oRes[:report_html]) +
            '","report_md":"' + escSJson(oRes[:report_md]) +
            '","sarif_path":"' + escSJson(oRes[:sarif_path]) + '"}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleReportDownload() {
    if not verifyAegisSecret() { return }
    cPath = lower(oServer.request().path())
    cFile = "data/reports/report.json"
    cCT   = "application/json"
    if substr(cPath, "/html") > 0 {
        cFile = "data/reports/report.html"
        cCT   = "text/html; charset=utf-8"
    elseif substr(cPath, "/md") > 0
        cFile = "data/reports/report.md"
        cCT   = "text/markdown; charset=utf-8"
    elseif substr(cPath, "/sarif") > 0
        cFile = "data/reports/report.sarif"
        cCT   = "application/json"
    }
    if not fexists(cFile) {
        oServer.response().setStatus(404)
        oServer.setContent('{"status":"error","message":"Report not generated yet"}', "application/json")
        return
    }
    setSecurityHeaders()
    oServer.response().setStatus(200)
    oServer.setContent(read(cFile), cCT)
}

func handleAiConfig() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq  = []
    try { aReq = json_decode(cBody) catch }
    cFast      = getJsonStr(aReq, "fast_lane", "local_fast")
    cDeep      = getJsonStr(aReq, "deep_lane", "local_fast")
    bExtOptIn  = (getJsonNum(aReq, "external_opt_in", 0) = 1)
    nMaxRounds = floor(getJsonNum(aReq, "max_rounds", 3))
    cUrl       = getJsonStr(aReq, "base_url", "")
    cModel     = getJsonStr(aReq, "model", "")
    if nMaxRounds < 1 { nMaxRounds = 1 }
    if nMaxRounds > 3 { nMaxRounds = 3 }
    if oApp.oAIProvider != NULL {
        oApp.oAIProvider.configure(cFast, cDeep, bExtOptIn, nMaxRounds, cUrl, cModel)
    }
    cExtMsg = "false"
    if oApp.oAIProvider != NULL and oApp.oAIProvider.bExternalOptIn { cExtMsg = "true" }
    cEffUrl = ""
    cEffMod = ""
    cKeyLd  = "false"
    if oApp.oAIProvider != NULL {
        cEffUrl = oApp.oAIProvider.getEffectiveBaseUrl()
        cEffMod = oApp.oAIProvider.getEffectiveModel()
        if oApp.oAIProvider.isKeyLoaded() { cKeyLd = "true" }
    }
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","fast_lane":"' + escSJson(cFast) + '","deep_lane":"' + escSJson(cDeep) + '","base_url":"' + escSJson(cEffUrl) + '","model":"' + escSJson(cEffMod) + '","key_loaded":' + cKeyLd + ',"external_opt_in":' + cExtMsg + ',"max_rounds":' + nMaxRounds + '}', "application/json")
}

func handleAiTest() {
    if not verifyAegisSecret() { return }
    if oApp.oAIProvider = NULL {
        oServer.response().setStatus(500)
        oServer.setContent('{"ok":false,"http_status":0,"latency_ms":0,"model":"","error_detail":"AI_PROVIDER_NOT_INITIALIZED"}', "application/json")
        return
    }
    oRes = oApp.oAIProvider.testConnection()
    cOkStr = "false"
    if oRes[:ok] { cOkStr = "true" }
    oServer.response().setStatus(200)
    oServer.setContent('{"ok":' + cOkStr + ',"http_status":' + oRes[:http_status] + ',"latency_ms":' + oRes[:latency_ms] + ',"model":"' + escSJson(oRes[:model]) + '","error_detail":"' + escSJson(oRes[:error_detail]) + '"}', "application/json")
}

func handleCopilot() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    cCmd  = getJsonStr(aReq, "command", "help")
    bConf = (getJsonNum(aReq, "confirm", 0) = 1)
    nT0   = nanotime()
    oRes  = oApp.oM6.handleCommand(cCmd, bConf)
    nMs   = (nanotime() - nT0) / 1000000.0
    cSrc  = "DETERMINISTIC"
    nTps  = 0.0
    cPrm  = ""
    cRaw  = ""
    cThk  = ""
    if islist(oRes) {
        for aPair in oRes {
            if islist(aPair) and len(aPair) >= 2 {
                if aPair[1] = "source" { cSrc = "" + aPair[2] }
                if aPair[1] = "tokens_per_sec" { nTps = 0.0 + aPair[2] }
                if aPair[1] = "compact_prompt" { cPrm = "" + aPair[2] }
                if aPair[1] = "raw_output" { cRaw = "" + aPair[2] }
                if aPair[1] = "think_text" { cThk = "" + aPair[2] }
            }
        }
    }
    oApp.recordEventAndDebug("COPILOT", "COPILOT", "/_aegis/copilot", "INFO", 0.0, "COPILOT_REPLY", false, false, 0.0, 0.0, nMs, nMs, cSrc, "", cPrm, cRaw, cThk, nTps, "")
    oApp.savePersistentState()
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","source":"' + escSJson(cSrc) + '","elapsed_ms":' + nMs + ',"tokens_per_sec":' + nTps + ',"message":"' + escSJson(oRes[:message]) + '"}', "application/json")
}

func handleDynamicGet() {
    if len(cUpstreamTarget) = 0 {
        cP = oServer.request().path()
        if cP = "/" or len(cP) = 0 {
            handleSocDashboard()
            return
        }
        oServer.response().setStatus(404)
        oServer.setContent('{"status":"error","message":"Standalone mode: configure an App to Protect first"}', "application/json")
        return
    }
    handleProxyCommon("GET", "")
}

func handleDynamicPost() {
    if len(cUpstreamTarget) = 0 {
        oServer.response().setStatus(404)
        oServer.setContent('{"status":"error","message":"Standalone mode: configure an App to Protect first"}', "application/json")
        return
    }
    handleProxyCommon("POST", oServer.request().body())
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
    if bTrustProxy and oReq.has_header("X-Forwarded-For") {
        cXff = trim(oReq.get_header_value("X-Forwarded-For"))
        if len(cXff) > 0 {
            aParts = split(cXff, ",")
            if len(aParts) > 0 and len(trim(aParts[1])) > 0 { cIP = trim(aParts[1]) }
        }
    }
    if len(cIP) = 0 { cIP = "127.0.0.1" }
    cUA = ""
    if oReq.has_header("User-Agent") {
        cUA = trim(oReq.get_header_value("User-Agent"))
    }
    cActorHint = cIP + "|" + cUA
    cSess = cIP
    if oReq.has_header("X-Session-Id") {
        cSessHdr = trim(oReq.get_header_value("X-Session-Id"))
        if len(cSessHdr) > 0 { cSess = cSessHdr }
    }

    cTargetNode = oApp.mapEndpointToNode(cPath)
    if oApp.oDiscover != NULL {
        oApp.oDiscover.observeRuntimeTraffic(oApp.oM1, "public_api", cTargetNode, "PROXY_" + cMethod)
    }

    bHasReqAuth = oReq.has_header("Authorization") or oReq.has_header("Cookie") or oReq.has_header("X-Api-Key")
    cInspectPay = cMethod + " " + cFullUri + " " + cPayload
    oRes = oApp.processEvent(cSess, cPath, cInspectPay, 10.0, false, cTargetNode, [[:has_auth, bHasReqAuth]], cActorHint)

    # Bounded AdaptiveTarpit delay (<= 1500ms) for noisy/hostile sessions
    if oRes[:zone] != "GREEN" {
        nTarpitMs = oApp.oM5.oTarpit.computeDelayMs(cSess, oRes[:score])
        if nTarpitMs > 1500 { nTarpitMs = 1500 }
        if nTarpitMs > 0 {
            try { sleep(nTarpitMs / 1000.0) catch }
        }
    }

    if oRes[:shadow] != NULL {
        oApp.savePersistentState()
        cShCT = "application/json"
        if islist(oRes[:shadow]) and len("" + oRes[:shadow][:content_type]) > 0 {
            cShCT = oRes[:shadow][:content_type]
        }
        oServer.response().setStatus(oRes[:shadow][:status])
        oServer.setContent(oRes[:shadow][:body], cShCT)
        return
    }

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
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>MadarAegis Cockpit v1</title>' +
           '<style>' +
           ':root{--bg:#060913;--sb:#0b1120;--card:rgba(15,23,42,0.88);--border:rgba(56,189,248,0.18);--text:#e2e8f0;--muted:#94a3b8;--accent:#38bdf8;--green:#10b981;--red:#ef4444;--amber:#f59e0b;--blue:#3b82f6;}' +
           '*{box-sizing:border-box;}' +
           'body{font-family:"Inter","Segoe UI",system-ui,sans-serif;background:var(--bg);color:var(--text);margin:0;display:flex;height:100vh;overflow:hidden;}' +
           '.sidebar{width:230px;background:var(--sb);border-right:1px solid var(--border);display:flex;flex-direction:column;padding:18px 12px;flex-shrink:0;}' +
           '.brand{display:flex;align-items:center;gap:10px;padding:4px 8px 18px 8px;border-bottom:1px solid var(--border);margin-bottom:14px;}' +
           '.shield{width:32px;height:32px;border-radius:9px;background:linear-gradient(135deg,#0ea5e9,#2563eb);display:flex;align-items:center;justify-content:center;font-weight:800;color:#fff;font-size:13px;}' +
           '.navbtn{width:100%;text-align:left;padding:10px 12px;border-radius:8px;border:none;background:transparent;color:var(--muted);font-size:13px;font-weight:600;cursor:pointer;margin-bottom:4px;transition:0.15s;}' +
           '.navbtn:hover{background:rgba(56,189,248,0.08);color:#fff;}' +
           '.navbtn.active{background:rgba(56,189,248,0.16);color:var(--accent);border-left:3px solid var(--accent);}' +
           '.main{flex:1;display:flex;flex-direction:column;overflow:hidden;}' +
           '.topbar{height:54px;background:var(--sb);border-bottom:1px solid var(--border);display:flex;align-items:center;justify-content:space-between;padding:0 22px;flex-shrink:0;}' +
           '.pills{display:flex;gap:8px;align-items:center;flex-wrap:wrap;}' +
           '.pill{background:rgba(30,41,59,0.85);border:1px solid rgba(148,163,184,0.2);border-radius:8px;padding:5px 11px;font-size:12px;}' +
           '.content{flex:1;overflow-y:auto;padding:22px;}' +
           '.view{display:none;}.view.active{display:block;}' +
           '.kpis{display:grid;grid-template-columns:repeat(4,1fr);gap:14px;margin-bottom:18px;}' +
           '.kpi{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:16px;}' +
           '.kpi .lbl{font-size:11px;text-transform:uppercase;color:var(--muted);letter-spacing:0.6px;}' +
           '.kpi .val{font-size:26px;font-weight:700;color:#fff;margin-top:6px;}' +
           '.card{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:18px;margin-bottom:16px;}' +
           'h2{font-size:13px;text-transform:uppercase;letter-spacing:0.7px;color:var(--accent);margin:0 0 12px 0;}' +
           'button.act{padding:8px 13px;border-radius:8px;border:none;background:var(--green);color:#fff;font-size:12px;font-weight:600;cursor:pointer;margin-right:6px;}' +
           'button.warn{background:var(--red);}button.sec{background:var(--blue);}button.chip{background:rgba(30,41,59,0.9);color:var(--accent);border:1px solid var(--border);margin-bottom:6px;}' +
           'input,select,textarea{padding:9px 11px;border-radius:8px;border:1px solid rgba(148,163,184,0.25);background:#020617;color:#fff;font-size:13px;}' +
           'table{width:100%;border-collapse:collapse;font-size:12px;}th,td{text-align:left;padding:8px 10px;border-bottom:1px solid rgba(148,163,184,0.12);}' +
           'th{color:var(--muted);text-transform:uppercase;font-size:11px;}.shadow-row{background:rgba(245,158,11,0.12);color:#fcd34d;}' +
           'pre{background:#020617;border:1px solid rgba(148,163,184,0.15);border-radius:8px;padding:12px;font-size:12px;color:#cbd5e1;white-space:pre-wrap;margin:10px 0 0 0;}' +
           '.chat-box{display:flex;flex-direction:column;height:calc(100vh - 150px);}' +
           '.chat-msgs{flex:1;overflow-y:auto;padding:10px;background:#020617;border:1px solid var(--border);border-radius:10px;margin-bottom:10px;}' +
           '.msg{max-width:80%;padding:10px 14px;border-radius:10px;margin-bottom:10px;font-size:13px;line-height:1.5;white-space:pre-wrap;}' +
           '.msg.user{margin-left:auto;background:#1d4ed8;color:#fff;}.msg.bot{background:#1e293b;color:#e2e8f0;}' +
           '.msg .meta{font-size:11px;color:var(--muted);margin-top:4px;}' +
           '.banner{padding:14px 18px;border-radius:12px;margin-bottom:16px;font-weight:700;font-size:15px;display:flex;justify-content:space-between;align-items:center;}' +
           '.banner.ok{background:rgba(16,185,129,0.16);border:1px solid rgba(16,185,129,0.4);color:#6ee7b7;}' +
           '.banner.warn{background:rgba(245,158,11,0.16);border:1px solid rgba(245,158,11,0.45);color:#fcd34d;}' +
           '.banner.obs{background:rgba(59,130,246,0.16);border:1px solid rgba(59,130,246,0.45);color:#93c5fd;}' +
           '.dev-only{display:none;}.sb-foot{margin-top:auto;padding-top:12px;border-top:1px solid var(--border);}' +
           '</style></head><body>' +
           '<div class="sidebar">' +
           '<div class="brand"><div class="shield">MA</div><div><b>MadarAegis</b><div style="font-size:11px;color:var(--muted)">v1.0 Guardian</div></div></div>' +
           '<button class="navbtn simple-only active" data-view="s-home">Protection</button>' +
           '<button class="navbtn simple-only" data-view="s-activity">Activity &amp; Threats</button>' +
           '<button class="navbtn simple-only" data-view="s-assistant">Assistant</button>' +
           '<button class="navbtn dev-only" data-view="overview">Overview</button>' +
           '<button class="navbtn dev-only" data-view="lab">Attack Lab</button>' +
           '<button class="navbtn dev-only" data-view="logs">Logs &amp; Traps</button>' +
           '<button class="navbtn dev-only" data-view="map">Trust Map &amp; Gates</button>' +
           '<button class="navbtn dev-only" data-view="chat">Copilot Chat</button>' +
           '<button class="navbtn dev-only" data-view="debug">Debug &amp; Timing</button>' +
           '<div class="sb-foot"><button class="navbtn" id="btnDevMode">Developer Mode: OFF</button></div>' +
           '</div>' +
           '<div class="main">' +
           '<div class="topbar"><div class="pills" id="topStats"><div class="pill">Connecting...</div></div>' +
           '<div><button class="act sec dev-only" id="btnDebugToggle">Debug: OFF</button><button class="act" id="btnRefresh">Refresh</button></div></div>' +
           '<div class="content">' +
           '<div class="view active" id="view-s-home">' +
           '<div class="banner ok" id="simpleBanner"><span id="simpleBannerTxt">Status: Protected</span><span style="display:flex;gap:8px;align-items:center;"><button class="act sec" id="btnObserveToggle">Mode: Active Protection</button><span id="simpleModeBadge" style="font-size:12px;font-weight:500;">Standalone</span></span></div>' +
           '<div class="card"><h2>App to Protect</h2>' +
           '<div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;margin-bottom:8px;">' +
           '<input id="simpleTarget" placeholder="127.0.0.1:3000" style="width:240px"/>' +
           '<button class="act" id="btnStartProtect">Start Protecting</button>' +
           '<button class="act sec" id="btnStopProtect">Standalone</button></div>' +
           '<div id="portPills"></div></div>' +
           '<div class="kpis" style="grid-template-columns:repeat(3,1fr);">' +
           '<div class="kpi"><div class="lbl">Protected Target</div><div class="val" id="sKpiTarget" style="font-size:18px;">Standalone</div></div>' +
           '<div class="kpi"><div class="lbl">Threats Stopped</div><div class="val" id="sKpiStopped">0</div></div>' +
           '<div class="kpi"><div class="lbl">Risks to Fix</div><div class="val" id="sKpiRisks">0</div></div></div>' +
           '<div class="card"><h2>Security Check</h2>' +
           '<button class="act" id="btnSimpleVerify" style="font-size:14px;padding:11px 18px;">Verify &amp; Protect My App</button>' +
           '<div id="simpleVerifyMsg" style="margin-top:10px;font-size:13px;color:var(--muted);">Click to scan your app and highlight any risks in plain language.</div>' +
           '<ul id="simpleRisks" style="margin-top:12px;padding-left:18px;"></ul></div>' +
           '<div class="card"><h2>Active Protections</h2>' +
           '<ul id="simpleActiveGates" style="margin-top:6px;padding-left:18px;"></ul></div>' +
           '</div>' +
           '<div class="view" id="view-s-activity">' +
           '<div class="card"><h2>Activity &amp; Threats</h2>' +
           '<table><thead><tr><th>Time</th><th>Source / Visitor</th><th>What Happened</th><th>Action Taken</th></tr></thead><tbody id="simpleActBody"></tbody></table></div>' +
           '</div>' +
           '<div class="view" id="view-s-assistant">' +
           '<div class="chat-box">' +
           '<div style="margin-bottom:8px;"><button class="act chip" id="sChipSafe">Am I safe right now?</button><button class="act chip" id="sChipThreat">What was the latest threat?</button><button class="act chip" id="sChipHarden">How can I harden my app?</button></div>' +
           '<div class="chat-msgs" id="sChatMsgs"></div>' +
           '<div style="display:flex;gap:8px;"><input id="sCmd" style="flex:1" placeholder="Ask a question about your app security..."/>' +
           '<button class="act" id="sBtnRun">Ask</button></div>' +
           '</div></div>' +
           '<div class="view" id="view-overview">' +
           '<div class="kpis">' +
           '<div class="kpi"><div class="lbl">Trust Nodes (Auto)</div><div class="val" id="kpiNodes">0</div></div>' +
           '<div class="kpi"><div class="lbl">Open ImmunityTickets</div><div class="val" id="kpiTickets">0</div></div>' +
           '<div class="kpi"><div class="lbl">Trapped / Learned</div><div class="val" id="kpiTrapped">0</div></div>' +
           '<div class="kpi"><div class="lbl">Avg Processing</div><div class="val" id="kpiAvgMs">0 ms</div></div>' +
           '</div>' +
           '<div class="card"><h2>Episodic Memory &amp; VectorDB</h2><div id="memSummary">VectorDB: STANDBY | Learned Attacks: 0 | Hard Negatives: 0</div></div>' +
           '<div class="card"><h2>Top Risk / Open Ticket</h2><div id="topTicket">None detected</div></div>' +
           '<div class="card"><h2>Last 5 Critical Incidents</h2><ul id="recent5"></ul></div>' +
           '</div>' +
           '<div class="view" id="view-lab">' +
           '<div class="card"><h2>Preset Attack Scenarios</h2>' +
           '<button class="act warn" id="btnSimAtk">Hex SSRF Attack</button>' +
           '<button class="act sec" id="btnSimBen">Benign Dev (Hard Negative)</button>' +
           '<button class="act warn" id="btnSimTrav">Path Traversal (%252e)</button>' +
           '<button class="act warn" id="btnSimInj">Indirect Prompt Injection</button></div>' +
           '<div class="card"><h2>Custom Probe (No curl needed)</h2>' +
           '<div style="display:flex;gap:8px;margin-bottom:8px;"><input id="custSess" placeholder="Session ID (e.g. S_CUSTOM_1)" style="width:25%"/>' +
           '<input id="custEp" placeholder="Endpoint (e.g. /api/fetch)" style="width:25%"/>' +
           '<input id="custPay" placeholder="Payload (e.g. http://0x7f000001/meta)" style="flex:1"/>' +
           '<button class="act" id="btnSimCust">Send Probe</button></div>' +
           '<pre id="labOut">Select a preset or send a custom probe to inspect [M2] -> [M3] -> [M4] -> [M5].</pre></div>' +
           '</div>' +
           '<div class="view" id="view-logs">' +
           '<div class="card"><h2>Cross-Session Campaign Stories ([M3] Actor Linking)</h2><ul id="campaigns"></ul></div>' +
           '<div class="card"><h2>Trapped Sessions (Shadow Trap)</h2><ul id="trapped"></ul></div>' +
           '<div class="card"><h2>Event &amp; Briefing Log</h2>' +
           '<div style="margin-bottom:10px;"><button class="act chip" data-flt="all">All</button>' +
           '<button class="act chip" data-flt="critical">ORANGE+RED</button>' +
           '<button class="act chip" data-flt="shadow">Shadow Trap</button>' +
           '<button class="act chip" data-flt="hn">Hard Negative</button></div>' +
           '<table><thead><tr><th>Session</th><th>Endpoint</th><th>Zone</th><th>Action</th><th>Time</th><th>Brief</th></tr></thead><tbody id="logBody"></tbody></table></div>' +
           '</div>' +
           '<div class="view" id="view-map">' +
           '<div class="card"><h2>Proactive Red-Team &amp; Hypothesis Lab ([M4] + [M5] + VectorDB)</h2>' +
           '<button class="act sec" id="btnRunAudit">Run Proactive Self-Audit</button>' +
           '<button class="act sec" id="btnDeepAudit">Deep Audit</button>' +
           '<button class="act warn" id="btnUnattacked">Test Un-attacked Flaw ($50 Refund AI)</button>' +
           '<button class="act warn" id="btnRunFuzz">Run Evolutionary Fuzz</button>' +
           '<button class="act" id="btnPurpleScan">Run Proof Scan (Purple Audit)</button>' +
           '<pre id="hypOut">Run a proactive self-audit, evolutionary fuzz, or proof-based purple scan.</pre></div>' +
           '<div class="card"><h2>Authorized Target Assessment (HTTPS / Wildcards / Headless DOM / Reports)</h2>' +
           '<div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:8px;">' +
           '<input id="asTarget" placeholder="https://staging.example.com or http://127.0.0.1:3000" style="width:280px"/>' +
           '<input id="asScope" placeholder="Scope: 127.0.0.1,*.example.com,!payments.example.com" style="width:280px"/>' +
           '<select id="asProfile"><option value="standard">Standard</option><option value="quick">Quick</option><option value="full">Full</option></select>' +
           '<label style="font-size:12px;display:flex;align-items:center;gap:4px;"><input type="checkbox" id="asAuth"/> Authorized</label>' +
           '<label style="font-size:12px;display:flex;align-items:center;gap:4px;"><input type="checkbox" id="asHeadless"/> Headless DOM XSS</label></div>' +
           '<div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:8px;">' +
           '<input id="asNote" placeholder="Authorization note (e.g. Written pentest approval #123)" style="width:280px"/>' +
           '<input id="asTokA" placeholder="Token A (optional)" style="width:140px"/>' +
           '<input id="asTokB" placeholder="Token B (optional)" style="width:140px"/>' +
           '<input id="asCanA" placeholder="Canary A (optional)" style="width:140px"/>' +
           '<button class="act" id="btnRunAssess">Run Authorized Assessment</button></div>' +
           '<div style="margin-bottom:6px;"><button class="act chip" id="btnRepHtml">Export HTML</button><button class="act chip" id="btnRepMd">Export MD</button><button class="act chip" id="btnRepSarif">Export SARIF</button><button class="act chip" id="btnRepJson">Export JSON</button></div>' +
           '<pre id="assessOut">Configure explicit scope &amp; authorization before scanning non-loopback targets.</pre></div>' +
           '<div class="card"><h2>AI Brain Routing (1 Provider + 2 Lanes, Privacy-Masked)</h2>' +
           '<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:8px;">' +
           'Fast Lane: <select id="asFastLane"><option value="local_fast">Local 0.5B (CPU)</option><option value="off">Deterministic Off (&lt;2ms)</option></select>' +
           'Deep Lane: <select id="asDeepLane"><option value="local_fast">Local 0.5B</option><option value="local_deep">Local 3B/1.5B</option><option value="local_openai">Local OpenAI (Ollama/vLLM)</option><option value="external_openai">External OpenAI (AEGIS_LLM_API_KEY)</option></select>' +
           'Preset: <select id="asAiPreset"><option value="">Custom</option><option value="openrouter">OpenRouter</option><option value="groq">Groq</option><option value="gemini">Gemini</option><option value="deepseek">DeepSeek</option><option value="ollama">Ollama</option></select>' +
           'Max Rounds: <select id="asMaxRounds"><option value="1">1</option><option value="2">2</option><option value="3" selected>3</option></select></div>' +
           '<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:8px;">' +
           '<input id="asAiBaseUrl" placeholder="Base URL (e.g. https://openrouter.ai/api/v1)" style="width:290px"/>' +
           '<input id="asAiModel" placeholder="Model (e.g. openai/gpt-4o-mini)" style="width:210px"/>' +
           '<label style="font-size:12px;display:flex;align-items:center;gap:4px;"><input type="checkbox" id="asExtOptIn"/> Allow Masked External AI (Opt-In)</label>' +
           '<button class="act sec" id="btnSaveAiCfg">Save AI Config</button>' +
           '<button class="act" id="btnTestAiCfg">Test AI Connection</button></div>' +
           '<div id="aiCfgOut" style="font-size:12px;color:var(--muted);">External AI is OFF by default. API keys are read strictly from AEGIS_LLM_API_KEY env var.</div></div>' +
           '<div class="card"><h2>Scan Target IP ([M1] Active Discovery)</h2>' +
           '<input id="scanIp" value="127.0.0.1" placeholder="Target IP (e.g. 127.0.0.1)" style="width:220px"/> ' +
           '<button class="act sec" id="btnScanIp">Scan IP</button><pre id="scanOut">Enter a local or LAN IP to probe common ports and update [M1] &amp; ImmunityTickets.</pre></div>' +
           '<div class="card"><h2>ImmunityTickets ([M5] Self-Audit &amp; Gate Authenticity)</h2><ul id="tickets"></ul></div>' +
           '<div class="card"><h2>Memory &amp; Hard Negatives ([M2] / [M6])</h2>' +
           '<div style="margin-bottom:8px;"><button class="act sec" id="btnLoadMem">Refresh Memory</button><button class="act warn" id="btnPruneMem">Prune Decayed</button></div>' +
           '<table><thead><tr><th>ID</th><th>Kind</th><th>Intent</th><th>Conf</th><th>Hits</th><th>Actions</th></tr></thead><tbody id="memBody"></tbody></table></div>' +
           '<div class="card"><h2>What-If Simulator ([M1])</h2>From: <select id="wfFrom"></select> To: <select id="wfTo"></select> <button class="act sec" id="btnWhatIf">Simulate Link</button><pre id="wfOut">Ready.</pre></div>' +
           '<div class="card"><h2>[M1] Trust-Boundary Edges</h2><table><thead><tr><th>From</th><th>To</th><th>Relation</th><th>Gate</th><th>Origin</th></tr></thead><tbody id="edgeBody"></tbody></table></div>' +
           '</div>' +
           '<div class="view" id="view-chat">' +
           '<div class="chat-box">' +
           '<div style="margin-bottom:8px;"><button class="act chip" id="chipAudit">Self-Audit</button><button class="act chip" id="chipFetch">Inspect fetch_url</button><button class="act chip" id="chipTrap">Explain Latest Trap</button></div>' +
           '<div class="chat-msgs" id="chatMsgs"></div>' +
           '<div style="display:flex;gap:8px;"><input id="cmd" style="flex:1" placeholder="Ask in English or Arabic (e.g. ماذا فعلت الجلسة S_LAB_ATK؟)..."/>' +
           '<button class="act" id="btnRun">Send</button><button class="act sec" id="btnConfirm">Confirm</button></div>' +
           '</div></div>' +
           '<div class="view" id="view-debug">' +
           '<div class="card"><h2>[M4/M6] Pipeline Timing &amp; LLM Reasoning Trace</h2><div id="dbgList">No trace entries yet.</div></div>' +
           '</div>' +
           '</div></div>' +
           '<script>' +
           'const urlSec=new URLSearchParams(location.search).get("secret");if(urlSec){sessionStorage.setItem("aegis_secret",urlSec);}' +
           'const sec=sessionStorage.getItem("aegis_secret")||"";let bBusy=false;let curFilter="all";let lastData=null;let isDevMode=false;let devInitApplied=false;' +
           'async function api(path,method="GET",body=null){const opts={method,headers:{"X-Aegis-Secret":sec,"Content-Type":"application/json"}};if(body)opts.body=JSON.stringify(body);const r=await fetch(path,opts);return await r.json();}' +
           'function clr(el){while(el.firstChild)el.removeChild(el.firstChild);}' +
           'function switchView(v){document.querySelectorAll(".navbtn").forEach(x=>x.classList.remove("active"));document.querySelectorAll(".view").forEach(x=>x.classList.remove("active"));const nb=document.querySelector(`[data-view="${v}"]`);if(nb)nb.classList.add("active");const vw=document.getElementById("view-"+v);if(vw)vw.classList.add("active");if(v==="logs"&&lastData)renderLogs(lastData);}' +
           'function applyModeUI(dev){isDevMode=dev;document.querySelectorAll(".dev-only").forEach(el=>{el.style.display=dev?"block":"none";});document.querySelectorAll(".simple-only").forEach(el=>{el.style.display=dev?"none":"block";});const b=document.getElementById("btnDevMode");b.textContent=dev?"Developer Mode: ON":"Developer Mode: OFF";const dbgBtn=document.getElementById("btnDebugToggle");if(dbgBtn)dbgBtn.style.display=dev?"inline-block":"none";switchView(dev?"overview":"s-home");}' +
           'document.getElementById("btnDevMode").onclick=()=>applyModeUI(!isDevMode);' +
           'document.querySelectorAll(".navbtn[data-view]").forEach(b=>{b.onclick=()=>switchView(b.dataset.view);});' +
           'document.querySelectorAll("[data-flt]").forEach(b=>{b.onclick=()=>{curFilter=b.dataset.flt;if(lastData)renderLogs(lastData);};});' +
           'function renderSimple(d){const b=document.getElementById("simpleBanner");const bt=document.getElementById("simpleBannerTxt");const ob=document.getElementById("btnObserveToggle");const openRisks=(d.tickets||[]).length;if(d.observe_only){b.className="banner obs";bt.textContent="Observe-Only Mode (Safe Monitor) — Logging WOULD_BLOCK / WOULD_TRAP without blocking live traffic";ob.textContent="Mode: Observe Only (Safe Monitor)";}else{b.className=openRisks>0?"banner warn":"banner ok";bt.textContent=openRisks>0?`Status: Action Needed (${openRisks} risk(s) found)`:"Status: Protected";ob.textContent="Mode: Active Protection";}document.getElementById("simpleModeBadge").textContent=d.upstream_target?`Protecting ${d.upstream_target}`:"Standalone Mode";const inp=document.getElementById("simpleTarget");if(document.activeElement!==inp&&!inp.value&&d.upstream_target)inp.value=d.upstream_target;document.getElementById("sKpiTarget").textContent=d.upstream_target||"Standalone";document.getElementById("sKpiStopped").textContent=(d.trapped_count||0)+(d.applied_gates_count||0);document.getElementById("sKpiRisks").textContent=openRisks;const pp=document.getElementById("portPills");clr(pp);(d.discovered_ports||[]).forEach(pt=>{const btn=document.createElement("button");btn.className="act chip";btn.textContent=pt;btn.onclick=()=>{inp.value=pt;};pp.appendChild(btn);});const sr=document.getElementById("simpleRisks");clr(sr);(d.tickets||[]).forEach(t=>{const li=document.createElement("li");li.style.marginBottom="8px";const sp=document.createElement("span");sp.textContent=(t.plain_summary||t.missing_gate)+" ";const fx=document.createElement("button");fx.className="act";fx.textContent="Fix Now";fx.onclick=()=>{if(confirm(`Apply protection: ${t.plain_summary||t.missing_gate}?`))runChat(`apply gate ${t.id}`,true);};li.appendChild(sp);li.appendChild(fx);sr.appendChild(li);});if(sr.children.length===0){const li=document.createElement("li");li.textContent="No open risks detected. Your app is protected.";sr.appendChild(li);}const sag=document.getElementById("simpleActiveGates");clr(sag);(d.applied_gates||[]).forEach(g=>{const li=document.createElement("li");li.style.marginBottom="8px";const sp=document.createElement("span");let txt=`${g.gate}: ${g.plain_label||"Active"} `;if(g.gate==="Auth_Middleware_Gate")txt+="(Requires Authorization/Cookie on sensitive APIs; disable if your local app has no login yet) ";sp.textContent=txt;const db=document.createElement("button");db.className="act warn";db.textContent="Disable";db.onclick=async()=>{await api("/_aegis/gates/remove","POST",{gate:g.gate});refresh(true);};li.appendChild(sp);li.appendChild(db);sag.appendChild(li);});if(sag.children.length===0){const li=document.createElement("li");li.textContent="No active custom gates yet.";sag.appendChild(li);}const sab=document.getElementById("simpleActBody");clr(sab);(d.event_logs||[]).slice(-20).reverse().forEach(ev=>{const tr=document.createElement("tr");const isTrusted=ev.trusted||ev.action==="ALLOWED_BY_ADMIN";const actTxt=isTrusted?"Allowed (Trusted)":(ev.action==="WOULD_BLOCK"?"Would Block (Observe)":(ev.action==="WOULD_TRAP"?"Would Trap (Observe)":(ev.is_shadow?"Trapped in Honeypot":(ev.zone==="RED"?"Blocked":"Allowed"))));const what=ev.brief||`${ev.endpoint} (${ev.zone})`;[Number(ev.total_ms).toFixed(1)+"ms",ev.session_id,what,actTxt].forEach(v=>{const td=document.createElement("td");td.textContent=v;tr.appendChild(td);});const tdBtn=document.createElement("td");if(!isTrusted&&(ev.is_shadow||ev.zone==="ORANGE"||ev.zone==="RED")){const bfp=document.createElement("button");bfp.className="act sec";bfp.textContent="Trust User (False Alarm)";bfp.onclick=()=>runChat(`false-positive ${ev.session_id}`,false);tdBtn.appendChild(bfp);}tr.appendChild(tdBtn);sab.appendChild(tr);});}' +
           'function renderLogs(d){const tb=document.getElementById("logBody");clr(tb);(d.event_logs||[]).slice().reverse().forEach(ev=>{if(curFilter==="critical"&&ev.zone!=="ORANGE"&&ev.zone!=="RED")return;if(curFilter==="shadow"&&!ev.is_shadow)return;if(curFilter==="hn"&&!ev.is_hard_negative)return;const tr=document.createElement("tr");const flags=[];if(ev.actor_linked&&ev.actor_id)flags.push(ev.actor_id);if(ev.ood_drift)flags.push("OOD");if(ev.crescendo)flags.push("CRESCENDO");const sessLbl=flags.length?`${ev.session_id} [${flags.join(",")}]`:ev.session_id;[sessLbl,ev.endpoint,`${ev.zone} (${Number(ev.score).toFixed(2)})`,ev.action,`${Number(ev.total_ms).toFixed(2)}ms`,ev.brief||"-"].forEach(v=>{const td=document.createElement("td");td.textContent=v;tr.appendChild(td);});tb.appendChild(tr);});}' +
           'async function refresh(force=false){if(bBusy&&!force)return;try{const d=await api("/_aegis/status");lastData=d;' +
           'if(!devInitApplied){devInitApplied=true;applyModeUI(!!d.dev_mode);}' +
           'renderSimple(d);' +
           'const ts=document.getElementById("topStats");clr(ts);[`Mode: ${d.mode}`,`LLM: ${d.llm_active?"ACTIVE":"STANDBY"}`,`VectorDB: ${d.vector_db_active?"ON":"MEM"}`,`Nodes: ${d.nodes_count} (+${d.auto_discovered_nodes||0})`,`Trapped: ${d.trapped_count}`].forEach(t=>{const p=document.createElement("div");p.className="pill";p.textContent=t;ts.appendChild(p);});' +
           'document.getElementById("btnDebugToggle").textContent=d.debug_mode?"Debug: ON":"Debug: OFF";' +
           'document.getElementById("kpiNodes").textContent=`${d.nodes_count} (${d.auto_discovered_nodes||0})`;document.getElementById("kpiTickets").textContent=d.immunity_tickets;document.getElementById("kpiTrapped").textContent=`${d.trapped_count} / ${d.learned_attacks||0}`;document.getElementById("kpiAvgMs").textContent=Number(d.avg_ms).toFixed(2)+" ms";' +
           'document.getElementById("memSummary").textContent=`VectorDB: ${d.vector_db_active?"ACTIVE (BGE-M3)":"IN-MEMORY"} | Learned Attacks: ${d.learned_attacks||0} | Hard Negatives: ${d.hard_negatives||0} | Auto-Discovered Nodes: ${d.auto_discovered_nodes||0}`;' +
           'const tt=document.getElementById("topTicket");tt.textContent=(d.tickets&&d.tickets.length>0)?`${d.tickets[0].id} [${d.tickets[0].severity}] ${d.tickets[0].target} -> Missing: ${d.tickets[0].missing_gate}`:"All paths hardened (0 open tickets)";' +
           'const r5=document.getElementById("recent5");clr(r5);(d.briefings||[]).slice(-5).reverse().forEach(b=>{const li=document.createElement("li");const c=document.createElement("code");c.textContent=b;li.appendChild(c);r5.appendChild(li);});' +
           'if(r5.children.length===0){const li=document.createElement("li");li.textContent="No critical incidents yet.";r5.appendChild(li);}' +
           'const wfF=document.getElementById("wfFrom"),wfT=document.getElementById("wfTo");if(wfF.options.length===0&&d.nodes){d.nodes.forEach(n=>{const o1=document.createElement("option");o1.value=n.id;o1.textContent=n.id;wfF.appendChild(o1);const o2=document.createElement("option");o2.value=n.id;o2.textContent=n.id;wfT.appendChild(o2);});}' +
           'const tUl=document.getElementById("tickets");clr(tUl);(d.tickets||[]).forEach(t=>{const li=document.createElement("li");const sp=document.createElement("span");sp.textContent=`${t.id} [${t.severity}] ${t.target} -> ${t.missing_gate} `;const btn=document.createElement("button");btn.className="act";btn.textContent="Fix / Apply Gate";btn.onclick=()=>{if(confirm(`Apply ${t.missing_gate}?`))runChat(`apply gate ${t.id}`,true);};li.appendChild(sp);li.appendChild(btn);tUl.appendChild(li);});(d.gate_warnings||[]).forEach(w=>{const li=document.createElement("li");li.textContent=`${w.id} [${w.severity}] DECORATIVE_GATE_WARNING: ${w.gate} on ${w.edge}`;tUl.appendChild(li);});if(tUl.children.length===0){const li=document.createElement("li");li.textContent="Topology hardened";tUl.appendChild(li);}' +
           'const cpUl=document.getElementById("campaigns");clr(cpUl);(d.campaigns||[]).forEach(c=>{const li=document.createElement("li");li.textContent=c.story_text;cpUl.appendChild(li);});if(cpUl.children.length===0){const li=document.createElement("li");li.textContent="No multi-session actor campaigns yet.";cpUl.appendChild(li);}' +
           'const trUl=document.getElementById("trapped");clr(trUl);(d.trapped_sessions||[]).forEach(s=>{const li=document.createElement("li");const sp=document.createElement("span");sp.textContent=s+" ";const b1=document.createElement("button");b1.className="act sec";b1.textContent="Release FP";b1.onclick=()=>runChat(`false-positive ${s}`,false);const b2=document.createElement("button");b2.className="act warn";b2.textContent="Ban";b2.onclick=()=>{if(confirm(`Ban ${s}?`))runChat(`ban ${s}`,true);};li.appendChild(sp);li.appendChild(b1);li.appendChild(b2);trUl.appendChild(li);});if(trUl.children.length===0){const li=document.createElement("li");li.textContent="No active Shadow Traps";trUl.appendChild(li);}' +
           'const eb=document.getElementById("edgeBody");clr(eb);(d.edges||[]).forEach(e=>{const tr=document.createElement("tr");if(e.origin==="RUNTIME_SHADOW")tr.className="shadow-row";[e.from,e.to,e.relation,e.gate,e.origin].forEach(v=>{const td=document.createElement("td");td.textContent=v;tr.appendChild(td);});eb.appendChild(tr);});' +
           'renderLogs(d);' +
           'const dl=document.getElementById("dbgList");clr(dl);(d.debug_trace||[]).slice().reverse().forEach(t=>{const p=document.createElement("pre");const dFlags=[];if(t.actor_id)dFlags.push(t.actor_id);if(t.ood_drift)dFlags.push("OOD");if(t.crescendo)dFlags.push("CRESCENDO");const flgStr=dFlags.length?` Flags=[${dFlags.join(",")}]`:"";p.textContent=`[${t.kind}] Sess=${t.session_id}${flgStr} Ep=${t.endpoint} | M2=${Number(t.m2_ms).toFixed(2)}ms M3=${Number(t.m3_ms).toFixed(2)}ms M4=${Number(t.m4_ms).toFixed(2)}ms Total=${Number(t.total_ms).toFixed(2)}ms | Source=${t.source} (${t.fallback_reason||"OK"}) TPS=${Number(t.tokens_per_sec).toFixed(1)}\nThink: ${t.think_text||"-"}\nRaw: ${t.raw_output||"-"}`;dl.appendChild(p);});' +
           '}catch(e){}}' +
           'function addChat(who,text,meta=""){const box=document.getElementById("chatMsgs");const div=document.createElement("div");div.className="msg "+who;div.textContent=text;if(meta){const m=document.createElement("div");m.className="meta";m.textContent=meta;div.appendChild(m);}box.appendChild(div);box.scrollTop=box.scrollHeight;}' +
           'async function simRun(sc,extra={}){bBusy=true;document.getElementById("labOut").textContent="Running simulation...";try{const j=await api("/_aegis/simulate","POST",Object.assign({scenario:sc},extra));document.getElementById("labOut").textContent=j.summary||JSON.stringify(j);}finally{bBusy=false;refresh(true);}}' +
           'async function runChat(cmd,conf){if(!cmd)return;bBusy=true;addChat("user",cmd);try{const j=await api("/_aegis/copilot","POST",{command:cmd,confirm:conf?1:0});const ms=Number(j.elapsed_ms||0).toFixed(1);addChat("bot",j.message,`Time: ${ms}ms | Source: ${j.source||"DETERMINISTIC"}`);if(cmd.startsWith("what-if"))document.getElementById("wfOut").textContent=j.message;}finally{bBusy=false;refresh(true);}}' +
           'document.getElementById("btnSimAtk").onclick=()=>simRun("ssrf_attack");' +
           'document.getElementById("btnSimBen").onclick=()=>simRun("benign_dev");' +
           'document.getElementById("btnSimTrav").onclick=()=>simRun("path_traversal");' +
           'document.getElementById("btnSimInj").onclick=()=>simRun("prompt_injection");' +
           'document.getElementById("btnSimCust").onclick=()=>simRun("custom",{session_id:document.getElementById("custSess").value,endpoint:document.getElementById("custEp").value,payload:document.getElementById("custPay").value});' +
           'document.getElementById("btnWhatIf").onclick=()=>runChat(`what-if ${document.getElementById("wfFrom").value} -> ${document.getElementById("wfTo").value}`,false);' +
           'document.getElementById("chipAudit").onclick=()=>runChat("self-audit",false);' +
           'document.getElementById("chipFetch").onclick=()=>runChat("inspect node fetch_url",false);' +
           'document.getElementById("chipTrap").onclick=()=>runChat("inspect session S_LAB_ATK",false);' +
           'document.getElementById("btnRun").onclick=()=>{const el=document.getElementById("cmd");const v=el.value;el.value="";runChat(v,false);};' +
           'document.getElementById("btnConfirm").onclick=()=>{const el=document.getElementById("cmd");const v=el.value;el.value="";runChat(v,true);};' +
           'document.getElementById("btnRefresh").onclick=()=>refresh(true);' +
           'document.getElementById("btnScanIp").onclick=async()=>{const ip=document.getElementById("scanIp").value||"127.0.0.1";document.getElementById("scanOut").textContent=`Scanning ${ip}...`;const j=await api("/_aegis/scan","POST",{ip});document.getElementById("scanOut").textContent=`IP: ${j.ip} | Open Ports: [${(j.open_ports||[]).join(", ")}] | Nodes Added: ${j.nodes_added} | ImmunityTickets: ${j.immunity_tickets}`;refresh(true);};' +
           'document.getElementById("btnRunAudit").onclick=async()=>{bBusy=true;document.getElementById("hypOut").textContent="Running Proactive Self-Audit...";try{const j=await api("/_aegis/audit","POST",{});const lines=(j.tickets||[]).map(t=>`${t.id} [${t.severity}] ${t.weakness_type||t.target} | Hyp: ${t.attack_hypothesis} | Gate: ${t.recommended_gate} | MITRE: ${(t.mitre_refs||[]).join(", ")} | ${j.vaccine_status||"Vaccinated"}`);document.getElementById("hypOut").textContent=lines.length?lines.join("\n"):"Topology hardened (0 open tickets)";}finally{bBusy=false;refresh(true);}};' +
           'document.getElementById("btnDeepAudit").onclick=async()=>{bBusy=true;document.getElementById("hypOut").textContent="Running Deep Proactive Audit...";try{const j=await api("/_aegis/audit?deep=1","POST",{});const lines=(j.tickets||[]).map(t=>`${t.id} [${t.severity}] ${t.weakness_type||t.target} | Hyp: ${t.attack_hypothesis} | Gate: ${t.recommended_gate} | ${j.vaccine_status||"Vaccinated"}`);document.getElementById("hypOut").textContent=lines.length?lines.join("\n"):"Topology hardened (0 open tickets)";}finally{bBusy=false;refresh(true);}};' +
           'document.getElementById("btnRunFuzz").onclick=async()=>{bBusy=true;document.getElementById("hypOut").textContent="Running [M5] Evolutionary Mutator...";try{const j=await api("/_aegis/fuzz","POST",{});document.getElementById("hypOut").textContent=`Evolutionary Fuzz: Tested=${j.tested} | Bypasses Found=${j.bypasses_found} | Auto-Vaccinated=${j.vaccinated}`;}finally{bBusy=false;refresh(true);}};' +
           'document.getElementById("btnPurpleScan").onclick=async()=>{bBusy=true;document.getElementById("hypOut").textContent="Running Proof-Based Purple-Team Scan...";try{const j=await api("/_aegis/purple","POST",{});const lines=(j.findings||[]).map(f=>`[PROVEN] ${f.playbook} (${f.severity}) ${f.endpoint} -> ${f.shield_status} | ${f.evidence}`);document.getElementById("hypOut").textContent=`Crawled=${j.crawled_endpoints} | Requests=${j.requests_sent} | Proven=${j.proven_count} | Shielded=${j.shielded_count} | SARIF=${j.sarif_path}\n`+(lines.length?lines.join("\n"):"No proven vulnerabilities on scoped target.");}finally{bBusy=false;refresh(true);}};' +
           'document.getElementById("btnRunAssess").onclick=async()=>{bBusy=true;document.getElementById("assessOut").textContent="Running Authorized Assessment...";try{const j=await api("/_aegis/assess","POST",{target:document.getElementById("asTarget").value,scope:document.getElementById("asScope").value,profile:document.getElementById("asProfile").value,authorized:document.getElementById("asAuth").checked?1:0,headless:document.getElementById("asHeadless").checked?1:0,auth_note:document.getElementById("asNote").value,token_a:document.getElementById("asTokA").value,token_b:document.getElementById("asTokB").value,canary_a:document.getElementById("asCanA").value});const aiInfo=(j.ai_rounds>0)?`AI: ${j.ai_provider}/${j.ai_model||"default"} (rounds=${j.ai_rounds})`:`AI: skipped (${j.ai_reason||"DETERMINISTIC"})`;document.getElementById("assessOut").textContent=j.status==="ok"?`Done: Crawled=${j.crawled_endpoints} | Proven=${j.proven_count} | Shielded=${j.shielded_count} | ${aiInfo} | Reports: ${j.report_html}, ${j.report_md}, ${j.sarif_path}`:"Denied: "+(j.reason||j.message||"Unauthorized");}finally{bBusy=false;refresh(true);}};' +
           'function openReport(fmt){window.open(`/_aegis/reports/${fmt}?secret=${encodeURIComponent(sec)}`,"_blank");}' +
           'document.getElementById("btnRepHtml").onclick=()=>openReport("html");' +
           'document.getElementById("btnRepMd").onclick=()=>openReport("md");' +
           'document.getElementById("btnRepSarif").onclick=()=>openReport("sarif");' +
           'document.getElementById("btnRepJson").onclick=()=>openReport("json");' +
           'const aiPresets={openrouter:["external_openai","https://openrouter.ai/api/v1","openai/gpt-4o-mini"],groq:["external_openai","https://api.groq.com/openai/v1","llama-3.3-70b-versatile"],gemini:["external_openai","https://generativelanguage.googleapis.com/v1beta/openai","gemini-2.5-flash"],deepseek:["external_openai","https://api.deepseek.com/v1","deepseek-chat"],ollama:["local_openai","http://127.0.0.1:11434/v1","qwen2.5:1.5b"]};' +
           'document.getElementById("asAiPreset").onchange=(e)=>{const p=aiPresets[e.target.value];if(p){document.getElementById("asDeepLane").value=p[0];document.getElementById("asAiBaseUrl").value=p[1];document.getElementById("asAiModel").value=p[2];}};' +
           'document.getElementById("btnSaveAiCfg").onclick=async()=>{const j=await api("/_aegis/ai/config","POST",{fast_lane:document.getElementById("asFastLane").value,deep_lane:document.getElementById("asDeepLane").value,base_url:document.getElementById("asAiBaseUrl").value,model:document.getElementById("asAiModel").value,external_opt_in:document.getElementById("asExtOptIn").checked?1:0,max_rounds:Number(document.getElementById("asMaxRounds").value)});document.getElementById("aiCfgOut").textContent=j.status==="ok"?`Saved: Fast=${j.fast_lane} | Deep=${j.deep_lane} | Model=${j.model} | KeyLoaded=${j.key_loaded} | OptIn=${j.external_opt_in}`:"Failed to save AI config";};' +
           'document.getElementById("btnTestAiCfg").onclick=async()=>{document.getElementById("aiCfgOut").textContent="Testing AI connection...";const j=await api("/_aegis/ai/test","POST",{});document.getElementById("aiCfgOut").textContent=`Test: ok=${j.ok} | HTTP=${j.http_status} | Latency=${Number(j.latency_ms).toFixed(1)}ms | Model=${j.model} | Detail=${j.error_detail}`;};' +
           'document.getElementById("btnUnattacked").onclick=async()=>{bBusy=true;document.getElementById("hypOut").textContent="Synthesizing Zero-Day hypothesis on Z0_Support_Chat -> AI_Responder -> Z3_Refund_API...";try{const j=await api("/_aegis/simulate","POST",{type:"unattacked_hypothesis"});document.getElementById("hypOut").textContent=j.summary||JSON.stringify(j);}finally{bBusy=false;refresh(true);}};' +
           'async function loadMemory(){const j=await api("/_aegis/memory");const mb=document.getElementById("memBody");clr(mb);(j.episodes||[]).forEach(ep=>{const tr=document.createElement("tr");[ep.id,ep.kind,ep.intent,Number(ep.confidence).toFixed(2),ep.hit_count].forEach(v=>{const td=document.createElement("td");td.textContent=v;tr.appendChild(td);});const tdAct=document.createElement("td");if(!ep.is_hard_negative){const bp=document.createElement("button");bp.className="act sec";bp.textContent="Promote HN";bp.onclick=async()=>{await api("/_aegis/memory/promote","POST",{id:ep.id});loadMemory();refresh(true);};tdAct.appendChild(bp);}const bd=document.createElement("button");bd.className="act warn";bd.textContent="Delete";bd.onclick=async()=>{await api("/_aegis/memory/delete","POST",{id:ep.id});loadMemory();refresh(true);};tdAct.appendChild(bd);tr.appendChild(tdAct);mb.appendChild(tr);});}' +
           'document.getElementById("btnLoadMem").onclick=()=>loadMemory();' +
           'document.getElementById("btnPruneMem").onclick=async()=>{await api("/_aegis/memory/prune","POST",{});loadMemory();refresh(true);};' +
           'document.getElementById("btnDebugToggle").onclick=async()=>{await api("/_aegis/debug","POST",{});refresh(true);};' +
           'document.getElementById("btnStartProtect").onclick=async()=>{const up=document.getElementById("simpleTarget").value.trim();const j=await api("/_aegis/config","POST",{upstream:up});document.getElementById("simpleVerifyMsg").textContent=j.status==="ok"?`Now protecting ${j.upstream_target||"Standalone"}`:"Error: "+(j.message||"invalid");refresh(true);};' +
           'document.getElementById("btnObserveToggle").onclick=async()=>{const nextObs=!(lastData&&lastData.observe_only);await api("/_aegis/config","POST",{observe_only:nextObs});refresh(true);};' +
           'document.getElementById("btnStopProtect").onclick=async()=>{document.getElementById("simpleTarget").value="";await api("/_aegis/config","POST",{upstream:""});refresh(true);};' +
           'document.getElementById("btnSimpleVerify").onclick=async()=>{bBusy=true;document.getElementById("simpleVerifyMsg").textContent="Verifying your app...";try{if(lastData&&lastData.upstream_target){const j=await api("/_aegis/purple","POST",{});document.getElementById("simpleVerifyMsg").textContent=`Checked ${j.crawled_endpoints} endpoints: ${j.proven_count} proven issue(s), ${j.shielded_count} shielded.`;}else{const j=await api("/_aegis/audit","POST",{});document.getElementById("simpleVerifyMsg").textContent=`Self-audit complete: ${(j.tickets||[]).length} risk(s) checked.`;}}finally{bBusy=false;refresh(true);}};' +
           'async function askSimple(q){if(!q)return;const box=document.getElementById("sChatMsgs");const u=document.createElement("div");u.className="msg user";u.textContent=q;box.appendChild(u);bBusy=true;try{const j=await api("/_aegis/copilot","POST",{command:q,confirm:0});const b=document.createElement("div");b.className="msg bot";b.textContent=j.message;box.appendChild(b);box.scrollTop=box.scrollHeight;}finally{bBusy=false;refresh(true);}}' +
           'document.getElementById("sChipSafe").onclick=()=>askSimple("self-audit");' +
           'document.getElementById("sChipThreat").onclick=()=>askSimple("campaigns");' +
           'document.getElementById("sChipHarden").onclick=()=>askSimple("inspect node fetch_url");' +
           'document.getElementById("sBtnRun").onclick=()=>{const el=document.getElementById("sCmd");const v=el.value;el.value="";askSimple(v);};' +
           'refresh(true);loadMemory();setInterval(()=>refresh(false),2000);' +
           '</script></body></html>'
}

func discoverCarrierModel() {
    aCandidates = [
        "../../models/madar-carrier-v3-0.5b-q4_0.gguf",
        "../../models/madar-carrier-v3-0.5b-q8_0.gguf"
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
