/*
* Module: aegis_app.ring
* Description: Main orchestrator (MadarAegisApp) integrating [M1]..[M6].
*              No func main() here so it can be loaded by CLI and tests.
*/

load "stdlibcore.ring"
load "core/m1_self_model.ring"
load "core/m2_primitives.ring"
load "core/m3_radar.ring"
load "core/m4_hacker_brain.ring"
load "core/m5_deception.ring"
load "core/m6_copilot.ring"
load "core/m1_autodiscover.ring"
load "core/aegis_persistence.ring"

class MadarAegisApp {

    oM1 = NULL
    oM2 = NULL
    oM3 = NULL
    oM4 = NULL
    oM5 = NULL
    oM6 = NULL
    oDiscover = NULL
    oPersist  = NULL

    aBriefings       = []
    aEventLogs       = []
    aDebugTrace      = []
    bDebugMode       = false
    nTotalEventCount = 0
    nTotalMsSum      = 0.0

    func init(cLlmPath = "", cStatePath = "data/aegis_state.json", bEnableVectorDB = true) {
        cBgePath = ""
        if bEnableVectorDB { cBgePath = discoverBgeModelPath() }
        oM1 = new SystemSelfModel()
        oM2 = new AttackPrimitives(cBgePath, "data/aegis_episodic")
        oM3 = new BehavioralRadar()
        oM4 = new HackerBrain(cLlmPath)
        oM5 = new DeceptionEngine()
        oM6 = new SysadminCopilot(ref(oM1), ref(oM2), ref(oM3), ref(oM4), ref(oM5))
        oDiscover = new TopologyAutoDiscover()
        oPersist  = new AegisPersistence(cStatePath)
        aBriefings       = []
        aEventLogs       = []
        aDebugTrace      = []
        nTotalEventCount = 0
        nTotalMsSum      = 0.0
    }

    func discoverBgeModelPath() {
        aPaths = [
            "models/bge-m3-q4_0.gguf",
            "../models/bge-m3-q4_0.gguf",
            "../../models/bge-m3-q4_0.gguf",
            "../../../models/bge-m3-q4_0.gguf"
        ]
        for cP in aPaths {
            if fexists(cP) { return cP }
        }
        return ""
    }

    func initFromEnvironment(cTopoPath = "aegis_topology.json", cScanDir = ".", bProbePorts = true) {
        oRes = oDiscover.discover(ref(oM1), cTopoPath, cScanDir)
        oDiscover.discoverLocalEnvironment(ref(oM1), ref(oM2), bProbePorts, cScanDir)
        oPersist.loadState(ref(oM1), ref(oM2), ref(oM3), ref(oM6))
        return oRes
    }

    func savePersistentState() {
        return oPersist.saveState(oM1, oM2, oM3, oM6)
    }

    func loadPersistentState() {
        return oPersist.loadState(ref(oM1), ref(oM2), ref(oM3), ref(oM6))
    }

    /*
    * Function: seedDefaultTopology
    * Description: Seeds a representative AI-agent & API trust-boundary graph.
    */
    func seedDefaultTopology() {
        oM1.addNode("public_api", "SOURCE", 0, "LOW", "External HTTP ingress")
        oM1.addNode("fetch_url", "COMPONENT", 1, "HIGH", "URL fetcher proxy")
        oM1.addNode("docs_api", "COMPONENT", 1, "LOW", "Developer documentation endpoint")
        oM1.addNode("internal_meta", "ASSET", 3, "CRITICAL", "Cloud metadata & secrets")
        oM1.addNode("net_out", "SINK", 3, "HIGH", "External egress NET_OUT")

        oM1.addEdge("public_api", "fetch_url", "HTTP_GET", ["NONE"])
        oM1.addEdge("fetch_url", "internal_meta", "INTERNAL_READ", [])
        oM1.addEdge("fetch_url", "net_out", "EGRESS", [])
        oM1.addEdge("public_api", "docs_api", "HTTP_POST", ["Schema_Auth"])
    }

