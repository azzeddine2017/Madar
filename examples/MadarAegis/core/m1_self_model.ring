/*
* Module: core/m1_self_model.ring
* Description: [M1] SystemSelfModel - Trust-Boundary Graph, BFS Attack Paths,
*              Lethal Trifecta Detection, Blast Radius, Runtime Drift, and What-If.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"

class SystemSelfModel {

    aNodes     = []   # List of [:id, cId, :type, cType, :zone, nZone, :sensitivity, cSens, :intent, cIntent]
    aEdges     = []   # List of [:from, cFrom, :to, cTo, :relation, cRel, :gates, aGates, :origin, cOrigin]
    aContracts = []   # List of [cNodeId, [:allowed_relations, :forbidden_targets]]

    func init() {
        aNodes     = []
        aEdges     = []
        aContracts = []
    }

    /*
    * Function: addNode
    * Description: Adds or updates a node in the trust-boundary graph.
    */
    func addNode(cId, cType, nZone, cSensitivity = "LOW", cIntent = "") {
        nIdx = findNodeIndex(cId)
        aNode = [
            :id          = cId,
            :type        = upper(cType),
            :zone        = nZone,
            :sensitivity = upper(cSensitivity),
            :intent      = cIntent
        ]
        if nIdx > 0 {
            aNodes[nIdx] = aNode
        else
            aNodes + aNode
        }
        return true
    }

    /*
    * Function: getNode
    * Description: Returns node map by ID, or NULL if not found.
    */
    func getNode(cId) {
        nIdx = findNodeIndex(cId)
        if nIdx > 0 {
            return aNodes[nIdx]
        }
        return NULL
    }

    /*
    * Function: addEdge
    * Description: Adds a directed edge with optional security gates and origin.
    */
    func addEdge(cFrom, cTo, cRelation, aGates = [], cOrigin = "STATIC") {
        if isstring(aGates) {
            if len(trim(aGates)) = 0 {
                aGates = []
            else
                aGates = [aGates]
            }
        }
        cUpOrig = upper(cOrigin)
        cUpRel  = upper(trim(cRelation))
        for i = 1 to len(aEdges) {
            if aEdges[i][:from] = cFrom and aEdges[i][:to] = cTo and upper(trim(aEdges[i][:relation])) = cUpRel {
                if len(aGates) > 0 and isWeakGate(aEdges[i][:gates]) {
                    aEdges[i][:gates] = aGates
                }
                if cUpOrig = "STATIC" { aEdges[i][:origin] = "STATIC" }
                return true
            }
        }
        aEdge = [
            :from     = cFrom,
            :to       = cTo,
            :relation = cRelation,
            :gates    = aGates,
            :origin   = cUpOrig
        ]
        aEdges + aEdge
        return true
    }

    /*
    * Function: recordRuntimeEdge
    * Description: Records a runtime-observed capability edge. Returns true and
    *              marks origin as RUNTIME_SHADOW if undocumented.
    */
    func recordRuntimeEdge(cFrom, cTo, cRelation) {
        for oEdge in aEdges {
            if oEdge[:from] = cFrom and oEdge[:to] = cTo and upper(oEdge[:relation]) = upper(cRelation) {
                return false
            }
        }
        addEdge(cFrom, cTo, cRelation, [], "RUNTIME_SHADOW")
        return true
    }

    /*
    * Function: setIntentContract
    * Description: Declares allowed relations and forbidden targets for a node.
    */
    func setIntentContract(cNodeId, aAllowedRelations = [], aForbiddenTargets = []) {
        aAllowUp = []
        for cR in aAllowedRelations { aAllowUp + upper(trim(cR)) }
        oCon = [
            :allowed_relations = aAllowUp,
            :forbidden_targets = aForbiddenTargets
        ]
        for i = 1 to len(aContracts) {
            if aContracts[i][1] = cNodeId {
                aContracts[i][2] = oCon
                return true
            }
        }
        aContracts + [cNodeId, oCon]
        return true
    }

    /*
    * Function: checkIntentViolations
    * Description: Audits all static & RUNTIME_SHADOW edges against declared
    *              node Intent-Capability Contracts.
    */
    func checkIntentViolations() {
        aViolations = []
        for oEdge in aEdges {
            cFrom = oEdge[:from]
            oCon  = NULL
            for aEntry in aContracts {
                if aEntry[1] = cFrom {
                    oCon = aEntry[2]
                    exit
                }
            }
            if oCon = NULL { loop }

            cRelUp = upper(trim(oEdge[:relation]))
            bRelViol = false
            if len(oCon[:allowed_relations]) > 0 {
                bFound = false
                for cAllow in oCon[:allowed_relations] {
                    if cAllow = cRelUp { bFound = true  exit }
                }
                if not bFound { bRelViol = true }
            }

            bTargetViol = false
            for cForb in oCon[:forbidden_targets] {
                if cForb = oEdge[:to] { bTargetViol = true  exit }
            }

            if bRelViol or bTargetViol {
                cReason = ""
                if bRelViol { cReason += "Disallowed relation '" + oEdge[:relation] + "'" }
                if bTargetViol {
                    if len(cReason) > 0 { cReason += " & " }
                    cReason += "Forbidden target '" + oEdge[:to] + "'"
                }
                aViolations + [
                    :type     = "INTENT_VIOLATION",
                    :severity = "CRITICAL",
                    :from     = cFrom,
                    :to       = oEdge[:to],
                    :relation = oEdge[:relation],
                    :origin   = oEdge[:origin],
                    :reason   = cReason
                ]
            }
        }
        return aViolations
    }

    /*
    * Function: isWeakGate
    * Description: Returns true if edge has no gates or only weak/bypassable gates.
    */
    func isWeakGate(aGates) {
        if not islist(aGates) or len(aGates) = 0 {
            return true
        }
        for cGate in aGates {
            cUp = upper(trim(cGate))
            if cUp != "" and cUp != "NONE" and left(cUp, 11) != "PROMPT_ONLY" and cUp != "BASIC" {
                return false
            }
        }
        return true
    }

    /*
    * Function: findExposedPaths
    * Description: BFS from all Z0 sources to Z3 / HIGH / CRITICAL sinks/assets
    *              across edges with missing or weak gates.
    */
    func findExposedPaths(nMaxHops = 6) {
        aResults = []
        aSources = []
        for oNode in aNodes {
            if oNode[:zone] = 0 or oNode[:type] = "SOURCE" {
                aSources + oNode[:id]
            }
        }

        for cSrc in aSources {
            aQueue = [ [cSrc, [cSrc], []] ]
            aBestDepth = []

            while len(aQueue) > 0 {
                aItem = aQueue[1]
                del(aQueue, 1)
                cCurr     = aItem[1]
                aPath     = aItem[2]
                aWeakList = aItem[3]
                nHops     = len(aPath) - 1

                if nHops > 0 {
                    oCurrNode = getNode(cCurr)
                    if oCurrNode != NULL {
                        bIsTarget = false
                        if oCurrNode[:zone] >= 3 {
                            bIsTarget = true
                        elseif (oCurrNode[:type] = "SINK" or oCurrNode[:type] = "ASSET") and
                               (oCurrNode[:sensitivity] = "CRITICAL" or oCurrNode[:sensitivity] = "HIGH")
                            bIsTarget = true
                        }
                        if bIsTarget {
                            aResults + [
                                :source     = cSrc,
                                :target     = cCurr,
                                :path       = aPath,
                                :hops       = nHops,
                                :weak_gates = aWeakList
                            ]
                        }
                    }
                }

                if nHops >= nMaxHops {
                    loop
                }

                for oEdge in aEdges {
                    if oEdge[:from] = cCurr and isWeakGate(oEdge[:gates]) {
                        cNext = oEdge[:to]
                        if not listContains(aPath, cNext) {
                            aNewPath = cloneList(aPath)
                            aNewPath + cNext
                            aNewWeak = cloneList(aWeakList)
                            cGateDesc = "NONE"
                            if len(oEdge[:gates]) > 0 { cGateDesc = oEdge[:gates][1] }
                            aNewWeak + (cCurr + "->" + cNext + ":" + cGateDesc)
                            aQueue + [cNext, aNewPath, aNewWeak]
                        }
                    }
                }
            }
        }
        return aResults
    }

    /*
    * Function: checkLethalTrifecta
    * Description: Detects any COMPONENT reachable from Z0 (via weak/ungated paths)
    *              that can reach both a sensitive ASSET and an external/exec SINK.
    */
    func checkLethalTrifecta() {
        aTrifectas = []
        aZ0Nodes = []
        for oNode in aNodes {
            if oNode[:zone] = 0 {
                aZ0Nodes + oNode[:id]
            }
        }

        for oNode in aNodes {
            if oNode[:type] != "COMPONENT" { loop }
            cCompId = oNode[:id]

            # 1. Reachable from Z0?
            bFromZ0 = false
            for cZ0 in aZ0Nodes {
                if cZ0 = cCompId or canReachWeak(cZ0, cCompId) {
                    bFromZ0 = true
                    exit
                }
            }
            if not bFromZ0 { loop }

            # 2. Can reach sensitive ASSET and external/exec SINK?
            aAssets = []
            aSinks  = []
            aReach  = bfsWeakReachable(cCompId)
            for cReachId in aReach {
                if cReachId = cCompId { loop }
                oReachNode = getNode(cReachId)
                if oReachNode = NULL { loop }
                if oReachNode[:type] = "ASSET" and (oReachNode[:sensitivity] = "CRITICAL" or oReachNode[:sensitivity] = "HIGH") {
                    aAssets + cReachId
                }
                if oReachNode[:type] = "SINK" and isExternalOrExecSink(oReachNode) {
                    aSinks + cReachId
                }
            }

            if len(aAssets) > 0 and len(aSinks) > 0 {
                aTrifectas + [
                    :component = cCompId,
                    :assets    = aAssets,
                    :sinks     = aSinks
                ]
            }
        }
        return aTrifectas
    }

    /*
    * Function: blastRadius
    * Description: BFS from cNodeId returning all reachable ASSET/SINK node IDs.
    */
    func blastRadius(cNodeId) {
        aVisited = [cNodeId]
        aQueue   = [cNodeId]
        aImpacted = []

        while len(aQueue) > 0 {
            cCurr = aQueue[1]
            del(aQueue, 1)

            for oEdge in aEdges {
                if oEdge[:from] = cCurr {
                    cNext = oEdge[:to]
                    if not listContains(aVisited, cNext) {
                        aVisited + cNext
                        aQueue + cNext
                        oNext = getNode(cNext)
                        if oNext != NULL {
                            if oNext[:type] = "ASSET" or oNext[:type] = "SINK" {
                                aImpacted + cNext
                            }
                        }
                    }
                }
            }
        }
        return aImpacted
    }

    /*
    * Function: simulateWhatIf
    * Description: Temporarily tests adding an edge (and unseen endpoint nodes)
    *              without mutating the graph and returns new_trifecta_count,
    *              new_exposed_count, after_trifecta, after_exposed.
    */
    func simulateWhatIf(cFrom, cTo, cRelation, aGates = []) {
        nBeforeTri = len(checkLethalTrifecta())
        nBeforeExp = len(findExposedPaths(6))

        nSavedNodes = len(aNodes)
        nSavedEdges = len(aEdges)

        if getNode(cFrom) = NULL {
            addNode(cFrom, inferWhatIfType(cFrom, "SOURCE"), 0, "LOW", "Temporary What-If source")
        }
        if getNode(cTo) = NULL {
            addNode(cTo, inferWhatIfType(cTo, "SINK"), 3, "HIGH", "Temporary What-If target " + cRelation)
        }

        addEdge(cFrom, cTo, cRelation, aGates, "WHAT_IF")

        nAfterTri = len(checkLethalTrifecta())
        nAfterExp = len(findExposedPaths(6))

        # Rollback temporary edge and any temporary nodes
        while len(aEdges) > nSavedEdges {
            del(aEdges, len(aEdges))
        }
        while len(aNodes) > nSavedNodes {
            del(aNodes, len(aNodes))
        }

        return [
            :new_trifecta_count = nAfterTri - nBeforeTri,
            :new_exposed_count  = nAfterExp - nBeforeExp,
            :after_trifecta     = nAfterTri,
            :after_exposed      = nAfterExp
        ]
    }

    /*
    * Function: summarizeForLLM
    * Description: Compact < 40 token summary string for a target node.
    */
    func summarizeForLLM(cTargetNodeId) {
        oNode = getNode(cTargetNodeId)
        if oNode = NULL {
            return f"NODE:{cTargetNodeId}|UNKNOWN"
        }
        aOut = []
        aGateList = []
        for oEdge in aEdges {
            if oEdge[:from] = cTargetNodeId {
                aOut + oEdge[:to]
                if len(oEdge[:gates]) = 0 {
                    aGateList + "NONE"
                else
                    aGateList + oEdge[:gates][1]
                }
            }
        }
        cOutStr  = joinStr(aOut, ",")
        if cOutStr = "" { cOutStr = "NONE" }
        cGateStr = joinStr(aGateList, ",")
        if cGateStr = "" { cGateStr = "NONE" }
        return f"NODE:{cTargetNodeId}|T:{oNode[:type]}|Z{oNode[:zone]}|S:{oNode[:sensitivity]}|OUT:{cOutStr}|G:{cGateStr}"
    }

    /*
    * Function: applyGateToTarget
    * Description: Applies a strong security gate to all incoming/outgoing edges
    *              connected to cTargetNode (or a specific cFrom->cTo edge).
    */
    func applyGateToTarget(cTargetSpec, cGateName) {
        nUpdated = 0
        if substr(cTargetSpec, ",") > 0 {
            aList = split(cTargetSpec, ",")
            for cSub in aList {
                cClean = trim(cSub)
                if len(cClean) > 0 {
                    nUpdated += applyGateToTarget(cClean, cGateName)
                }
            }
            return nUpdated
        }
        if substr(cTargetSpec, "->") > 0 {
            aParts = split(cTargetSpec, "->")
            if len(aParts) >= 2 {
                cFrom = trim(aParts[1])
                cTo   = trim(aParts[2])
                for i = 1 to len(aEdges) {
                    if aEdges[i][:from] = cFrom and aEdges[i][:to] = cTo {
                        aEdges[i][:gates] = [cGateName]
                        nUpdated++
                    }
                }
            }
            return nUpdated
        }

        for i = 1 to len(aEdges) {
            if (aEdges[i][:to] = cTargetSpec or aEdges[i][:from] = cTargetSpec) and isWeakGate(aEdges[i][:gates]) {
                aEdges[i][:gates] = [cGateName]
                nUpdated++
            }
        }
        return nUpdated
    }

    func removeGateFromEdges(cGateName) {
        cUp = upper(trim(cGateName))
        nRemoved = 0
        for i = 1 to len(aEdges) {
            if islist(aEdges[i][:gates]) {
                for cG in aEdges[i][:gates] {
                    if upper(trim("" + cG)) = cUp {
                        aEdges[i][:gates] = ["NONE"]
                        nRemoved++
                        exit
                    }
                }
            }
        }
        return nRemoved
    }

    /*
    * Function: getShadowEdges
    * Description: Returns all edges with origin RUNTIME_SHADOW.
    */
    func getShadowEdges() {
        aRes = []
        for oEdge in aEdges {
            if oEdge[:origin] = "RUNTIME_SHADOW" {
                aRes + oEdge
            }
        }
        return aRes
    }

    private

    func findNodeIndex(cId) {
        for i = 1 to len(aNodes) {
            if aNodes[i][:id] = cId {
                return i
            }
        }
        return 0
    }

    func listContains(aList, cVal) {
        for item in aList {
            if item = cVal { return true }
        }
        return false
    }

    func cloneList(aList) {
        aNew = []
        for item in aList {
            aNew + item
        }
        return aNew
    }

    func joinStr(aList, cSep) {
        cOut = ""
        for i = 1 to len(aList) {
            if i > 1 { cOut += cSep }
            cOut += aList[i]
        }
        return cOut
    }

    func canReachWeak(cStart, cTarget) {
        aReach = bfsWeakReachable(cStart)
        return listContains(aReach, cTarget)
    }

    func bfsWeakReachable(cStart) {
        aVisited = [cStart]
        aQueue   = [cStart]
        while len(aQueue) > 0 {
            cCurr = aQueue[1]
            del(aQueue, 1)
            for oEdge in aEdges {
                if oEdge[:from] = cCurr and isWeakGate(oEdge[:gates]) {
                    cNext = oEdge[:to]
                    if not listContains(aVisited, cNext) {
                        aVisited + cNext
                        aQueue + cNext
                    }
                }
            }
        }
        return aVisited
    }

    func isExternalOrExecSink(oNode) {
        cUpId     = upper(oNode[:id])
        cUpIntent = upper(oNode[:intent])
        aKeywords = ["NET_OUT", "EXEC", "SHELL", "EXTERNAL", "EGRESS", "HTTP_OUT", "COMMAND"]
        for cKw in aKeywords {
            if substr(cUpId, cKw) > 0 or substr(cUpIntent, cKw) > 0 {
                return true
            }
        }
        for oEdge in aEdges {
            if oEdge[:to] = oNode[:id] {
                cUpRel = upper(oEdge[:relation])
                for cKw in aKeywords {
                    if substr(cUpRel, cKw) > 0 { return true }
                }
            }
        }
        return oNode[:zone] >= 3
    }

    func inferWhatIfType(cNodeId, cDefaultType) {
        cLow = lower(cNodeId)
        if substr(cLow, "db") > 0 or substr(cLow, "vault") > 0 or
           substr(cLow, "secret") > 0 or substr(cLow, "meta") > 0 {
            return "ASSET"
        }
        if substr(cLow, "net") > 0 or substr(cLow, "egress") > 0 or
           substr(cLow, "exec") > 0 or substr(cLow, "shell") > 0 or
           substr(cLow, "sink") > 0 {
            return "SINK"
        }
        if substr(cLow, "api") > 0 or substr(cLow, "src") > 0 or substr(cLow, "public") > 0 {
            return "SOURCE"
        }
        return cDefaultType
    }
}
