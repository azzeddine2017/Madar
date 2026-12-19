/*
* Test Suite: tests/test_m3_radar.ring
* Description: Verifies Shannon entropy, EWMA baseline drift, multi-step
*              Kill-Chain correlation (GREEN -> YELLOW -> ORANGE), and
*              benign high-volume cron false-positive resilience.
*/

load "../core/m1_self_model.ring"
load "../core/m3_radar.ring"

func main() {
    nPassed = 0
    nTotal  = 4
    ? "=== Test [M3] BehavioralRadar ==="

    oM3 = new BehavioralRadar()
    oM1 = new SystemSelfModel()
    oM1.addNode("fetch_url", "COMPONENT", 1, "HIGH", "URL fetcher")

    # 1. Shannon entropy check
    nLowEnt  = oM3.shannonEntropy("aaaaaaaaaa")
    nHighEnt = oM3.shannonEntropy("a9F!k2Z#x8Q$m4L@p1R")
    if nLowEnt < 0.5 and nHighEnt > 3.5 {
        ? "[PASS] 1. Shannon entropy distinguished low vs high entropy."
        nPassed++
    else
        ? "[FAIL] 1. Shannon entropy failed."
    }

    # Seed normal EWMA baseline
    for i = 1 to 5 {
        oM3.observeEvent("S_BASE", "/proxy", "GET /status", 12.0, false, [], false, oM1, "fetch_url")
    }
    oBase = oM3.getBaseline("/proxy")
    if oBase != NULL and oBase[:sample_count] = 5 {
        ? "[PASS] 2. EWMA baseline updated for GREEN traffic."
        nPassed++
    else
        ? "[FAIL] 2. EWMA baseline failed."
    }

    # 3. Slow multi-step Kill-Chain correlation (Oracle -> Evasion -> Exploit)
    r1 = oM3.observeEvent("S_ATK", "/proxy", "GET /err1", 110.0, true, ["ORACLE_PROBING"], true, oM1, "fetch_url")
    r2 = oM3.observeEvent("S_ATK", "/proxy", "http://0x7f000001/meta", 15.0, false, ["PARSER_DIFFERENTIAL", "BOUNDARY_ESCAPE"], true, oM1, "fetch_url")
    if (r1[:zone] = "YELLOW" or r1[:zone] = "ORANGE") and
       (r2[:zone] = "ORANGE" or r2[:zone] = "RED") and r2[:dossier] != NULL {
        ? "[PASS] 3. Multi-step Kill-Chain escalated to ORANGE/RED with Dossier."
        nPassed++
    else
        ? "[FAIL] 3. Escalation failed: r1=" + r1[:zone] + " r2=" + r2[:zone]
    }

    # 4. Benign high-volume cron without M1/M2 primitives MUST NOT trigger RED
    bHitRed = false
    for i = 1 to 10 {
        rCron = oM3.observeEvent("S_CRON", "/proxy", "CRON_HEARTBEAT_BATCH_PAYLOAD_00000000000000000000000", 250.0, true, [], false, oM1, "")
        if rCron[:zone] = "RED" { bHitRed = true }
    }
    if not bHitRed {
        ? "[PASS] 4. Benign anomalous cron capped below RED (anti-false-positive)."
        nPassed++
    else
        ? "[FAIL] 4. Benign cron falsely triggered RED."
    }

    ? f"=== M3 Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}