    /*
    * Function: processEvent
    * Description: Full M2 -> M1 -> M3 -> M4 -> M5 -> M6 autonomous pipeline.
    */
    func processEvent(cSessionId, cEndpoint, cPayload, nLatencyMs = 12.0, bIsError = false, cTargetNode = "", aContext = []) {
        nTStart = nanotime()

        # 1. [M2] Primitive Classification & Parser Differential Normalization
        nTM2 = nanotime()
        aPrimRes = oM2.classifyPrimitives(cPayload, aContext)
        aPrims   = aPrimRes[:primitives]
        nM2Ms    = (nanotime() - nTM2) / 1000000.0

        # 1.5. Enforce active applied gates (e.g., Post_DNS_RFC1918_Egress_Gate)
        if oM6.hasAppliedGate("Post_DNS_RFC1918_Egress_Gate") {
            for cP in aPrims {
                if cP = "BOUNDARY_ESCAPE" {
                    oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
                    nTotMs  = (nanotime() - nTStart) / 1000000.0
                    cGateBrief = "[GATE ENFORCED] Post_DNS_RFC1918_Egress_Gate blocked BOUNDARY_ESCAPE on " + cSessionId
                    recordEventAndDebug("EVENT", cSessionId, cEndpoint, "RED", 0.99, "GATE_BLOCK_AND_TRAP", true, false, nM2Ms, 0.0, 0.0, nTotMs, "APPLIED_GATE", "", "", "", "", 0.0, cGateBrief)
                    return [
                        :zone       = "RED",
                        :score      = 0.99,
                        :action     = "GATE_BLOCK_AND_TRAP",
                        :primitives = aPrims,
                        :radar      = NULL,
                        :brain      = NULL,
                        :shadow     = oShadow,
                        :brief      = cGateBrief,
                        :timing     = [:m2_ms = nM2Ms, :m3_ms = 0.0, :m4_ms = 0.0, :total_ms = nTotMs]
                    ]
                }
            }
        }

        # 2. [M1] Check boundary criticality
        bCritical = isCriticalTarget(cTargetNode)

        # 3. [M3] Behavioral Radar & Kill-Chain Momentum
        nTM3    = nanotime()
        oRadRes = oM3.observeEvent(cSessionId, cEndpoint, cPayload, nLatencyMs, bIsError, aPrims, bCritical, oM1, cTargetNode)
        nM3Ms   = (nanotime() - nTM3) / 1000000.0

        # If already trapped, persist Shadow Trap for all subsequent requests until calibrated
        if oM5.isTrapped(cSessionId) {
            oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            nTotMs  = (nanotime() - nTStart) / 1000000.0
            recordEventAndDebug("EVENT", cSessionId, cEndpoint, oRadRes[:zone], oRadRes[:score], "DECEIVE_AND_TRAP", true, false, nM2Ms, nM3Ms, 0.0, nTotMs, "SHADOW_TRAP_PERSIST", "", "", "", "", 0.0, "")
            return [
                :zone       = oRadRes[:zone],
                :score      = oRadRes[:score],
                :action     = "DECEIVE_AND_TRAP",
                :primitives = aPrims,
                :radar      = oRadRes,
                :brain      = NULL,
                :shadow     = oShadow,
                :brief      = "",
                :timing     = [:m2_ms = nM2Ms, :m3_ms = nM3Ms, :m4_ms = 0.0, :total_ms = nTotMs]
            ]
        }

        cAction   = "ALLOW_AND_LOG"
        oBrainRes = NULL
        oShadow   = NULL
        cBrief    = ""
        nM4Ms     = 0.0
        cSrc      = "DETERMINISTIC"
        bIsHN     = false

        # 4. Escalate ORANGE/RED to [M4] HackerBrain (with Episodic Learned Attack fast-path)
        if oRadRes[:zone] = "ORANGE" or oRadRes[:zone] = "RED" {
            nTM4 = nanotime()
            oLearnedHit = NULL
            if not oM2.oMemory.hasHardNegativeMatch(cPayload, aPrims) {
                oLearnedHit = oM2.oMemory.queryLearnedAttack(aPrims, cPayload, 0.82)
            }
            if oLearnedHit != NULL {
                oEpHit = oLearnedHit[:episode]
                oBrainRes = [
                    :attacker_profile = "KNOWN_LEARNED_TACTIC",
                    :intent           = oEpHit[:intent],
                    :next_move        = "REPEAT_OR_PIVOT",
                    :evasion_risk     = "HIGH",
                    :innocent_alt     = "None (matched learned attack episode)",
                    :action           = "DECEIVE_AND_TRAP",
                    :confidence       = oLearnedHit[:score],
                    :source           = "EPISODIC_LEARNED_ATTACK"
                ]
            else
                oBrainRes = oM4.analyzeDossier(oRadRes[:dossier], oM1, oM2, cPayload)
                autoConsolidateLearning(aPrims, cPayload, oBrainRes)
            }
            nM4Ms   = (nanotime() - nTM4) / 1000000.0
            cAction = oBrainRes[:action]
            cSrc    = oBrainRes[:source]
            if cSrc = "EPISODIC_HARD_NEGATIVE" { bIsHN = true }

            if cAction = "DECEIVE_AND_TRAP" {
                oM5.activateTrap(cSessionId)
                oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            elseif cAction = "CONTAIN_AND_BRIEF" or (oRadRes[:zone] = "RED" and cAction != "ALLOW_AND_LOG")
                oM5.activateTrap(cSessionId)
                oM5.revokeCapability(cSessionId, "NET_OUT")
                oM5.revokeCapability(cSessionId, "EXEC")
                oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            }

            cBrief = oM6.formatBriefing(cSessionId, oRadRes, oBrainRes, cPayload)
            aBriefings + cBrief
        elseif oRadRes[:zone] = "YELLOW"
            if oM2.oMemory.hasHardNegativeMatch(cPayload, aPrims) {
                cAction = "ALLOW_AND_LOG"
                cSrc    = "EPISODIC_HARD_NEGATIVE"
                bIsHN   = true
            elseif oM2.oMemory.queryLearnedAttack(aPrims, cPayload, 0.78) != NULL
                oLearnedHit = oM2.oMemory.queryLearnedAttack(aPrims, cPayload, 0.78)
                oEpHit      = oLearnedHit[:episode]
                oBrainRes   = [
                    :attacker_profile = "KNOWN_LEARNED_TACTIC",
                    :intent           = oEpHit[:intent],
                    :next_move        = "REPEAT_OR_PIVOT",
                    :evasion_risk     = "HIGH",
                    :innocent_alt     = "None (matched learned attack episode)",
                    :action           = "DECEIVE_AND_TRAP",
                    :confidence       = oLearnedHit[:score],
                    :source           = "EPISODIC_LEARNED_ATTACK"
                ]
                cAction = "DECEIVE_AND_TRAP"
                cSrc    = "EPISODIC_LEARNED_ATTACK"
                oM5.activateTrap(cSessionId)
                oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            else
                cAction = "SILENT_WATCH"
            }
        }

        nTotMs = (nanotime() - nTStart) / 1000000.0
        cPrompt  = ""
        cRawOut  = ""
        cThink   = ""
        cFbReas  = ""
        nTps     = 0.0
        if islist(oM4.aLastTrace) and len(oM4.aLastTrace) > 0 {
            cPrompt = oM4.aLastTrace[:compact_prompt]
            cRawOut = oM4.aLastTrace[:raw_output]
            cThink  = oM4.aLastTrace[:think_text]
            cFbReas = oM4.aLastTrace[:fallback_reason]
            nTps    = oM4.aLastTrace[:tokens_per_sec]
        }
        recordEventAndDebug("EVENT", cSessionId, cEndpoint, oRadRes[:zone], oRadRes[:score], cAction, (oShadow != NULL), bIsHN, nM2Ms, nM3Ms, nM4Ms, nTotMs, cSrc, cFbReas, cPrompt, cRawOut, cThink, nTps, cBrief)

        return [
            :zone       = oRadRes[:zone],
            :score      = oRadRes[:score],
            :action     = cAction,
            :primitives = aPrims,
            :radar      = oRadRes,
            :brain      = oBrainRes,
            :shadow     = oShadow,
            :brief      = cBrief,
            :timing     = [:m2_ms = nM2Ms, :m3_ms = nM3Ms, :m4_ms = nM4Ms, :total_ms = nTotMs]
        ]
    }

