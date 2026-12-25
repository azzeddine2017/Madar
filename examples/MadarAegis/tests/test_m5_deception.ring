/*
* Test Suite: tests/test_m5_deception.ring
* Description: Verifies Canary leak detection (100% certainty), Shadow Trap
*              isolation, Surgical capability revocation, and ProactiveRedTeamer.
*/

load "../core/m1_self_model.ring"
load "../core/m2_primitives.ring"
load "../core/m4_hacker_brain.ring"
load "../core/m5_deception.ring"

func main() {
    nPassed = 0
    nTotal  = 6
    ? "=== Test [M5] DeceptionEngine & ProactiveRedTeamer ==="

    oM5 = new DeceptionEngine()

    # 1. Shadow Trap isolation & Canary issuance
    oTrap = oM5.respondInShadow("S_TRAP_1", "/proxy", "http://0x7f000001/meta")
    if oTrap[:status] = 200 and oTrap[:is_shadow] = true and
       substr(oTrap[:canary_token], "CANARY_") > 0 and
       substr(oTrap[:body], "REAL_PROD_SECRET") = 0 {
        ? "[PASS] 1. Shadow Trap returned isolated mock JSON with Canary."
        nPassed++
    else
        ? "[FAIL] 1. Shadow Trap isolation failed."
    }

    # 2. Canary leak detection (100% certainty)
    cCanary = oTrap[:canary_token]
    oLeak = oM5.checkCanaryLeak("Exfiltrating token: " + cCanary)
    if oLeak[:leaked] = true and oLeak[:certainty] = 1.0 and oLeak[:session_id] = "S_TRAP_1" {
        ? "[PASS] 2. Canary leak detected with 100% certainty."
        nPassed++
    else
        ? "[FAIL] 2. Canary leak detection failed."
    }

    # 3. Surgical capability revocation
    oM5.revokeCapability("S_TRAP_1", "NET_OUT")
    if oM5.isCapabilityRevoked("S_TRAP_1", "NET_OUT") and
       not oM5.isCapabilityRevoked("S_OTHER", "NET_OUT") {
        ? "[PASS] 3. SurgicalRevoker isolated NET_OUT revocation to S_TRAP_1."
        nPassed++
    else
        ? "[FAIL] 3. SurgicalRevoker failed."
    }

    # 4. Proactive Self-Red-Teamer discovers un-gated path & recommends target-aware gate
    oM1 = new SystemSelfModel()
    oM1.addNode("public_api", "SOURCE", 0, "LOW", "Ingress")
    oM1.addNode("fetch_url", "COMPONENT", 1, "HIGH", "URL fetcher")
    oM1.addNode("net_out", "SINK", 3, "HIGH", "External egress")
    oM1.addEdge("public_api", "fetch_url", "GET", ["NONE"])
    oM1.addEdge("fetch_url", "net_out", "EGRESS", [])

    oM2 = new AttackPrimitives()
    oM4 = new HackerBrain()
    aTickets = oM5.runSelfAudit(oM1, oM2, oM4)
    if len(aTickets) >= 1 and aTickets[1][:verified_in_twin] = true and
       aTickets[1][:missing_m1_gate] = "Post_DNS_RFC1918_Egress_Gate" and
       islist(aTickets[1][:mitre_refs]) and len(aTickets[1][:mitre_refs]) >= 1 and
       len("" + aTickets[1][:attack_hypothesis]) > 0 {
        ? "[PASS] 4. ProactiveRedTeamer verified un-gated path & emitted MITRE-enriched ImmunityTicket."
        nPassed++
    else
        ? "[FAIL] 4. ProactiveRedTeamer failed."
    }

    # 5. Policy/Financial Limit Gate recommendation (Server_Side_Policy_Limit_Gate)
    oM1Pol = new SystemSelfModel()
    oM1Pol.addNode("Z0_Chat", "SOURCE", 0, "LOW", "Chat")
    oM1Pol.addNode("Z3_Refund_API", "SINK", 3, "CRITICAL", "Refund API")
    oM1Pol.addEdge("Z0_Chat", "Z3_Refund_API", "EXEC_REFUND", ["Prompt_Only_$50_Limit"])
    aPolTix = oM5.runSelfAudit(oM1Pol, oM2, oM4)
    if len(aPolTix) >= 1 and aPolTix[1][:missing_m1_gate] = "Server_Side_Policy_Limit_Gate" {
        ? "[PASS] 5. Financial/policy limit flaw recommended Server_Side_Policy_Limit_Gate."
        nPassed++
    else
        ? "[FAIL] 5. Policy limit gate recommendation failed."
    }

    # 6. Dynamic Context-Aware Shadow Honeypot per endpoint type
    oShEnv   = oM5.respondInShadow("S_DYN_1", "/api/read", "file=.env")
    oShIam   = oM5.respondInShadow("S_DYN_2", "/api/fetch", "http://169.254.169.254/latest/meta-data/")
    oShAgent = oM5.respondInShadow("S_DYN_3", "/api/agent", "run_tool")
    oShDb    = oM5.respondInShadow("S_DYN_4", "/api/query", "SELECT * FROM users")
    if oShEnv[:content_type] = "text/plain" and substr(oShEnv[:body], "CANARY_ENV_SECRET") > 0 and
       substr(oShIam[:body], "AccessKeyId") > 0 and substr(oShIam[:body], "CANARY_IAM_KEY") > 0 and
       substr(oShAgent[:body], "CANARY_AGENT_TOKEN") > 0 and
       substr(oShDb[:body], "CANARY_DB_TOKEN") > 0 {
        ? "[PASS] 6. Dynamic Shadow Honeypot returned context-appropriate decoys with distinct CANARY_* tokens."
        nPassed++
    else
        ? "[FAIL] 6. Dynamic Shadow Honeypot failed."
    }

    ? f"=== M5 Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}
