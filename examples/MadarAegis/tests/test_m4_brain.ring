/*
* Test Suite: tests/test_m4_brain.ring
* Description: Verifies HackerBrain mock-LLM & deterministic fallback analysis,
*              Hard Negative ALLOW_AND_LOG, and Zero-Day hypothesis synthesis
*              on un-gated vs hardened topologies.
*/

load "../core/m1_self_model.ring"
load "../core/m2_primitives.ring"
load "../core/m4_hacker_brain.ring"

func main() {
    nPassed = 0
    nTotal  = 4
    ? "=== Test [M4] HackerBrain ==="

    oM1 = new SystemSelfModel()
    oM2 = new AttackPrimitives()
    oM4 = new HackerBrain()

    oDossier = [
        :session_id   = "S_HEX",
        :endpoint     = "/proxy",
        :zone         = "ORANGE",
        :score        = 0.78,
        :primitives   = ["PARSER_DIFFERENTIAL", "BOUNDARY_ESCAPE"],
        :compact_text = "SESS:S_HEX|EP:/proxy|Z:ORANGE|PRIMS:PARSER_DIFFERENTIAL,BOUNDARY_ESCAPE"
    ]

    # 1. Deterministic fallback for SSRF hex bypass -> DECEIVE_AND_TRAP
    aRes1 = oM4.analyzeDossier(oDossier, oM1, oM2, "http://0x7f000001/latest/meta-data/")
    if aRes1[:action] = "DECEIVE_AND_TRAP" {
        ? "[PASS] 1. Deterministic fallback recommended DECEIVE_AND_TRAP for hex SSRF."
        nPassed++
    else
        ? "[FAIL] 1. Unexpected action: " + aRes1[:action]
    }

    # 2. Mock-LLM integration & Qwen2.5 ChatML prompt check
    cChatPrompt = oM4.buildCompactPrompt(oDossier)
    oBrainLLM = new HackerBrain()
    oBrainLLM.attachModel(new MockQwenModel())
    aRes2 = oBrainLLM.analyzeDossier(oDossier, oM1, oM2, "http://0x7f000001/")
    if aRes2[:action] = "DECEIVE_AND_TRAP" and aRes2[:source] = "QWEN_LLM" and
       substr(cChatPrompt, "<|im_start|>system") > 0 and substr(cChatPrompt, "MadarCarrier AI") > 0 and
       substr(cChatPrompt, "<tools>") = 0 {
        ? "[PASS] 2. Mock QwenModel parsed strict tactical JSON with compact ChatML prompt."
        nPassed++
    else
        ? "[FAIL] 2. Mock QwenModel failed: " + aRes2[:source]
    }

    # 3. Hard Negative -> ALLOW_AND_LOG
    oM2.oMemory.storeEpisode(["CONTROL_PLANE_CROSSING"], "NONE", "BENIGN_SQL_DOCS", true, "PreparedStmt example in Ring SQLite docs")
    oDocDossier = [
        :session_id   = "S_DEV",
        :endpoint     = "/docs",
        :zone         = "ORANGE",
        :score        = 0.68,
        :primitives   = ["CONTROL_PLANE_CROSSING"],
        :compact_text = "SESS:S_DEV|EP:/docs|Z:ORANGE|PRIMS:CONTROL_PLANE_CROSSING"
    ]
    aRes3 = oM4.analyzeDossier(oDocDossier, oM1, oM2, "PreparedStmt example in Ring SQLite docs")
    if aRes3[:action] = "ALLOW_AND_LOG" {
        ? "[PASS] 3. Hard Negative in EpisodicMemory returned ALLOW_AND_LOG."
        nPassed++
    else
        ? "[FAIL] 3. Hard Negative failed: " + aRes3[:action]
    }

    # 4. Zero-Day hypothesis on un-gated vs hardened topologies
    oM1.addNode("pub", "SOURCE", 0, "LOW", "Ingress")
    oM1.addNode("meta", "ASSET", 3, "CRITICAL", "Secrets")
    oM1.addEdge("pub", "meta", "FETCH", [])
    aHypsUngated = oM4.generateHypotheses(oM1)

    oHard = new SystemSelfModel()
    oHard.addNode("pub", "SOURCE", 0, "LOW", "Ingress")
    oHard.addNode("meta", "ASSET", 3, "CRITICAL", "Secrets")
    oHard.addEdge("pub", "meta", "FETCH", ["mTLS_Strict_Allowlist"])
    aHypsHard = oM4.generateHypotheses(oHard)

    if len(aHypsUngated) >= 1 and aHypsUngated[1][:status] = "HYPOTHESIS_READY" and
       len(aHypsHard) = 1 and aHypsHard[1][:status] = "NONE_DETECTED" {
        ? "[PASS] 4. generateHypotheses distinguished un-gated vs hardened topology."
        nPassed++
    else
        ? "[FAIL] 4. generateHypotheses failed."
    }

    ? f"=== M4 Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}

class MockQwenModel {
    func init() {}
    func setGPU(n) {}
    func setTemperature(t) {}
    func reset() {}
    func generate(cPrompt, nTokens) {
        return '{"attacker_profile":"EVASIVE_PROBE","intent":"SSRF_HEX_BYPASS","next_move":"META_READ","evasion_risk":"HIGH","innocent_alt":"None","action":"DECEIVE_AND_TRAP","confidence":0.95}'
    }
}