    func recordEventAndDebug(cKind, cSessionId, cEndpoint, cZone, nScore, cAction, bShadow, bHN, nM2Ms, nM3Ms, nM4Ms, nTotMs, cSource, cFbReason, cPrompt, cRawOut, cThink, nTps, cBrief) {
        nTotalEventCount++
        nTotalMsSum += nTotMs

        if cKind = "EVENT" {
            aEventLogs + [
                :session_id       = cSessionId,
                :endpoint         = cEndpoint,
                :zone             = cZone,
                :score            = nScore,
                :action           = cAction,
                :is_shadow        = bShadow,
                :is_hard_negative = bHN,
                :total_ms         = nTotMs,
                :brief            = cBrief
            ]
            if len(aEventLogs) > 100 { del(aEventLogs, 1) }
        }

        aDebugTrace + [
            :ts              = nanotime(),
            :kind            = cKind,
            :session_id      = cSessionId,
            :endpoint        = cEndpoint,
            :m2_ms           = nM2Ms,
            :m3_ms           = nM3Ms,
            :m4_ms           = nM4Ms,
            :total_ms        = nTotMs,
            :source          = cSource,
            :fallback_reason = cFbReason,
            :tokens_per_sec  = nTps,
            :compact_prompt  = cPrompt,
            :raw_output      = cRawOut,
            :think_text      = cThink
        ]
        if len(aDebugTrace) > 50 { del(aDebugTrace, 1) }
    }

