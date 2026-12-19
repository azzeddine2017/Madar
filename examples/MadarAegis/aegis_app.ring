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

    aBriefings = []

    func init(cLlmPath = "", cStatePath = "data/aegis_state.json") {
        oM1 = new SystemSelfModel()
        oM2 = new AttackPrimitives()
        oM3 = new BehavioralRadar()
        oM4 = new HackerBrain(cLlmPath)
        oM5 = new DeceptionEngine()
        oM6 = new SysadminCopilot(ref(oM1), ref(oM2), ref(oM3), ref(oM4), ref(oM5))
        oDiscover = new TopologyAutoDiscover()
        oPersist  = new AegisPersistence(cStatePath)
        aBriefings = []
    }

    func initFromEnvironment(cTopoPath = "aegis_topology.json", cScanDir = ".") {
        oRes = oDiscover.discover(ref(oM1), cTopoPath, cScanDir)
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
        # 1. [M2] Primitive Classification & Parser Differential Normalization
        aPrimRes = oM2.classifyPrimitives(cPayload, aContext)
        aPrims   = aPrimRes[:primitives]

        # 1.5. Enforce active applied gates (e.g., Post_DNS_RFC1918_Egress_Gate)
        if oM6.hasAppliedGate("Post_DNS_RFC1918_Egress_Gate") {
            for cP in aPrims {
                if cP = "BOUNDARY_ESCAPE" {
                    oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
                    return [
                        :zone       = "RED",
                        :score      = 0.99,
                        :action     = "GATE_BLOCK_AND_TRAP",
                        :primitives = aPrims,
                        :radar      = NULL,
                        :brain      = NULL,
                        :shadow     = oShadow,
                        :brief      = "[GATE ENFORCED] Post_DNS_RFC1918_Egress_Gate blocked BOUNDARY_ESCAPE on " + cSessionId
                    ]
                }
            }
        }

        # 2. [M1] Check boundary criticality
        bCritical = isCriticalTarget(cTargetNode)

        # 3. [M3] Behavioral Radar & Kill-Chain Momentum
        oRadRes = oM3.observeEvent(cSessionId, cEndpoint, cPayload, nLatencyMs, bIsError, aPrims, bCritical, oM1, cTargetNode)

        # If already trapped, persist Shadow Trap for all subsequent requests until calibrated
        if oM5.isTrapped(cSessionId) {
            oShadow = oM5.respondInShadow(cSessionId, cEndpoint, cPayload)
            return [
                :zone       = oRadRes[:zone],
                :score      = oRadRes[:score],
                :action     = "DECEIVE_AND_TRAP",
                :primitives = aPrims,
                :radar      = oRadRes,
                :brain      = NULL,
                :shadow     = oShadow,
                :brief      = ""
            ]
        }

        cAction   = "ALLOW_AND_LOG"
        oBrainRes = NULL
        oShadow   = NULL
        cBrief    = ""

        # 4. Escalate ORANGE/RED to [M4] HackerBrain
        if oRadRes[:zone] = "ORANGE" or oRadRes[:zone] = "RED" {
            oBrainRes = oM4.analyzeDossier(oRadRes[:dossier], oM1, oM2, cPayload)
            cAction   = oBrainRes[:action]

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
            else
                cAction = "SILENT_WATCH"
            }
        }

        return [
            :zone       = oRadRes[:zone],
            :score      = oRadRes[:score],
            :action     = cAction,
            :primitives = aPrims,
            :radar      = oRadRes,
            :brain      = oBrainRes,
            :shadow     = oShadow,
            :brief      = cBrief
        ]
    }

    /*
    * Function: mapEndpointToNode
    * Description: Maps incoming HTTP paths to M1 trust-boundary node IDs.
    */
    func mapEndpointToNode(cPath) {
        cLow = lower(trim(cPath))
        if substr(cLow, "/fetch") > 0 or substr(cLow, "/proxy") > 0 {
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
    * Function: inspectOutbound
    * Description: Checks outbound response/egress for Canary leaks (100% certainty).
    */
    func inspectOutbound(cSessionId, cOutboundText) {
        oLeak = oM5.checkCanaryLeak(cOutboundText)
        if oLeak[:leaked] {
            oM5.revokeCapability(cSessionId, "NET_OUT")
            oM5.revokeCapability(cSessionId, "EXEC")
            oM2.oMemory.storeEpisode(["COVERT_EXFILTRATION"], "CANARY_TRIGGER", "CONFIRMED_EXFIL", false, cOutboundText)
        }
        return oLeak
    }

    private

    func isCriticalTarget(cTargetNode) {
        if len(cTargetNode) = 0 { return false }
        oNode = oM1.getNode(cTargetNode)
        if oNode = NULL { return false }
        if oNode[:zone] >= 3 or oNode[:sensitivity] = "CRITICAL" or oNode[:sensitivity] = "HIGH" {
            return true
        }
        return false
    }
}
