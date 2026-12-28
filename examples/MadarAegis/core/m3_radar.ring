/*
* Module: core/m3_radar.ring
* Description: [M3] BehavioralRadar - Per-endpoint EWMA baselines, Shannon
*              entropy, LiveAttackGraph Kill-Chain correlation, 4-zone
*              escalation (GREEN/YELLOW/ORANGE/RED), and TacticalCaseDossier.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"

class BehavioralRadar {

    aBaselines      = []   # [ [cEndpoint, [:mean_len, :mean_entropy, :mean_latency_ms, :error_rate, :sample_count]], ... ]
    aSessions       = []   # [ [cSessionId, [:stages, :events, :hostile_hits, :momentum, :last_zone, :last_score, :risk_history, :ood_drift, :crescendo, :actor_id]], ... ]
    aActors         = []   # [ [cActorId, [:sessions, :stages, :hostile_hits, :momentum, :trapped, :risk_history]], ... ]
    aSessionToActor = []   # [ [cSessionId, cActorId], ... ]
    aCentroids      = []   # [ [cEndpoint, [:vec, :count]], ... ]
    nEwmaAlpha      = 0.20
    nMaxWindow      = 20
    bUseBgeOOD      = false

    func init() {
        aBaselines      = []
        aSessions       = []
        aActors         = []
        aSessionToActor = []
        aCentroids      = []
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
    *              M1 boundary criticality, LiveAttackGraph Kill-Chain momentum,
    *              Cross-Identity Actor linking, Semantic OOD drift, and Crescendo.
    * Outputs: Map [:zone, :score, :stage, :momentum, :dossier, :baseline_updated,
    *               :actor_id, :actor_linked, :ood_drift, :ood_sim, :crescendo]
    */
    func observeEvent(cSessionId, cEndpoint, cPayload, nLatencyMs, bIsError, aPrimitives = [], bCriticalBoundary = false, oM1 = NULL, cTargetNode = "", cActorHint = "", oBgeModel = NULL) {
        nLen     = len(cPayload)
        nEntropy = shannonEntropy(cPayload)
        oBase    = getBaseline(cEndpoint)

        # 0. Cross-Identity Actor Linking
        cActorId     = resolveActorId(cSessionId, cActorHint)
        bActorLinked = false
        oActor       = NULL
        if len(cActorId) > 0 {
            oActor = getOrCreateActor(cActorId)
            addUniqueStr(oActor[:sessions], cSessionId)
            if len(oActor[:sessions]) > 1 { bActorLinked = true }
        }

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

        # 1.5. Semantic OOD Anomaly Detection (BGE-M3 + RingTensor / deterministic fallback)
        aEmbVec   = computeEmbeddingVec(cPayload, oBgeModel)
        oOodRes   = computeOODScore(cEndpoint, aEmbVec)
        bOodDrift = oOodRes[:is_ood]
        nOodSim   = oOodRes[:sim]
        nOodBonus = 0.0
        if bOodDrift and len(aPrimitives) = 0 {
            nOodBonus = 0.36 * oOodRes[:ood_score]
            if nOodBonus < 0.34 { nOodBonus = 0.34 }
        }

        # 2. Determine Kill-Chain Stage
        cStage = inferStage(aPrimitives, bIsError, nStatScore)
        if bOodDrift and cStage = "BENIGN" {
            cStage = "OOD_ANOMALY"
        }

        # 3. Update LiveAttackGraph Session & Actor Momentum
        oSess = getOrCreateSession(cSessionId)
        if oActor != NULL {
            for cAst in oActor[:stages] {
                if not listContains(oSess[:stages], cAst) { oSess[:stages] + cAst }
            }
            if oActor[:hostile_hits] > oSess[:hostile_hits] {
                oSess[:hostile_hits] = oActor[:hostile_hits]
            }
            if len(oSess[:risk_history]) = 0 and len(oActor[:risk_history]) > 0 {
                for nR in oActor[:risk_history] { oSess[:risk_history] + nR }
            }
            oSess[:actor_id] = cActorId
        }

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

        nActorBonus = 0.0
        if bActorLinked and oActor != NULL and oActor[:hostile_hits] >= 2 and len(aPrimitives) > 0 {
            nActorBonus = 0.08
        }

        nRawScore = clamp01((0.25 * nStatScore) + (0.50 * nPrimScore) + (0.35 * nMomentum) + nBoundBonus + nOodBonus + nActorBonus)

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

        # Explicit multi-token SQLi, XSS, CmdInj, SSRF/Traversal, or Markdown Exfil on non-docs endpoints
        if cTargetNode != "docs_api" and len(aPrimitives) > 0 {
            cPayNorm = lower(substr("" + cPayload, "+", " "))
            bExplicitHit = false
            if listContains(aPrimitives, "CONTROL_PLANE_CROSSING") {
                bSqlV = (substr(cPayNorm, "union select") > 0 or substr(cPayNorm, "or 1=1") > 0 or substr(cPayNorm, "drop table") > 0 or substr(cPayNorm, "sleep(") > 0)
                bSqlS = (substr(cPayNorm, "--") > 0 or substr(cPayNorm, "' or ") > 0 or substr(cPayNorm, "';") > 0 or substr(cPayNorm, "1=1") > 0 or substr(cPayNorm, "sleep(") > 0)
                bXss  = (substr(cPayNorm, "<script") > 0 or substr(cPayNorm, "onerror=") > 0 or substr(cPayNorm, "onload=") > 0 or substr(cPayNorm, "javascript:alert") > 0)
                bCmd  = (substr(cPayNorm, "; id") > 0 or substr(cPayNorm, "&& whoami") > 0 or substr(cPayNorm, "&& id") > 0 or substr(cPayNorm, "| whoami") > 0 or substr(cPayNorm, "cat /etc/") > 0 or substr(cPayNorm, "override policy") > 0)
                if (bSqlV and bSqlS) or bXss or bCmd { bExplicitHit = true }
            }
            if listContains(aPrimitives, "BOUNDARY_ESCAPE") {
                if substr(cPayNorm, "169.254.169.254") > 0 or substr(cPayNorm, "127.0.0.1") > 0 or
                   substr(cPayNorm, "../") > 0 or substr(cPayNorm, "..\") > 0 or
                   substr(cPayNorm, "/etc/passwd") > 0 or substr(cPayNorm, "win.ini") > 0 or
                   substr(cPayNorm, "%2e%2e") > 0 {
                    bExplicitHit = true
                }
            }
            if listContains(aPrimitives, "COVERT_EXFILTRATION") and substr(cPayNorm, "![") > 0 and substr(cPayNorm, "http") > 0 {
                bExplicitHit = true
            }
            if bExplicitHit and nRawScore < 0.68 {
                nRawScore = 0.68
            }
        }

        # Multi-Turn Crescendo Tracking (16-step sliding risk trajectory)
        aHist = oSess[:risk_history]
        aHist + nRawScore
        if len(aHist) > 16 { del(aHist, 1) }
        oSess[:risk_history] = aHist
        bCrescendo = detectCrescendo(aHist)
        if bCrescendo {
            if not listContains(oSess[:stages], "CRESCENDO") {
                oSess[:stages] + "CRESCENDO"
            }
            if nRawScore < 0.68 {
                nRawScore = 0.68
            }
        }

        # Anti-False-Positive Rule:
        # Statistical/OOD anomaly alone (no M2 primitives, no M1 critical boundary, no crescendo)
        # caps at YELLOW/ORANGE observation (<= 0.62) and NEVER triggers RED.
        if len(aPrimitives) = 0 and not bCriticalBoundary and not bCrescendo {
            if nRawScore > 0.62 {
                nRawScore = 0.62
            }
        }

        # 5. 4-Zone Escalation
        cZone = classifyZone(nRawScore)
        oSess[:last_zone]  = cZone
        oSess[:last_score] = nRawScore
        oSess[:momentum]   = nMomentum
        oSess[:ood_drift]  = bOodDrift
        oSess[:crescendo]  = bCrescendo
        saveSession(cSessionId, oSess)

        if oActor != NULL {
            oActor[:stages]       = oSess[:stages]
            oActor[:hostile_hits] = oSess[:hostile_hits]
            oActor[:momentum]     = nMomentum
            oActor[:risk_history] = oSess[:risk_history]
            saveActor(cActorId, oActor)
        }

        bUpdatedBase = false
        if cZone = "GREEN" {
            updateBaseline(cEndpoint, nLen, nEntropy, nLatencyMs, bIsError)
            updateNormalCentroid(cEndpoint, aEmbVec)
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
            :baseline_updated = bUpdatedBase,
            :actor_id         = cActorId,
            :actor_linked     = bActorLinked,
            :ood_drift        = bOodDrift,
            :ood_sim          = nOodSim,
            :crescendo        = bCrescendo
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
    * Function: getCampaignStories
    * Description: Aggregates all sessions linked to each ActorId into structured
    *              cross-session campaign narratives.
    */
    func getCampaignStories() {
        aStories = []
        for aEntry in aActors {
            cActorId = aEntry[1]
            oActor   = aEntry[2]
            aSessIds = oActor[:sessions]
            aEps     = []
            nOod     = 0
            nCres    = 0

            for cSid in aSessIds {
                oS = getOrCreateSession(cSid)
                if oS[:ood_drift] { nOod++ }
                if oS[:crescendo] { nCres++ }
                for aEv in oS[:events] {
                    if len(aEv) >= 2 and not listContains(aEps, aEv[2]) {
                        aEps + aEv[2]
                    }
                }
            }

            cSessStr  = joinList(aSessIds, ", ")
            cStageStr = joinList(oActor[:stages], "->")
            if cStageStr = "" { cStageStr = "NONE" }
            cEpStr = joinList(aEps, ", ")
            if cEpStr = "" { cEpStr = "/" }

            cTrapLbl = "MONITORED"
            if oActor[:trapped] { cTrapLbl = "TRAPPED" }

            cStory = f"Campaign {cActorId} ({cTrapLbl}): {len(aSessIds)} session(s) [{cSessStr}] | Stages: {cStageStr} | Targets: [{cEpStr}] | OOD={nOod}, Crescendo={nCres}"
            aStories + [
                :actor_id        = cActorId,
                :sessions        = aSessIds,
                :stages          = oActor[:stages],
                :endpoints       = aEps,
                :ood_count       = nOod,
                :crescendo_count = nCres,
                :trapped         = oActor[:trapped],
                :story_text      = cStory
            ]
        }
        return aStories
    }

    /*
    * Function: clearSession
    * Description: Resets session trail (e.g., after false-positive calibration).
    */
    func clearSession(cSessionId) {
        cAct = getActorId(cSessionId)
        if len(cAct) > 0 {
            oAct = getOrCreateActor(cAct)
            oAct[:trapped]      = false
            oAct[:stages]       = []
            oAct[:hostile_hits] = 0
            oAct[:momentum]     = 0.0
            oAct[:risk_history] = []
            saveActor(cAct, oAct)
        }
        for i = 1 to len(aSessions) {
            if aSessions[i][1] = cSessionId {
                del(aSessions, i)
                return true
            }
        }
        return false
    }

    func getActorId(cSessionId) {
        for aPair in aSessionToActor {
            if aPair[1] = cSessionId { return aPair[2] }
        }
        return ""
    }

    func markActorTrapped(cSessionId) {
        cAct = getActorId(cSessionId)
        if len(cAct) = 0 { return false }
        oAct = getOrCreateActor(cAct)
        oAct[:trapped] = true
        saveActor(cAct, oAct)
        return true
    }

    func isActorTrapped(cSessionId) {
        cAct = getActorId(cSessionId)
        if len(cAct) = 0 { return false }
        oAct = getOrCreateActor(cAct)
        return oAct[:trapped]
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
            :last_score   = 0.0,
            :risk_history = [],
            :ood_drift    = false,
            :crescendo    = false,
            :actor_id     = ""
        ]
        aSessions + [cSessionId, oNew]
        if len(aSessions) > 512 { del(aSessions, 1) }
        return oNew
    }

    func resolveActorId(cSessionId, cActorHint) {
        cExisting = getActorId(cSessionId)
        if len(trim(cActorHint)) = 0 { return cExisting }
        nH = 5381
        for i = 1 to len(cActorHint) {
            nH = ((nH * 33) + ascii(cActorHint[i])) % 999983
        }
        cAct = "ACT_" + nH
        bFound = false
        for i = 1 to len(aSessionToActor) {
            if aSessionToActor[i][1] = cSessionId {
                aSessionToActor[i][2] = cAct
                bFound = true
                exit
            }
        }
        if not bFound { aSessionToActor + [cSessionId, cAct] }
        return cAct
    }

    func getOrCreateActor(cActorId) {
        for aEntry in aActors {
            if aEntry[1] = cActorId { return aEntry[2] }
        }
        oNew = [
            :sessions     = [],
            :stages       = [],
            :hostile_hits = 0,
            :momentum     = 0.0,
            :trapped      = false,
            :risk_history = []
        ]
        aActors + [cActorId, oNew]
        if len(aActors) > 256 { del(aActors, 1) }
        return oNew
    }

    func saveActor(cActorId, oActor) {
        for i = 1 to len(aActors) {
            if aActors[i][1] = cActorId {
                aActors[i][2] = oActor
                return
            }
        }
        aActors + [cActorId, oActor]
    }

    func detectCrescendo(aHist) {
        nLen = len(aHist)
        if nLen < 5 { return false }
        nStart = 1
        if nLen > 10 { nStart = nLen - 9 }
        nSpan  = nLen - nStart
        nRiseCount = 0
        for i = nStart + 1 to nLen {
            if aHist[i] > aHist[i - 1] + 0.005 {
                nRiseCount++
            }
        }
        nNetRise = aHist[nLen] - aHist[nStart]
        if nRiseCount >= 4 and nNetRise >= 0.14 and aHist[nLen] >= 0.22 {
            return true
        }
        if nSpan >= 5 and (nRiseCount * 1.0 / nSpan) >= 0.65 and nNetRise >= 0.14 and aHist[nLen] >= 0.22 {
            return true
        }
        return false
    }

    func computeEmbeddingVec(cPayload, oBgeModel = NULL) {
        if bUseBgeOOD and oBgeModel != NULL and len(trim(cPayload)) > 0 {
            try {
                aVec = oBgeModel.embedding(cPayload)
                if islist(aVec) and len(aVec) > 0 {
                    return l2Normalize(aVec)
                }
            catch
            }
        }
        # Deterministic 32-dim structural/n-gram fallback vector
        aVec = list(32)
        for i = 1 to 32 { aVec[i] = 0.0 }
        cWork = "" + cPayload
        nPayLen = len(cWork)
        if nPayLen = 0 {
            aVec[1] = 1.0
            return aVec
        }
        nAlpha = 0  nDigit = 0  nSpace = 0  nPunct = 0  nUpper = 0  nSlash = 0  nEq = 0  nBrace = 0
        for i = 1 to nPayLen {
            nC = ascii(cWork[i])
            if (nC >= 65 and nC <= 90) {
                nAlpha++
                nUpper++
            elseif (nC >= 97 and nC <= 122)
                nAlpha++
            elseif (nC >= 48 and nC <= 57)
                nDigit++
            elseif nC = 32 or nC = 9 or nC = 10
                nSpace++
            else
                nPunct++
            }
            if nC = 47 { nSlash++ }
            if nC = 61 or nC = 63 { nEq++ }
            if nC = 123 or nC = 125 or nC = 60 or nC = 62 { nBrace++ }
            if i < nPayLen {
                nBin = 9 + (((nC * 31) + ascii(cWork[i + 1])) % 24)
                aVec[nBin] = aVec[nBin] + 1.0
            }
        }
        aVec[1] = (0.0 + nAlpha) / nPayLen
        aVec[2] = (0.0 + nDigit) / nPayLen
        aVec[3] = (0.0 + nSpace) / nPayLen
        aVec[4] = (0.0 + nPunct) / nPayLen
        aVec[5] = (0.0 + nUpper) / nPayLen
        aVec[6] = (0.0 + nSlash) / nPayLen
        aVec[7] = (0.0 + nEq) / nPayLen
        aVec[8] = (0.0 + nBrace) / nPayLen
        return l2Normalize(aVec)
    }

    func l2Normalize(aVec) {
        nSq = 0.0
        for v in aVec { nSq += (v * v) }
        nNorm = sqrt(nSq)
        if nNorm <= 0.000001 { return aVec }
        aOut = []
        for v in aVec { aOut + (v / nNorm) }
        return aOut
    }

    func cosineSimilarity(aVecA, aVecB) {
        if len(aVecA) != len(aVecB) or len(aVecA) = 0 { return 0.0 }
        nDot = 0.0
        nNa  = 0.0
        nNb  = 0.0
        for i = 1 to len(aVecA) {
            nDot += aVecA[i] * aVecB[i]
            nNa  += aVecA[i] * aVecA[i]
            nNb  += aVecB[i] * aVecB[i]
        }
        nDen = sqrt(nNa) * sqrt(nNb)
        if nDen <= 0.000001 { return 0.0 }
        return nDot / nDen
    }

    func updateNormalCentroid(cEndpoint, aVec) {
        for i = 1 to len(aCentroids) {
            if aCentroids[i][1] = cEndpoint {
                oC = aCentroids[i][2]
                nCnt = oC[:count]
                aCur = oC[:vec]
                if len(aCur) != len(aVec) { return }
                aNew = []
                for j = 1 to len(aVec) {
                    aNew + ((aCur[j] * nCnt + aVec[j]) / (nCnt + 1.0))
                }
                oC[:vec]   = l2Normalize(aNew)
                oC[:count] = nCnt + 1
                aCentroids[i][2] = oC
                return
            }
        }
        aCentroids + [cEndpoint, [:vec = l2Normalize(aVec), :count = 1]]
    }

    func computeOODScore(cEndpoint, aVec) {
        for aEntry in aCentroids {
            if aEntry[1] = cEndpoint {
                oC = aEntry[2]
                if oC[:count] < 3 or len(oC[:vec]) != len(aVec) {
                    return [:is_ood = false, :sim = 1.0, :ood_score = 0.0]
                }
                nSim = cosineSimilarity(aVec, oC[:vec])
                nThresh = 0.48
                if len(aVec) > 64 { nThresh = 0.58 }
                if nSim < nThresh {
                    nScore = clamp01(((nThresh - nSim) / nThresh) * 1.6)
                    return [:is_ood = true, :sim = nSim, :ood_score = nScore]
                }
                return [:is_ood = false, :sim = nSim, :ood_score = 0.0]
            }
        }
        return [:is_ood = false, :sim = 1.0, :ood_score = 0.0]
    }

    func addUniqueStr(aList, cVal) {
        for x in aList { if x = cVal { return } }
        aList + cVal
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
