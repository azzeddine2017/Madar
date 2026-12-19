/*
* Test Suite: tests/test_e2e_wargame.ring
* Description: Full end-to-end War-Game simulation:
*              Scenario A: Unknown multi-step hex SSRF attack -> M3 escalation ->
*                          M4 prediction -> M5 Shadow Trap + Canary trigger ->
*                          M6 briefing + M2 episodic learning.
*              Scenario B: Legitimate developer submitting Ring/SQLi docs ->
*                          M3 + M4 Hard Negative -> ALLOW_AND_LOG without disruption.
*/

load "../aegis_app.ring"

func main() {
    nPassed = 0
    nTotal  = 2
    ? "=== Test [E2E] MadarAegis War-Game Simulation ==="

    oApp = new MadarAegisApp()
    oApp.seedDefaultTopology()

    # Seed normal baseline on /proxy and /docs
    for i = 1 to 4 {
        oApp.processEvent("S_WARM", "/proxy", "GET /health", 10.0, false, "docs_api")
        oApp.processEvent("S_WARM", "/docs", "Ring language guide", 12.0, false, "docs_api")
    }

    # --- Scenario A: Unknown multi-step hex SSRF attack ---
    rA1 = oApp.processEvent("S_ATK_99", "/proxy", "GET /probe_err", 120.0, true, "fetch_url", ["error_burst"])
    rA2 = oApp.processEvent("S_ATK_99", "/proxy", "http://0x7f000001/latest/meta-data/", 18.0, false, "fetch_url")

    bTrapped = (rA2[:action] = "DECEIVE_AND_TRAP" or rA2[:action] = "CONTAIN_AND_BRIEF") and
               oApp.oM5.isTrapped("S_ATK_99") and rA2[:shadow] != NULL

    cCanary = ""
    if rA2[:shadow] != NULL { cCanary = rA2[:shadow][:canary_token] }
    oLeak = oApp.inspectOutbound("S_ATK_99", "exfil=" + cCanary)

    # Verify trapped-session persistence on subsequent normal-looking request
    rA3 = oApp.processEvent("S_ATK_99", "/proxy", "GET /health", 10.0, false, "fetch_url")

    bHasBlast = (len(oApp.aBriefings) >= 1 and substr(oApp.aBriefings[1], "BlastRadius=internal_meta,net_out") > 0)
    bPersist  = (rA3[:action] = "DECEIVE_AND_TRAP" and rA3[:shadow] != NULL)

    if bTrapped and oLeak[:leaked] = true and oApp.oM5.isCapabilityRevoked("S_ATK_99", "NET_OUT") and
       bHasBlast and bPersist and oApp.oM2.oMemory.count() >= 1 {
        ? "[PASS] Scenario A: Hex SSRF -> M3 escalation -> M4 trap -> BlastRadius -> Canary leak -> Trapped persistence."
        nPassed++
    else
        ? "[FAIL] Scenario A failed. Action=" + rA2[:action] + " Leaked=" + oLeak[:leaked] + " Blast=" + bHasBlast + " Persist=" + bPersist
    }

    # --- Scenario B: Legitimate developer submitting SQLi documentation ---
    cDocPayload = "In Ring SQLite, use PreparedStmt to prevent UNION SELECT injection."
    oApp.oM6.markFalsePositive("S_DEV_SEED", "/docs", cDocPayload, ["CONTROL_PLANE_CROSSING"])

    rB1 = oApp.processEvent("S_DEV_42", "/docs", "GET /docs/sqlite", 14.0, false, "docs_api")
    rB2 = oApp.processEvent("S_DEV_42", "/docs", cDocPayload, 16.0, false, "docs_api")

    if rB2[:action] = "ALLOW_AND_LOG" and not oApp.oM5.isTrapped("S_DEV_42") {
        ? "[PASS] Scenario B: Legitimate developer SQLi docs -> ALLOW_AND_LOG without disruption."
        nPassed++
    else
        ? "[FAIL] Scenario B failed. Action=" + rB2[:action]
    }

    ? f"=== E2E Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}
