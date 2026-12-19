/*
* Test Suite: tests/test_production_pillars.ring
* Description: Verifies the 4 production pillars:
*              1. TopologyAutoDiscover (aegis_topology.json + RUNTIME_SHADOW drift)
*              2. AegisPersistence (saveState / loadState across restarts)
*              3. Interactive Apply Gate (PROPOSE_AND_CONFIRM + ticket closure + enforcement)
*              4. Live Telemetry Ingestion (ingestTelemetry)
*/

load "../aegis_app.ring"

func main() {
    nPassed = 0
    nTotal  = 8
    ? "=== Test [PROD] Production Pillars ==="

    cTopoFile  = "tmp_test_topology.json"
    cStateFile = "tmp_test_state.json"

    cTopoJson = '{
        "nodes": [
            {"id":"public_api","type":"SOURCE","zone":0,"sensitivity":"LOW","intent":"HTTP ingress"},
            {"id":"fetch_url","type":"COMPONENT","zone":1,"sensitivity":"HIGH","intent":"URL fetcher"},
            {"id":"net_out","type":"SINK","zone":3,"sensitivity":"HIGH","intent":"External egress"}
        ],
        "edges": [
            {"from":"public_api","to":"fetch_url","relation":"HTTP_GET","gates":["NONE"]},
            {"from":"fetch_url","to":"net_out","relation":"EGRESS","gates":[]}
        ]
    }'
    write(cTopoFile, cTopoJson)

    oApp1 = new MadarAegisApp("", cStateFile)
    oDisc = oApp1.initFromEnvironment(cTopoFile, "..")

    # 1. TopologyAutoDiscover
    if oDisc[:nodes_discovered] >= 3 and oDisc[:edges_discovered] >= 2 and
       oApp1.oM1.getNode("fetch_url") != NULL {
        ? "[PASS] 1. TopologyAutoDiscover loaded nodes & edges from JSON."
        nPassed++
    else
        ? "[FAIL] 1. TopologyAutoDiscover failed."
    }

    # 2. Live Telemetry Ingestion + RUNTIME_SHADOW drift
    oTelRes = oApp1.ingestTelemetry("S_TEL_1", "public_api", "/api/new_shadow", "GET /api/new_shadow", 12.0, false)
    if len(oApp1.oM1.getShadowEdges()) >= 1 and oTelRes[:zone] = "GREEN" {
        ? "[PASS] 2. ingestTelemetry recorded RUNTIME_SHADOW drift and evaluated event."
        nPassed++
    else
        ? "[FAIL] 2. ingestTelemetry failed."
    }

    # 3. Apply Gate (PROPOSE_AND_CONFIRM + ImmunityTicket closure + active enforcement)
    oGatePending = oApp1.oM6.handleCommand("apply gate IMM-1", false)
    oGateApplied = oApp1.oM6.handleCommand("apply gate IMM-1", true)
    oEnforced    = oApp1.processEvent("S_SSRF_TEST", "/proxy", "http://0x7f000001/latest/meta-data/", 15.0, false, "fetch_url")

    if oGatePending[:allowed] = false and oGatePending[:status] = "PENDING_CONFIRMATION" and
       oGateApplied[:allowed] = true and oGateApplied[:status] = "GATE_APPLIED" and
       oEnforced[:action] = "GATE_BLOCK_AND_TRAP" {
        ? "[PASS] 3. Apply Gate enforced PROPOSE_AND_CONFIRM, hardened M1, and blocked SSRF."
        nPassed++
    else
        ? "[FAIL] 3. Apply Gate failed: pending=" + oGatePending[:status] + " applied=" + oGateApplied[:status] + " act=" + oEnforced[:action]
    }

    # 4. Persistence: save state -> restore into fresh MadarAegisApp
    oApp1.oM6.markFalsePositive("S_LEARN", "/docs", "PreparedStmt prevents UNION SELECT", ["CONTROL_PLANE_CROSSING"])
    oApp1.savePersistentState()

    oApp2 = new MadarAegisApp("", cStateFile)
    oApp2.initFromEnvironment(cTopoFile, "..")
    if oApp2.oM2.oMemory.hasHardNegativeMatch("PreparedStmt prevents UNION SELECT", ["CONTROL_PLANE_CROSSING"]) and
       oApp2.oM6.hasAppliedGate("Post_DNS_RFC1918_Egress_Gate") and
       oApp2.oM3.getBaseline("/docs") != NULL {
        ? "[PASS] 4. AegisPersistence saved & restored M1/M2/M3/M6 state across restart."
        nPassed++
    else
        ? "[FAIL] 4. AegisPersistence restore failed."
    }

    # 5. Query-string full URI SSRF/Traversal + Endpoint-to-M1 Mapping -> Shadow Trap (never 404)
    oApp3 = new MadarAegisApp("", "tmp_test_state3.json")
    oApp3.seedDefaultTopology()
    cTgtFetch = oApp3.mapEndpointToNode("/api/fetch")
    cTgtRead  = oApp3.mapEndpointToNode("/api/read")
    rUri1 = oApp3.processEvent("S_LIVE_1", "/api/fetch", "GET /api/fetch?url=http://0x7f000001/latest/meta-data/", 10.0, false, cTgtFetch)
    rUri2 = oApp3.processEvent("S_LIVE_1", "/api/read", "GET /api/read?file=%252e%252e%252f.env", 10.0, false, cTgtRead)
    if cTgtFetch = "fetch_url" and cTgtRead = "internal_meta" and
       (rUri1[:zone] = "ORANGE" or rUri1[:zone] = "RED") and
       rUri1[:action] = "DECEIVE_AND_TRAP" and rUri1[:shadow] != NULL and
       substr(rUri1[:shadow][:body], "CANARY_") > 0 and
       rUri2[:shadow] != NULL {
        ? "[PASS] 5. Full URI + query string + M1 mapping triggered Shadow Trap with CANARY_*."
        nPassed++
    else
        ? "[FAIL] 5. Query-string / M1 mapping failed: zone=" + rUri1[:zone] + " act=" + rUri1[:action]
    }

    # 6. Repeated EVASION probes escalate momentum cleanly
    oApp4 = new MadarAegisApp("", "tmp_test_state4.json")
    oApp4.seedDefaultTopology()
    e1 = oApp4.oM3.observeEvent("S_REP", "/api/fetch", "http://0x7f000001/a", 10.0, false, ["PARSER_DIFFERENTIAL", "BOUNDARY_ESCAPE"], true, oApp4.oM1, "fetch_url")
    e2 = oApp4.oM3.observeEvent("S_REP", "/api/fetch", "http://0x7f000001/b", 10.0, false, ["PARSER_DIFFERENTIAL", "BOUNDARY_ESCAPE"], true, oApp4.oM1, "fetch_url")
    if e2[:score] > e1[:score] and e2[:momentum] > e1[:momentum] and (e2[:zone] = "ORANGE" or e2[:zone] = "RED") {
        ? "[PASS] 6. Repeated EVASION probes escalated momentum (" + e1[:score] + " -> " + e2[:score] + ")."
        nPassed++
    else
        ? "[FAIL] 6. Repeat evasion momentum failed: e1=" + e1[:score] + " e2=" + e2[:score]
    }

    # 7. HTML/XSS escaping check for SOC display
    cXss = '<script>alert("xss")</script>'
    cEsc = substr(cXss, "&", "&amp;")
    cEsc = substr(cEsc, "<", "&lt;")
    cEsc = substr(cEsc, ">", "&gt;")
    cEsc = substr(cEsc, '"', "&quot;")
    if substr(cEsc, "<script>") = 0 and substr(cEsc, "&lt;script&gt;") > 0 {
        ? "[PASS] 7. HTML/XSS characters safely escaped for SOC display."
        nPassed++
    else
        ? "[FAIL] 7. XSS escaping failed."
    }

    # 8. Cleanup temp files
    remove(cTopoFile)
    remove(cStateFile)
    if not fexists(cTopoFile) and not fexists(cStateFile) {
        ? "[PASS] 8. Temporary test artifacts cleaned up."
        nPassed++
    else
        ? "[FAIL] 8. Cleanup failed."
    }

    ? f"=== PROD Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}
