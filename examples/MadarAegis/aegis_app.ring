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
load "core/m5_browser.ring"
load "core/m5_prober.ring"
load "core/m6_copilot.ring"
load "core/m1_autodiscover.ring"
load "core/aegis_persistence.ring"
load "core/aegis_llm_provider.ring"
load "core/aegis_report_html.ring"

class MadarAegisApp {

    oM1 = NULL
    oM2 = NULL
    oM3 = NULL
    oM4 = NULL
    oM5 = NULL
    oM6 = NULL
    oProber     = NULL
    oDiscover   = NULL
    oPersist    = NULL
    oAIProvider = NULL

    aBriefings        = []
    aEventLogs        = []
    aDebugTrace       = []
    aPreemptiveBlocks = []
    bDebugMode        = false
    bObserveOnly      = false
    nTotalEventCount  = 0
    nTotalMsSum       = 0.0

    func init(cLlmPath = "", cStatePath = "data/aegis_state.json", bEnableVectorDB = true) {
        cBgePath = ""
        if bEnableVectorDB { cBgePath = discoverBgeModelPath() }
        oM1 = new SystemSelfModel()
        oM2 = new AttackPrimitives(cBgePath, "data/aegis_episodic")
        oM3 = new BehavioralRadar()
        oM4 = new HackerBrain(cLlmPath)
        oM5 = new DeceptionEngine()
        oM6 = new SysadminCopilot(ref(oM1), ref(oM2), ref(oM3), ref(oM4), ref(oM5))
        oM6.setAppRef(ref(self))
        oProber     = new ProofBasedProber(["127.0.0.1:3000", "127.0.0.1:8095"])
        oDiscover   = new TopologyAutoDiscover()
        oPersist    = new AegisPersistence(cStatePath)
        oAIProvider = new AegisLLMProvider()
        if oM4.bHasLLM and oM4.oLLM != NULL {
            oAIProvider.attachLocalModels(oM4.oLLM, oM4.oDeepLLM)
        }
        aBriefings        = []
        aEventLogs        = []
        aDebugTrace       = []
        aPreemptiveBlocks = []
        bObserveOnly      = false
        nTotalEventCount  = 0
        nTotalMsSum       = 0.0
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
        oLoaded = oPersist.loadState(ref(oM1), ref(oM2), ref(oM3), ref(oM6))
        if islist(oLoaded) { bObserveOnly = (oLoaded[:observe_only] = true) }
        return oRes
    }

    func setObserveOnly(bVal) {
        bObserveOnly = (bVal = true or bVal = 1)
        return bObserveOnly
    }

    func savePersistentState() {
        return oPersist.saveState(oM1, oM2, oM3, oM6, bObserveOnly)
    }

    func removeGate(cGateName) {
        oRes = oM6.removeGate(cGateName)
        savePersistentState()
        return oRes
    }

    func trustSessionInLogs(cSessionId) {
        for i = 1 to len(aEventLogs) {
            if aEventLogs[i][:session_id] = cSessionId {
                aEventLogs[i][:action]    = "ALLOWED_BY_ADMIN"
                aEventLogs[i][:is_shadow] = false
                aEventLogs[i][:trusted]   = true
                aEventLogs[i][:zone]      = "GREEN"
            }
        }
        return true
    }

