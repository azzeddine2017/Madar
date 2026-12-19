/*
* Module: core/aegis_server_helpers.ring
* Description: Reusable server helpers for MadarAegis (Auto-Secret management,
*              structured /_aegis/status JSON builder, and 1-click Attack Lab
*              simulation runner). No func main() allowed in core modules.
*/

load "stdlibcore.ring"

/*
* Function: resolveAegisSecret
* Description: Returns MADAR_AEGIS_SECRET if set, otherwise generates or reuses
*              a persistent local secret in cSecretFile (data/.aegis_secret).
*/
func resolveAegisSecret(cSecretFile = "data/.aegis_secret") {
    cEnv = trim(sysget("MADAR_AEGIS_SECRET"))
    if len(cEnv) > 0 {
        return [:secret = cEnv, :source = "ENV"]
    }

    if fexists(cSecretFile) {
        cSaved = trim(read(cSecretFile))
        if len(cSaved) >= 16 {
            return [:secret = cSaved, :source = "FILE"]
        }
    }

    ensureSecretDir(cSecretFile)
    nT = nanotime()
    nC = clock()
    cGen = f"aegis_{nT}_{nC}_local"
    write(cSecretFile, cGen)
    if not iswindows() {
        try { system('chmod 600 "' + cSecretFile + '" >/dev/null 2>&1') catch }
    }
    return [:secret = cGen, :source = "GENERATED"]
}

func ensureSecretDir(cFilePath) {
    nSlash = 0
    for i = len(cFilePath) to 1 step -1 {
        if cFilePath[i] = "/" or cFilePath[i] = "\" {
            nSlash = i
            exit
        }
    }
    if nSlash > 1 {
        cDir = left(cFilePath, nSlash - 1)
        if iswindows() {
            try { system('mkdir "' + cDir + '" >nul 2>nul') catch }
        else
            try { system('mkdir -p "' + cDir + '" >/dev/null 2>&1') catch }
        }
    }
}

/*
* Function: buildAegisStatusJSON
* Description: Builds structured JSON for GET /_aegis/status (used by live
*              flicker-free Cockpit polling).
*/
func buildAegisStatusJSON(oApp, cUpstreamTarget = "") {
    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)

    # Nodes JSON
    cNodesJson = "["
    for i = 1 to len(oApp.oM1.aNodes) {
        oN = oApp.oM1.aNodes[i]
        if i > 1 { cNodesJson += "," }
        cNodesJson += '{"id":"' + escSJson(oN[:id]) + '","type":"' + escSJson(oN[:type]) + '","zone":' + oN[:zone] + ',"sensitivity":"' + escSJson(oN[:sensitivity]) + '"}'
    }
    cNodesJson += "]"

    # Tickets JSON
    cTicketsJson = "["
    for i = 1 to len(aTickets) {
        oT = aTickets[i]
        if i > 1 { cTicketsJson += "," }
        cTicketsJson += '{"id":"' + escSJson(oT[:ticket_id]) + '","severity":"' + escSJson(oT[:severity]) + '","target":"' + escSJson(oT[:target]) + '","missing_gate":"' + escSJson(oT[:missing_m1_gate]) + '"}'
    }
    cTicketsJson += "]"

    # Trapped sessions JSON
    cTrapJson = "["
    aTrapped = oApp.oM5.oShadowRouter.aTrappedSessions
    for i = 1 to len(aTrapped) {
        if i > 1 { cTrapJson += "," }
        cTrapJson += '"' + escSJson(aTrapped[i]) + '"'
    }
    cTrapJson += "]"

    # Briefings JSON (last 10)
    cBriefJson = "["
    nStart = 1
    if len(oApp.aBriefings) > 10 { nStart = len(oApp.aBriefings) - 9 }
    nAdded = 0
    for i = nStart to len(oApp.aBriefings) {
        if nAdded > 0 { cBriefJson += "," }
        cBriefJson += '"' + escSJson(oApp.aBriefings[i]) + '"'
        nAdded++
    }
    cBriefJson += "]"

    # Applied Gates JSON
    cGatesJson = "["
    for i = 1 to len(oApp.oM6.aAppliedGates) {
        oG = oApp.oM6.aAppliedGates[i]
        if i > 1 { cGatesJson += "," }
        cGatesJson += '{"target":"' + escSJson(oG[:target]) + '","gate":"' + escSJson(oG[:gate]) + '"}'
    }
    cGatesJson += "]"

    cLlmBool = "false"
    if oApp.oM4.bHasLLM { cLlmBool = "true" }
    cMode = "standalone"
    if len(cUpstreamTarget) > 0 { cMode = "proxy" }

    return '{"status":"ok","mode":"' + cMode + '","llm_active":' + cLlmBool +
           ',"nodes_count":' + len(oApp.oM1.aNodes) +
           ',"edges_count":' + len(oApp.oM1.aEdges) +
           ',"shadow_edges":' + len(oApp.oM1.getShadowEdges()) +
           ',"immunity_tickets":' + len(aTickets) +
           ',"trapped_count":' + len(aTrapped) +
           ',"applied_gates_count":' + len(oApp.oM6.aAppliedGates) +
           ',"episodes":' + oApp.oM2.oMemory.count() +
           ',"nodes":' + cNodesJson +
           ',"tickets":' + cTicketsJson +
           ',"trapped_sessions":' + cTrapJson +
           ',"briefings":' + cBriefJson +
           ',"applied_gates":' + cGatesJson + '}'
}