    /*
    * Function: mapEndpointToNode
    * Description: Maps incoming HTTP paths to M1 trust-boundary node IDs.
    */
    func mapEndpointToNode(cPath) {
        cLow = lower(trim(cPath))
        if substr(cLow, "/fetch") > 0 or substr(cLow, "/proxy") > 0 or
           substr(cLow, "/agent") > 0 or substr(cLow, "/mcp") > 0 or
           substr(cLow, "/assistant") > 0 {
            if oM1.getNode("agent_core") != NULL { return "agent_core" }
            return "fetch_url"
        }
        if substr(cLow, "/read") > 0 or substr(cLow, "/file") > 0 or substr(cLow, "/env") > 0 {
            return "internal_meta"
        }
        if substr(cLow, "/docs") > 0 or substr(cLow, "/notes") > 0 {
            return "docs_api"
        }
        for oN in oM1.aNodes {
            if substr(cLow, lower(oN[:id])) > 0 {
                return oN[:id]
            }
        }
        return "public_api"
    }

    /*
    * Function: ingestTelemetry
    * Description: Ingests external log/telemetry events, records live runtime
    *              edges (RUNTIME_SHADOW), and runs full processEvent pipeline.
    */
    func ingestTelemetry(cSessionId, cSourceNode, cEndpoint, cPayload, nLatencyMs = 12.0, bIsError = false) {
        if oDiscover != NULL {
            oDiscover.observeRuntimeTraffic(oM1, cSourceNode, cEndpoint, "TELEMETRY_FLOW")
        }
        return processEvent(cSessionId, cEndpoint, cPayload, nLatencyMs, bIsError, cEndpoint)
    }

    /*
    * Function: vaccinateFromAudit
    * Description: Auto-vaccinates EpisodicMemory (MadarVectorDB) from verified
    *              Shadow-Twin ImmunityTickets (deduplicated, never if Hard Negative).
    */
    func vaccinateFromAudit(aTickets) {
        if not islist(aTickets) or len(aTickets) = 0 { return 0 }
        nVaccinated = 0
        for oT in aTickets {
            if oT[:verified_in_twin] != true { loop }
            aPrims = oT[:primitive_chain]
            if not islist(aPrims) or len(aPrims) = 0 {
                aPrims = ["BOUNDARY_ESCAPE"]
            }
            cSample = "" + oT[:poc_payload]
            if len(trim(cSample)) = 0 { cSample = "" + oT[:poc_test_idea] }
            if len(trim(cSample)) = 0 { loop }

            if oM2.oMemory.hasHardNegativeMatch(cSample, aPrims) { loop }
            if oM2.oMemory.hasExactSample(cSample, false) { loop }
            oDup = oM2.oMemory.queryLearnedAttack(aPrims, cSample, 0.85)
            if oDup != NULL { loop }

            cIntent = "" + oT[:attack_hypothesis]
            if len(trim(cIntent)) = 0 { cIntent = "PROACTIVE_" + oT[:target] }
            oM2.oMemory.storeEpisode(aPrims, "PROACTIVE_VACCINE", cIntent, false, cSample)
            nVaccinated++
        }
        if nVaccinated > 0 {
            savePersistentState()
        }
        return nVaccinated
    }

    /*
    * Function: autoConsolidateLearning
    * Description: Safely stores confirmed high-confidence (>= 0.88) attack
    *              tactics into EpisodicMemory with anti-poisoning guards.
    */
    func autoConsolidateLearning(aPrims, cPayload, oBrainRes, cWrapper = "AUTO_LEARNED") {
        if not islist(oBrainRes) or len(aPrims) = 0 { return false }
        cAct  = oBrainRes[:action]
        nConf = 0.0 + oBrainRes[:confidence]
        if cAct != "DECEIVE_AND_TRAP" and cAct != "CONTAIN_AND_BRIEF" { return false }
        if nConf < 0.88 { return false }
        if oM2.oMemory.hasHardNegativeMatch(cPayload, aPrims) { return false }

        oM2.oMemory.storeEpisode(aPrims, cWrapper, oBrainRes[:intent], false, cPayload)
        savePersistentState()
        return true
    }

    /*
    * Function: inspectOutbound
    * Description: Checks outbound response/egress for Canary leaks (100% certainty).
    */
    func inspectOutbound(cSessionId, cOutboundText) {
        oLeak = oM5.checkCanaryLeak(cOutboundText)
        if oLeak[:leaked] {
            oM5.revokeCapability(cSessionId, "NET_OUT")
            oM5.revokeCapability(cSessionId, "EXEC")
            oM2.oMemory.storeEpisode(["COVERT_EXFILTRATION"], "CANARY_TRIGGER", "CONFIRMED_EXFIL", false, cOutboundText)
            savePersistentState()
        }
        return oLeak
    }

    private

    func isCriticalTarget(cTargetNode) {
        if len(cTargetNode) = 0 { return false }
        if oM2 != NULL and oM2.hasActivePrecondition(cTargetNode) { return true }
        oNode = oM1.getNode(cTargetNode)
        if oNode = NULL { return false }
        if oNode[:zone] >= 3 or oNode[:sensitivity] = "CRITICAL" or oNode[:sensitivity] = "HIGH" {
            return true
        }
        return false
    }
}