    func loadPersistentState() {
        oLoaded = oPersist.loadState(ref(oM1), ref(oM2), ref(oM3), ref(oM6))
        if islist(oLoaded) { bObserveOnly = (oLoaded[:observe_only] = true) }
        return oLoaded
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
    func processEvent(cSessionId, cEndpoint, cPayload, nLatencyMs = 12.0, bIsError = false, cTargetNode = "", aContext = [], cActorHint = "") {
        nTStart = nanotime()

        # 1. [M2] Primitive Classification & Parser Differential Normalization
        nTM2 = nanotime()
        aPrimRes = oM2.classifyPrimitives(cPayload, aContext)
        aPrims   = aPrimRes[:primitives]
        nM2Ms    = (nanotime() - nTM2) / 1000000.0

        # 1.5. Enforce active applied gates
        cEnforcedGate = ""
        if oM6.hasAppliedGate("Post_DNS_RFC1918_Egress_Gate") and listContainsStr(aPrims, "BOUNDARY_ESCAPE") {
            cEnforcedGate = "Post_DNS_RFC1918_Egress_Gate"
        elseif oM6.hasAppliedGate("Canonical_Path_Allowlist_Gate") and listContainsStr(aPrims, "BOUNDARY_ESCAPE")
            cEnforcedGate = "Canonical_Path_Allowlist_Gate"
        elseif oM6.hasAppliedGate("Parameterized_Strict_Gate") and listContainsStr(aPrims, "CONTROL_PLANE_CROSSING")
            cEnforcedGate = "Parameterized_Strict_Gate"
        elseif oM6.hasAppliedGate("Server_Side_Policy_Limit_Gate") and (listContainsStr(aPrims, "CONFUSED_DEPUTY") or substr(lower(cPayload), "refund") > 0)
            cEnforcedGate = "Server_Side_Policy_Limit_Gate"
        elseif oM6.hasAppliedGate("Egress_DLP_Allowlist_Gate") and (listContainsStr(aPrims, "COVERT_EXFILTRATION") or listContainsStr(aPrims, "BOUNDARY_ESCAPE"))
            cEnforcedGate = "Egress_DLP_Allowlist_Gate"
        elseif oM6.hasAppliedGate("Strict_Capability_Gate") and len(aPrims) > 0
            cEnforcedGate = "Strict_Capability_Gate"
        elseif oM6.hasAppliedGate("Auth_Middleware_Gate") and isSensitiveApiPath(cEndpoint) and not hasAuthInContext(cPayload, aContext)
            cEnforcedGate = "Auth_Middleware_Gate"
        }
        if len(cEnforcedGate) > 0 {
            if cEnforcedGate = "Auth_Middleware_Gate" {
                nTotMs  = (nanotime() - nTStart) / 1000000.0
                if bObserveOnly {
                    cGateBrief = f"[OBSERVE-ONLY] WOULD_BLOCK: Auth_Middleware_Gate on {cEndpoint}"
                    recordEventAndDebug("EVENT", cSessionId, cEndpoint, "RED", 0.99, "WOULD_BLOCK", false, false, nM2Ms, 0.0, 0.0, nTotMs, "OBSERVE_ONLY", "", "", "", "", 0.0, cGateBrief)
                    return [
                        :zone         = "RED",
                        :score        = 0.99,
                        :status       = 200,
                        :action       = "WOULD_BLOCK",
                        :observe_only = true,
                        :primitives   = aPrims,
                        :radar        = NULL,
                        :brain        = NULL,
                        :shadow       = NULL,
                        :brief        = cGateBrief,
                        :timing       = [:m2_ms = nM2Ms, :m3_ms = 0.0, :m4_ms = 0.0, :total_ms = nTotMs]
                    ]
                }
                cGateBrief = f"[GATE ENFORCED] Auth_Middleware_Gate blocked unauthenticated request to {cEndpoint}"
                recordEventAndDebug("EVENT", cSessionId, cEndpoint, "RED", 0.99, "GATE_BLOCK_AND_TRAP", false, false, nM2Ms, 0.0, 0.0, nTotMs, "APPLIED_GATE", "", "", "", "", 0.0, cGateBrief)
                return [
                    :zone       = "RED",
                    :score      = 0.99,
                    :status     = 401,
                    :action     = "GATE_BLOCK_AND_TRAP",
                    :primitives = aPrims,
                    :radar      = NULL,
                    :brain      = NULL,
                    :shadow     = [:status = 401, :is_shadow = false, :content_type = "application/json", :body = '{"status":"blocked","reason":"AUTH_REQUIRED","gate":"Auth_Middleware_Gate"}'],
                    :brief      = cGateBrief,
                    :timing     = [:m2_ms = nM2Ms, :m3_ms = 0.0, :m4_ms = 0.0, :total_ms = nTotMs]
                ]
            }
            nTotMs  = (nanotime() - nTStart) / 1000000.0
            if bObserveOnly {
                cGateBrief = f"[OBSERVE-ONLY] WOULD_BLOCK: {cEnforcedGate} on {cSessionId}"
                recordEventAndDebug("EVENT", cSessionId, cEndpoint, "RED", 0.99, "WOULD_BLOCK", false, false, nM2Ms, 0.0, 0.0, nTotMs, "OBSERVE_ONLY", "", "", "", "", 0.0, cGateBrief)
                return [
                    :zone         = "RED",
                    :score        = 0.99,
                    :action       = "WOULD_BLOCK",
                    :observe_only = true,
                    :primitives   = aPrims,
                    :radar        = NULL,
                    :brain        = NULL,
                    :shadow       = NULL,
                    :brief        = cGateBrief,
                    :timing       = [:m2_ms = nM2Ms, :m3_ms = 0.0, :m4_ms = 0.0, :total_ms = nTotMs]
                ]
            }
            oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            cGateBrief = f"[GATE ENFORCED] {cEnforcedGate} blocked request on {cSessionId}"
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

        # 1.6. Enforce Active Preemptive Gate (predicted next_move from M4)
        cPreemptHit = checkPreemptiveGate(cSessionId, cPayload, cEndpoint, aPrims)
        if len(cPreemptHit) > 0 {
            nTotMs  = (nanotime() - nTStart) / 1000000.0
            if bObserveOnly {
                cPreBrief = f"[OBSERVE-ONLY] WOULD_BLOCK: Preemptive ({cPreemptHit}) on {cSessionId}"
                recordEventAndDebug("EVENT", cSessionId, cEndpoint, "RED", 0.96, "WOULD_BLOCK", false, false, nM2Ms, 0.0, 0.0, nTotMs, "OBSERVE_ONLY", "", "", "", "", 0.0, cPreBrief)
                return [
                    :zone         = "RED",
                    :score        = 0.96,
                    :action       = "WOULD_BLOCK",
                    :observe_only = true,
                    :primitives   = aPrims,
                    :radar        = NULL,
                    :brain        = NULL,
                    :shadow       = NULL,
                    :brief        = cPreBrief,
                    :timing       = [:m2_ms = nM2Ms, :m3_ms = 0.0, :m4_ms = 0.0, :total_ms = nTotMs]
                ]
            }
            oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            cPreBrief = f"[PREEMPTIVE GATE] Blocked predicted next_move ({cPreemptHit}) on {cSessionId}"
            recordEventAndDebug("EVENT", cSessionId, cEndpoint, "RED", 0.96, "PREEMPTIVE_BLOCK", true, false, nM2Ms, 0.0, 0.0, nTotMs, "PREEMPTIVE_GATE", "", "", "", "", 0.0, cPreBrief)
            return [
                :zone       = "RED",
                :score      = 0.96,
                :action     = "PREEMPTIVE_BLOCK",
                :primitives = aPrims,
                :radar      = NULL,
                :brain      = NULL,
                :shadow     = oShadow,
                :brief      = cPreBrief,
                :timing     = [:m2_ms = nM2Ms, :m3_ms = 0.0, :m4_ms = 0.0, :total_ms = nTotMs]
            ]
        }

        # 2. [M1] Check boundary criticality
        bCritical = isCriticalTarget(cTargetNode)

        # 3. [M3] Behavioral Radar & Kill-Chain Momentum (+ Cross-Identity, OOD, Crescendo)
        nTM3    = nanotime()
        oBge    = NULL
        if oM2 != NULL and oM2.oMemory != NULL { oBge = oM2.oMemory.oBgeModel }
        oRadRes = oM3.observeEvent(cSessionId, cEndpoint, cPayload, nLatencyMs, bIsError, aPrims, bCritical, oM1, cTargetNode, cActorHint, oBge)
        nM3Ms   = (nanotime() - nTM3) / 1000000.0

        # If already trapped (or linked actor is trapped), persist Shadow Trap until calibrated
        if (oM5.isTrapped(cSessionId) or oM3.isActorTrapped(cSessionId)) and not bObserveOnly {
            oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            nTotMs  = (nanotime() - nTStart) / 1000000.0
            recordEventAndDebug("EVENT", cSessionId, cEndpoint, oRadRes[:zone], oRadRes[:score], "DECEIVE_AND_TRAP", true, false, nM2Ms, nM3Ms, 0.0, nTotMs, "SHADOW_TRAP_PERSIST", "", "", "", "", 0.0, "", oRadRes[:actor_id], oRadRes[:actor_linked], oRadRes[:ood_drift], oRadRes[:crescendo])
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
        bCalledM4 = false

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
                bCalledM4 = true
                oBrainRes = oM4.analyzeDossier(oRadRes[:dossier], oM1, oM2, cPayload)
                autoConsolidateLearning(aPrims, cPayload, oBrainRes)
            }
            nM4Ms   = (nanotime() - nTM4) / 1000000.0
            cAction = oBrainRes[:action]
            cSrc    = oBrainRes[:source]
            if cSrc = "EPISODIC_HARD_NEGATIVE" { bIsHN = true }

            if cAction = "DECEIVE_AND_TRAP" {
                if bObserveOnly {
                    cAction = "WOULD_TRAP"
                else
                    oM5.activateTrap(cSessionId)
                    oM3.markActorTrapped(cSessionId)
                    oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
                }
            elseif cAction = "CONTAIN_AND_BRIEF" or (oRadRes[:zone] = "RED" and cAction != "ALLOW_AND_LOG")
                if bObserveOnly {
                    cAction = "WOULD_BLOCK"
                else
                    oM5.activateTrap(cSessionId)
                    oM3.markActorTrapped(cSessionId)
                    oM5.revokeCapability(cSessionId, "NET_OUT")
                    oM5.revokeCapability(cSessionId, "EXEC")
                    oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
                }
            }

            cBrief = oM6.formatBriefing(cSessionId, oRadRes, oBrainRes, cPayload)
            if not isInternalProbeSession(cSessionId) {
                aBriefings + cBrief
            }

            # Register Active Preemptive Gate for predicted next_move
            if oBrainRes != NULL and len("" + oBrainRes[:next_move]) > 0 and upper(oBrainRes[:next_move]) != "NONE" {
                if cAction = "DECEIVE_AND_TRAP" or cAction = "CONTAIN_AND_BRIEF" or cAction = "PREEMPTIVE_GATE" {
                    registerPreemptiveGate(cSessionId, oBrainRes[:next_move])
                }
            }

            # Store Kill-Chain Story Episode when session reaches >= 3 stages
            oSessState = oM3.getSessionState(cSessionId)
            if islist(oSessState[:stages]) and len(oSessState[:stages]) >= 3 and not bIsHN {
                oM2.oMemory.storeStoryEpisode(oSessState[:stages], aPrims, cSrc, oBrainRes[:intent], 0.92)
            }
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
                if bObserveOnly {
                    cAction = "WOULD_TRAP"
                else
                    cAction = "DECEIVE_AND_TRAP"
                    oM5.activateTrap(cSessionId)
                    oM3.markActorTrapped(cSessionId)
                    oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
                }
                cSrc    = "EPISODIC_LEARNED_ATTACK"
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
        if bCalledM4 and islist(oM4.aLastTrace) and len(oM4.aLastTrace) > 0 {
            cPrompt = oM4.aLastTrace[:compact_prompt]
            cRawOut = oM4.aLastTrace[:raw_output]
            cThink  = oM4.aLastTrace[:think_text]
            cFbReas = oM4.aLastTrace[:fallback_reason]
            nTps    = oM4.aLastTrace[:tokens_per_sec]
        }
        recordEventAndDebug("EVENT", cSessionId, cEndpoint, oRadRes[:zone], oRadRes[:score], cAction, (oShadow != NULL), bIsHN, nM2Ms, nM3Ms, nM4Ms, nTotMs, cSrc, cFbReas, cPrompt, cRawOut, cThink, nTps, cBrief, oRadRes[:actor_id], oRadRes[:actor_linked], oRadRes[:ood_drift], oRadRes[:crescendo])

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

    func recordEventAndDebug(cKind, cSessionId, cEndpoint, cZone, nScore, cAction, bShadow, bHN, nM2Ms, nM3Ms, nM4Ms, nTotMs, cSource, cFbReason, cPrompt, cRawOut, cThink, nTps, cBrief, cActorId = "", bActorLinked = false, bOodDrift = false, bCrescendo = false) {
        if isInternalProbeSession(cSessionId) { return }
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
                :trusted          = false,
                :observe_only     = bObserveOnly,
                :total_ms         = nTotMs,
                :brief            = cBrief,
                :actor_id         = cActorId,
                :actor_linked     = bActorLinked,
                :ood_drift        = bOodDrift,
                :crescendo        = bCrescendo
            ]
            if len(aEventLogs) > 200 { del(aEventLogs, 1) }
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
            :think_text      = cThink,
            :actor_id        = cActorId,
            :ood_drift       = bOodDrift,
            :crescendo       = bCrescendo
        ]
        if len(aDebugTrace) > 100 { del(aDebugTrace, 1) }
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
        if substr(cLow, "/docs") > 0 or substr(cLow, "/notes") > 0 or substr(cLow, "/forum") > 0 {
            return "docs_api"
        }
        if substr(cLow, "/api/products") > 0 or substr(cLow, "/api/sales") > 0 or
           substr(cLow, "/api/debts") > 0 or substr(cLow, "/api/users") > 0 or
           substr(cLow, "/api/orders") > 0 or substr(cLow, "/api/search") > 0 or
           substr(cLow, "/api/reports") > 0 or substr(cLow, "/api/db") > 0 {
            return "db_api"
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
    * Function: registerPreemptiveGate / checkPreemptiveGate / clearPreemptiveGate
    * Description: Enforces temporary per-session restrictions on M4-predicted next_move.
    */
    func isInternalProbeSession(cSessionId) {
        cS = "" + cSessionId
        return left(cS, 13) = "S_GATE_AUDIT_" or left(cS, 10) = "FUZZ_TWIN_" or left(cS, 9) = "S_PURPLE_"
    }

    func listContainsStr(aList, cVal) {
        for x in aList { if x = cVal { return true } }
        return false
    }

    func isSensitiveApiPath(cPath) {
        cLow = lower(trim("" + cPath))
        aSens = ["/sales", "/debts", "/reports", "/users", "/orders", "/admin", "/export", "/config", "/accounts", "/invoices"]
        for cS in aSens {
            if substr(cLow, cS) > 0 { return true }
        }
        return false
    }

    func hasAuthInContext(cPayload, aContext) {
        if islist(aContext) {
            for item in aContext {
                if isstring(item) and upper(item) = "HAS_AUTH" { return true }
                if islist(item) and len(item) >= 2 and lower("" + item[1]) = "has_auth" and item[2] = true {
                    return true
                }
            }
        }
        cLow = lower("" + cPayload)
        if substr(cLow, "authorization:") > 0 or substr(cLow, "x-api-key:") > 0 {
            return true
        }
        return false
    }

    func registerPreemptiveGate(cSessionId, cNextMove) {
        cMove = upper(trim(cNextMove))
        for aEntry in aPreemptiveBlocks {
            if aEntry[1] = cSessionId and aEntry[2] = cMove { return }
        }
        aPreemptiveBlocks + [cSessionId, cMove]
    }

    func clearPreemptiveGate(cSessionId) {
        for i = len(aPreemptiveBlocks) to 1 step -1 {
            if aPreemptiveBlocks[i][1] = cSessionId {
                del(aPreemptiveBlocks, i)
            }
        }
    }

    func checkPreemptiveGate(cSessionId, cPayload, cEndpoint, aPrims = []) {
        if oM2 != NULL and oM2.oMemory != NULL {
            if oM2.oMemory.hasHardNegativeMatch(cPayload, aPrims) {
                clearPreemptiveGate(cSessionId)
                return ""
            }
        }
        cLow = lower(cEndpoint + " " + cPayload)
        for aEntry in aPreemptiveBlocks {
            if aEntry[1] = cSessionId {
                cMove = aEntry[2]
                if (substr(cMove, "METADATA") > 0 or substr(cMove, "INTERNAL") > 0) and
                   (substr(cLow, "meta") > 0 or substr(cLow, "169.254") > 0 or substr(cLow, "127.0.0.1") > 0 or substr(cLow, ".env") > 0) {
                    return cMove
                }
                if (substr(cMove, "EXEC") > 0 or substr(cMove, "TOOL") > 0 or substr(cMove, "QUERY") > 0) and
                   (substr(cLow, "exec") > 0 or substr(cLow, "shell") > 0 or substr(cLow, "select") > 0 or substr(cLow, "cat ") > 0) {
                    return cMove
                }
                if (substr(cMove, "EXFIL") > 0 or substr(cMove, "LEAK") > 0 or substr(cMove, "SECRET") > 0) and
                   (substr(cLow, "http") > 0 or substr(cLow, "exfil") > 0 or substr(cLow, "leak") > 0 or substr(cLow, "token") > 0) {
                    return cMove
                }
            }
        }
        return ""
    }

    /*
    * Function: recordHypothesisTrace
    * Description: Records [HYPOTHESIS] / [AUDIT] execution into aDebugTrace.
    */
    func recordHypothesisTrace(cTag, cTarget, bDeep = false) {
        cSrc = "DETERMINISTIC"
        cThk = ""
        cRaw = ""
        cPrm = ""
        nTps = 0.0
        nMs  = 0.0
        if islist(oM4.aLastHypTrace) and len(oM4.aLastHypTrace) > 0 {
            cSrc = "" + oM4.aLastHypTrace[:source]
            cThk = "" + oM4.aLastHypTrace[:think_text]
            cRaw = "" + oM4.aLastHypTrace[:raw_output]
            cPrm = "" + oM4.aLastHypTrace[:compact_prompt]
            nTps = 0.0 + oM4.aLastHypTrace[:tokens_per_sec]
            nMs  = 0.0 + oM4.aLastHypTrace[:m4_ms]
        }
        if bDeep and cSrc = "DETERMINISTIC" { cSrc = "DEEP_DETERMINISTIC" }
        recordEventAndDebug(cTag, "AUDIT", cTarget, "PROACTIVE", 0.0, cTag, false, false, 0.0, 0.0, nMs, nMs, cSrc, "", cPrm, cRaw, cThk, nTps, "")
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

        # Two-Tier Memory Promotion: LLM-only detections are PROVISIONAL;
        # deterministic proofs / Canary / Prober promote to CONFIRMED_VACCINE.
        cTier = "CONFIRMED_VACCINE"
        if oBrainRes[:source] = "QWEN_LLM" or oBrainRes[:source] = "EXTERNAL_OPENAI" {
            cTier = "PROVISIONAL"
        }
        oM2.oMemory.storeEpisode(aPrims, cWrapper, oBrainRes[:intent], false, cPayload, 0.90, false, false, cTier)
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
            oM2.oMemory.storeEpisode(["COVERT_EXFILTRATION"], "CANARY_TRIGGER", "CONFIRMED_EXFIL", false, cOutboundText, 0.99, false, false, "CONFIRMED_VACCINE")
            savePersistentState()
        }
        return oLeak
    }

    private

    func isCriticalTarget(cTargetNode) {
        if cTargetNode = "db_api" { return true }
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