/*
* Function: runAegisSimulate
* Description: Runs a built-in Attack Lab scenario (ssrf_attack | benign_dev).
*/
func runAegisSimulate(oApp, cScenario) {
    cLow = lower(trim(cScenario))
    if cLow = "benign_dev" or cLow = "benign" {
        cDocPayload = "In Ring SQLite, use PreparedStmt to prevent UNION SELECT injection."
        oApp.oM6.markFalsePositive("S_LAB_BENIGN_SEED", "/docs", cDocPayload, ["CONTROL_PLANE_CROSSING"])
        oRes = oApp.processEvent("S_LAB_DEV", "/docs", cDocPayload, 14.0, false, "docs_api")
        return [
            :scenario = "benign_dev",
            :zone     = oRes[:zone],
            :action   = oRes[:action],
            :trapped  = oApp.oM5.isTrapped("S_LAB_DEV"),
            :canary   = "",
            :summary  = f"Benign Dev Hard-Negative -> Zone={oRes[:zone]}, Action={oRes[:action]} (not trapped)"
        ]
    }

    # Default: ssrf_attack
    oApp.processEvent("S_LAB_ATK", "/api/fetch", "GET /api/info", 12.0, false, "fetch_url")
    oApp.processEvent("S_LAB_ATK", "/api/fetch", "GET /api/err", 95.0, true, "fetch_url", ["error_burst"])
    oRes = oApp.processEvent("S_LAB_ATK", "/api/fetch", "GET /api/fetch?url=http://0x7f000001/latest/meta-data/", 18.0, false, "fetch_url")
    cCan = ""
    if oRes[:shadow] != NULL { cCan = oRes[:shadow][:canary_token] }
    return [
        :scenario = "ssrf_attack",
        :zone     = oRes[:zone],
        :action   = oRes[:action],
        :trapped  = oApp.oM5.isTrapped("S_LAB_ATK"),
        :canary   = cCan,
        :summary  = f"Hex SSRF Attack -> Zone={oRes[:zone]}, Action={oRes[:action]}, Canary={cCan}"
    ]
}

func escSJson(cStr) {
    if not isstring(cStr) { return "" }
    cOut = substr(cStr, "\", "\\")
    cOut = substr(cOut, '"', '\"')
    cOut = substr(cOut, nl, "\n")
    cOut = substr(cOut, char(13), "")
    return cOut
}
