/*
* Test Suite: tests/test_m6_copilot.ring
* Description: Verifies War-Room briefing formatting, secret redaction, What-If
*              Lethal Trifecta warning, 3-tier governance, and markFalsePositive.
*/

load "../core/m1_self_model.ring"
load "../core/m2_primitives.ring"
load "../core/m3_radar.ring"
load "../core/m4_hacker_brain.ring"
load "../core/m5_deception.ring"
load "../core/m6_copilot.ring"

func main() {
    nPassed = 0
    nTotal  = 7
    ? "=== Test [M6] SysadminCopilot ==="

    oM1 = new SystemSelfModel()
    oM1.addNode("public_api", "SOURCE", 0, "LOW", "Ingress")
    oM1.addNode("agent_llm", "COMPONENT", 1, "HIGH", "Agent")
    oM1.addNode("secrets_db", "ASSET", 3, "CRITICAL", "Vault")
    oM1.addNode("net_out", "SINK", 3, "HIGH", "Egress")
    oM1.addEdge("public_api", "agent_llm", "POST", ["NONE"])
    oM1.addEdge("agent_llm", "secrets_db", "READ", [])

    oM2 = new AttackPrimitives()
    oM3 = new BehavioralRadar()
    oM4 = new HackerBrain()
    oM5 = new DeceptionEngine()
    oM6 = new SysadminCopilot(ref(oM1), ref(oM2), ref(oM3), ref(oM4), ref(oM5))

    # 1. Briefing formatting & secret redaction (API keys, Bearer JWT, quoted JSON)
    oRadRes = [:zone = "RED", :score = 0.92, :dossier = [:endpoint = "/proxy", :target_node = "agent_llm"]]
    oBrRes  = [:attacker_profile = "EXFIL_BOT", :action = "CONTAIN_AND_BRIEF"]
    cRawEv  = 'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abc.xyz sk-live9988776655 {"api_key":"secret12345"} secret=myRealPass123'
    cBrief  = oM6.formatBriefing("S_1", oRadRes, oBrRes, cRawEv)
    if substr(cBrief, "[REDACTED_SECRET]") > 0 and substr(cBrief, "[REDACTED_JWT]") > 0 and
       substr(cBrief, "BlastRadius=secrets_db") > 0 and
       substr(cBrief, "eyJhbGciOiJIUzI1NiJ9") = 0 and substr(cBrief, "secret12345") = 0 and
       substr(cBrief, "sk-live9988776655") = 0 and substr(cBrief, "myRealPass123") = 0 {
        ? "[PASS] 1. War-Room briefing resolved BlastRadius & redacted API/JWT/JSON secrets."
        nPassed++
    else
        ? "[FAIL] 1. Secret redaction or BlastRadius failed: " + cBrief
    }

    # 2. What-If consultation warning on Lethal Trifecta
    oSimRes = oM6.handleCommand("what-if agent_llm -> net_out")
    if oSimRes[:intent] = "WHAT_IF" and substr(oSimRes[:message], "Lethal Trifecta") > 0 {
        ? "[PASS] 2. What-If consultation warned on new Lethal Trifecta."
        nPassed++
    else
        ? "[FAIL] 2. What-If failed: " + oSimRes[:message]
    }

    # 3. NEVER_AUTO blocks raw secret reveal & destructive ops
    oGov1 = oM6.handleCommand("show secret")
    oGov2 = oM6.handleCommand("delete database")
    if oGov1[:allowed] = false and oGov1[:tier] = "NEVER_AUTO" and
       oGov2[:allowed] = false and oGov2[:tier] = "NEVER_AUTO" {
        ? "[PASS] 3. NEVER_AUTO blocked raw secret reveal & destructive delete."
        nPassed++
    else
        ? "[FAIL] 3. NEVER_AUTO governance failed."
    }

    # 4. PROPOSE_AND_CONFIRM requires explicit confirmation
    oBanPending = oM6.handleCommand("ban 203.0.113.5", false)
    oBanConfirm = oM6.handleCommand("ban 203.0.113.5", true)
    if oBanPending[:allowed] = false and oBanPending[:status] = "PENDING_CONFIRMATION" and
       oBanConfirm[:allowed] = true and oBanConfirm[:status] = "EXECUTED" {
        ? "[PASS] 4. PROPOSE_AND_CONFIRM enforced confirmation gate."
        nPassed++
    else
        ? "[FAIL] 4. PROPOSE_AND_CONFIRM failed."
    }

    # 5. markFalsePositive closed-loop calibration
    oCal = oM6.markFalsePositive("S_DEV", "/docs", "PreparedStmt prevents UNION SELECT", ["CONTROL_PLANE_CROSSING"])
    if oCal[:calibrated] = true and oM2.oMemory.hasHardNegativeMatch("PreparedStmt prevents UNION SELECT", ["CONTROL_PLANE_CROSSING"]) {
        ? "[PASS] 5. markFalsePositive updated M3 baseline & stored Hard Negative in M2."
        nPassed++
    else
        ? "[FAIL] 5. markFalsePositive failed."
    }

    # 6. Free-form Q&A for M1 node & Arabic punctuation stripping (S_DEV؟)
    oQA   = oM6.handleCommand("What is the blast radius of agent_llm?")
    cArQ  = char(216) + char(159)
    oM3.observeEvent("S_AR", "/proxy", "http://0x7f000001/meta", 15.0, false, ["BOUNDARY_ESCAPE", "PARSER_DIFFERENTIAL"], true, oM1, "agent_llm")
    oQA2  = oM6.handleCommand("ماذا فعلت الجلسة S_AR" + cArQ)
    if oQA[:intent] = "COPILOT_QA" and substr(oQA[:message], "secrets_db") > 0 and
       oQA2[:intent] = "COPILOT_QA" and substr(oQA2[:message], "Session S_AR:") > 0 and
       substr(oQA2[:message], "Zone=ORANGE") > 0 and substr(oQA2[:message], "Stages=EVASION") > 0 {
        ? "[PASS] 6. Free-form handleCommand returned live M1/M3 facts (including Arabic '؟' stripping)."
        nPassed++
    else
        ? "[FAIL] 6. Free-form handleCommand failed: " + oQA2[:message]
    }

    # 7. Cross-Session Campaign Story Viewer & Copilot campaign query
    cCampHint = "10.10.10.5|CampaignBot/1.0"
    rC1 = oM3.observeEvent("S_C1", "/api/fetch", "probe1", 12.0, true, ["ORACLE_PROBING"], false, oM1, "agent_llm", cCampHint)
    rC2 = oM3.observeEvent("S_C2", "/api/read", "http://0x7f000001/meta", 15.0, false, ["BOUNDARY_ESCAPE", "PARSER_DIFFERENTIAL"], true, oM1, "agent_llm", cCampHint)
    oCampRes = oM6.handleCommand("campaigns")
    oCampQA  = oM6.handleCommand("Explain " + rC1[:actor_id])
    if oCampRes[:intent] = "CAMPAIGNS" and substr(oCampRes[:message], rC1[:actor_id]) > 0 and
       substr(oCampRes[:message], "S_C1") > 0 and substr(oCampRes[:message], "S_C2") > 0 and
       oCampQA[:intent] = "COPILOT_QA" and substr(oCampQA[:message], rC1[:actor_id]) > 0 {
        ? "[PASS] 7. Cross-Session Campaign Stories aggregated S_C1 + S_C2 under " + rC1[:actor_id] + "."
        nPassed++
    else
        ? "[FAIL] 7. Cross-Session Campaign Stories failed."
    }

    ? f"=== M6 Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}
