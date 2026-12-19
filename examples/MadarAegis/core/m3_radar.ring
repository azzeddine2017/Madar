/*
* Module: core/m3_radar.ring
* Description: [M3] BehavioralRadar - Per-endpoint EWMA baselines, Shannon
*              entropy, LiveAttackGraph Kill-Chain correlation, 4-zone
*              escalation (GREEN/YELLOW/ORANGE/RED), and TacticalCaseDossier.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"

class BehavioralRadar {

    aBaselines = []   # [ [cEndpoint, [:mean_len, :mean_entropy, :mean_latency_ms, :error_rate, :sample_count]], ... ]
    aSessions  = []   # [ [cSessionId, [:stages, :events, :momentum, :last_zone, :last_score]], ... ]
    nEwmaAlpha = 0.20
    nMaxWindow = 20

    func init() {
        aBaselines = []
        aSessions  = []
    }

    /*
    * Function: shannonEntropy
    * Description: Computes Shannon entropy (bits/char) of a string.
    */
    func shannonEntropy(cText) {
        if not isstring(cText) or len(cText) = 0 {
            return 0.0
        }
        nLen = len(cText)
        aCounts = list(256)
        for i = 1 to 256 { aCounts[i] = 0 }

        for i = 1 to nLen {
            nByte = ascii(cText[i]) + 1
            if nByte >= 1 and nByte <= 256 {
                aCounts[nByte] = aCounts[nByte] + 1
            }
        }

        nEntropy = 0.0
        nLog2 = log(2.0)
        for i = 1 to 256 {
            if aCounts[i] > 0 {
                nP = (0.0 + aCounts[i]) / nLen
                nEntropy -= nP * (log(nP) / nLog2)
            }
        }
        return nEntropy
    }

    /*
    * Function: getBaseline
    * Description: Returns EWMA baseline map for an endpoint, or NULL.
    */
    func getBaseline(cEndpoint) {
        for aEntry in aBaselines {
            if aEntry[1] = cEndpoint {
                return aEntry[2]
            }
        }
        return NULL
    }

    /*
    * Function: updateBaseline
    * Description: Updates per-endpoint EWMA baseline with a benign observation.
    */
    func updateBaseline(cEndpoint, nLen, nEntropy, nLatencyMs, bIsError = false) {
        nErrVal = 0.0
        if bIsError { nErrVal = 1.0 }

        for i = 1 to len(aBaselines) {
            if aBaselines[i][1] = cEndpoint {
                oB = aBaselines[i][2]
                nCount = oB[:sample_count] + 1
                nAlpha = nEwmaAlpha
                if nCount <= 5 { nAlpha = 1.0 / nCount }

                oB[:mean_len]        = (1.0 - nAlpha) * oB[:mean_len] + nAlpha * nLen
                oB[:mean_entropy]    = (1.0 - nAlpha) * oB[:mean_entropy] + nAlpha * nEntropy
                oB[:mean_latency_ms] = (1.0 - nAlpha) * oB[:mean_latency_ms] + nAlpha * nLatencyMs
                oB[:error_rate]      = (1.0 - nAlpha) * oB[:error_rate] + nAlpha * nErrVal
                oB[:sample_count]    = nCount
                aBaselines[i][2]     = oB
                return oB
            }
        }

        oNew = [
            :mean_len        = 0.0 + nLen,
            :mean_entropy    = 0.0 + nEntropy,
            :mean_latency_ms = 0.0 + nLatencyMs,
            :error_rate      = nErrVal,
            :sample_count    = 1
        ]
        aBaselines + [cEndpoint, oNew]
        return oNew
    }

    /*
    * Function: observeEvent
    * Description: Evaluates an incoming event against EWMA baseline, M2 primitives,
    *              M1 boundary criticality, and LiveAttackGraph Kill-Chain momentum.
    * Outputs: Map [:zone, :score, :stage, :momentum, :dossier, :baseline_updated]
    */
    func observeEvent(cSessionId, cEndpoint, cPayload, nLatencyMs, bIsError, aPrimitives = [], bCriticalBoundary = false, oM1 = NULL, cTargetNode = "") {
        nLen     = len(cPayload)
        nEntropy = shannonEntropy(cPayload)
        oBase    = getBaseline(cEndpoint)

        # 1. Statistical Anomaly Score (0.0 .. 1.0)
        nStatScore = 0.0
        if oBase != NULL and oBase[:sample_count] >= 3 {
            nLenRatio = 0.0
            if oBase[:mean_len] > 0 {
                nLenRatio = fabs(nLen - oBase[:mean_len]) / (oBase[:mean_len] + 32.0)
            }
            nEntDiff = fabs(nEntropy - oBase[:mean_entropy]) / 4.0
            nLatRatio = 0.0
            if oBase[:mean_latency_ms] > 0 {
                nLatRatio = fabs(nLatencyMs - oBase[:mean_latency_ms]) / (oBase[:mean_latency_ms] + 20.0)
            }
            nStatScore = (0.35 * clamp01(nLenRatio)) + (0.35 * clamp01(nEntDiff)) + (0.30 * clamp01(nLatRatio))
            if bIsError and oBase[:error_rate] < 0.15 {
                nStatScore += 0.15
            }
            nStatScore = clamp01(nStatScore)
        else
            if bIsError { nStatScore += 0.15 }
            if nEntropy > 4.8 { nStatScore += 0.15 }
        }

        # 2. Determine Kill-Chain Stage
        cStage = inferStage(aPrimitives, bIsError, nStatScore)

        # 3. Update LiveAttackGraph Session Momentum
        oSess = getOrCreateSession(cSessionId)
        aStages = oSess[:stages]
        if not listContains(aStages, cStage) and cStage != "BENIGN" {
            aStages + cStage
        }
        oSess[:stages] = aStages

        nHostileHits = oSess[:hostile_hits]
        if len(aPrimitives) > 0 {
            nHostileHits++
            oSess[:hostile_hits] = nHostileHits
        }

        aEvents = oSess[:events]
        aEvents + [cStage, cEndpoint, aPrimitives]
        if len(aEvents) > nMaxWindow {
            del(aEvents, 1)
        }
        oSess[:events] = aEvents

        # Momentum from multi-stage progression + repeated hostile hits
        nStageCount = len(aStages)
        nEffHits = nStageCount
        if nHostileHits > nEffHits { nEffHits = nHostileHits }
        nMomentum = 0.0
        if nEffHits = 1 { nMomentum = 0.18 }
        if nEffHits = 2 { nMomentum = 0.42 }
        if nEffHits = 3 { nMomentum = 0.62 }
        if nEffHits >= 4 { nMomentum = 0.78 }

        # 4. Primitive & Boundary Score
        nPrimScore = 0.0
        if len(aPrimitives) = 1 { nPrimScore = 0.38 }
        if len(aPrimitives) = 2 { nPrimScore = 0.68 }
        if len(aPrimitives) >= 3 { nPrimScore = 0.85 }

        nBoundBonus = 0.0
        if bCriticalBoundary { nBoundBonus = 0.20 }

        nRawScore = clamp01((0.25 * nStatScore) + (0.50 * nPrimScore) + (0.35 * nMomentum) + nBoundBonus)

        # Blatant evasion combo: PARSER_DIFFERENTIAL + (BOUNDARY_ESCAPE or CONTROL_PLANE_CROSSING)
        if listContains(aPrimitives, "PARSER_DIFFERENTIAL") and
           (listContains(aPrimitives, "BOUNDARY_ESCAPE") or listContains(aPrimitives, "CONTROL_PLANE_CROSSING")) {
            if nRawScore < 0.68 {
                nRawScore = 0.68
            }
        }

        # Active exfiltration combo: COVERT_EXFILTRATION + (CONTROL_PLANE_CROSSING or BOUNDARY_ESCAPE or CONFUSED_DEPUTY)
        if listContains(aPrimitives, "COVERT_EXFILTRATION") and
           (listContains(aPrimitives, "CONTROL_PLANE_CROSSING") or listContains(aPrimitives, "BOUNDARY_ESCAPE") or listContains(aPrimitives, "CONFUSED_DEPUTY")) {
            if nRawScore < 0.74 {
                nRawScore = 0.74
            }
        }

        # Anti-False-Positive Rule:
        # Statistical anomaly alone (no M2 primitives and no M1 critical boundary)
        # caps at YELLOW/ORANGE observation (<= 0.62) and NEVER triggers RED.
        if len(aPrimitives) = 0 and not bCriticalBoundary {
            if nRawScore > 0.62 {
                nRawScore = 0.62
            }
        }

        # 5. 4-Zone Escalation
        cZone = classifyZone(nRawScore)
        oSess[:last_zone]  = cZone
        oSess[:last_score] = nRawScore
        oSess[:momentum]   = nMomentum
        saveSession(cSessionId, oSess)

        bUpdatedBase = false
        if cZone = "GREEN" {
            updateBaseline(cEndpoint, nLen, nEntropy, nLatencyMs, bIsError)
            bUpdatedBase = true
        }

        oDossier = NULL
        if cZone = "ORANGE" or cZone = "RED" {
            oDossier = buildDossier(cSessionId, cEndpoint, oM1, cTargetNode, aPrimitives)
        }

        return [
            :zone             = cZone,
            :score            = nRawScore,
            :stage            = cStage,
            :momentum         = nMomentum,
            :dossier          = oDossier,
            :baseline_updated = bUpdatedBase
        ]
    }

    /*
    * Function: classifyZone
    * Description: Maps risk score to GREEN, YELLOW, ORANGE, or RED.
    */
    func classifyZone(nScore) {
        if nScore < 0.30 { return "GREEN" }
        if nScore <= 0.65 { return "YELLOW" }
        if nScore <= 0.85 { return "ORANGE" }
        return "RED"
    }

    /*
    * Function: buildDossier
    * Description: Generates a compact (< 100 tokens) TacticalCaseDossier.
    */
    func buildDossier(cSessionId, cEndpoint, oM1 = NULL, cTargetNode = "", aLatestPrims = []) {
        oSess = getOrCreateSession(cSessionId)
        cStageTrail = joinList(oSess[:stages], "->")
        if cStageTrail = "" { cStageTrail = "NONE" }

        aAllPrims = []
        for aEv in oSess[:events] {
            for cP in aEv[3] {
                if not listContains(aAllPrims, cP) { aAllPrims + cP }
            }
        }
        for cP in aLatestPrims {
            if not listContains(aAllPrims, cP) { aAllPrims + cP }
        }
        cPrimStr = joinList(aAllPrims, ",")
        if cPrimStr = "" { cPrimStr = "NONE" }

        cM1Sum = "M1:NONE"
        if oM1 != NULL and len(cTargetNode) > 0 {
            cM1Sum = oM1.summarizeForLLM(cTargetNode)
        }

        cCompact = f"SESS:{cSessionId}|EP:{cEndpoint}|Z:{oSess[:last_zone]}|SC:{oSess[:last_score]}|TRAIL:{cStageTrail}|PRIMS:{cPrimStr}|{cM1Sum}"

        return [
            :session_id   = cSessionId,
            :endpoint     = cEndpoint,
            :target_node  = cTargetNode,
            :zone         = oSess[:last_zone],
            :score        = oSess[:last_score],
            :stage_trail  = oSess[:stages],
            :primitives   = aAllPrims,
            :m1_summary   = cM1Sum,
            :compact_text = cCompact
        ]
    }

    /*
    * Function: getSessionState
    * Description: Returns LiveAttackGraph state for a session ID.
    */
    func getSessionState(cSessionId) {
        return getOrCreateSession(cSessionId)
    }

    /*
    * Function: clearSession
    * Description: Resets session trail (e.g., after false-positive calibration).
    */
    func clearSession(cSessionId) {
        for i = 1 to len(aSessions) {
            if aSessions[i][1] = cSessionId {
                del(aSessions, i)
                return true
            }
        }
        return false
    }

    private

    func inferStage(aPrimitives, bIsError, nStatScore) {
        if listContains(aPrimitives, "COVERT_EXFILTRATION") { return "EXFIL" }
        if listContains(aPrimitives, "CONTROL_PLANE_CROSSING") or
           listContains(aPrimitives, "BOUNDARY_ESCAPE") or
           listContains(aPrimitives, "CONFUSED_DEPUTY") {
            if listContains(aPrimitives, "PARSER_DIFFERENTIAL") {
                return "EVASION"
            }
            return "EXPLOIT"
        }
        if listContains(aPrimitives, "PARSER_DIFFERENTIAL") { return "EVASION" }
        if listContains(aPrimitives, "ORACLE_PROBING") or bIsError { return "ORACLE" }
        if nStatScore >= 0.25 { return "RECON" }
        return "BENIGN"
    }

    func getOrCreateSession(cSessionId) {
        for aEntry in aSessions {
            if aEntry[1] = cSessionId { return aEntry[2] }
        }
        oNew = [
            :stages       = [],
            :events       = [],
            :hostile_hits = 0,
            :momentum     = 0.0,
            :last_zone    = "GREEN",
            :last_score   = 0.0
        ]
        aSessions + [cSessionId, oNew]
        return oNew
    }

    func saveSession(cSessionId, oSess) {
        for i = 1 to len(aSessions) {
            if aSessions[i][1] = cSessionId {
                aSessions[i][2] = oSess
                return
            }
        }
        aSessions + [cSessionId, oSess]
    }

    func clamp01(nVal) {
        if nVal < 0.0 { return 0.0 }
        if nVal > 1.0 { return 1.0 }
        return nVal
    }

    func listContains(aList, cVal) {
        for x in aList { if x = cVal { return true } }
        return false
    }

    func joinList(aList, cSep) {
        cOut = ""
        for i = 1 to len(aList) {
            if i > 1 { cOut += cSep }
            cOut += aList[i]
        }
        return cOut
    }
}
