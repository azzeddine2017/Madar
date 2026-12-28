/*
* Module: core/aegis_persistence.ring
* Description: Persistence layer for MadarAegis. Saves and restores [M1]
*              runtime/gated edges, [M2] EpisodicMemory (Hard Negatives +
*              tactics, with optional MadarVectorDB), [M3] EWMA baselines, and
*              [M6] applied gates to JSON state on disk.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"
load "simplejson.ring"

class AegisPersistence {

    cStatePath = "data/aegis_state.json"

    func init(cPath = "data/aegis_state.json") {
        cStatePath = cPath
    }

    /*
    * Function: saveState
    * Description: Persists M1 edges, M2 episodes, M3 baselines, and M6 applied gates.
    */
    func saveState(oM1, oM2, oM3, oM6 = NULL, bObserveOnly = false) {
        ensureParentDir(cStatePath)

        # Build JSON manually for deterministic, clean serialization
        cJson = "{" + nl

        # 1. M1 Edges
        cJson += '  "m1_edges": ['
        for i = 1 to len(oM1.aEdges) {
            oE = oM1.aEdges[i]
            if i > 1 { cJson += "," }
            cJson += '{"from":"' + escJson(oE[:from]) + '","to":"' + escJson(oE[:to]) + '","relation":"' + escJson(oE[:relation]) + '","origin":"' + escJson(oE[:origin]) + '","gates":' + strListToJson(oE[:gates]) + '}'
        }
        cJson += "]," + nl

        # 2. M2 Episodes
        cJson += '  "m2_episodes": ['
        if oM2 != NULL and oM2.oMemory != NULL {
            aEps = oM2.oMemory.aEpisodes
            for i = 1 to len(aEps) {
                oEp = aEps[i]
                if i > 1 { cJson += "," }
                cHN = "false"
                if oEp[:is_hard_negative] { cHN = "true" }
                cJson += '{"primitive_chain":' + strListToJson(oEp[:primitive_chain]) + ',"evasion_wrapper":"' + escJson(oEp[:evasion_wrapper]) + '","intent":"' + escJson(oEp[:intent]) + '","is_hard_negative":' + cHN + ',"sample":"' + escJson(oEp[:sample]) + '"}'
            }
        }
        cJson += "]," + nl

        # 3. M3 Baselines
        cJson += '  "m3_baselines": ['
        if oM3 != NULL {
            for i = 1 to len(oM3.aBaselines) {
                aB = oM3.aBaselines[i]
                oB = aB[2]
                if i > 1 { cJson += "," }
                cJson += '{"endpoint":"' + escJson(aB[1]) + '","mean_len":' + oB[:mean_len] + ',"mean_entropy":' + oB[:mean_entropy] + ',"mean_latency_ms":' + oB[:mean_latency_ms] + ',"error_rate":' + oB[:error_rate] + ',"sample_count":' + oB[:sample_count] + '}'
            }
        }
        cJson += "]," + nl

        # 4. M6 Applied Gates
        cJson += '  "applied_gates": ['
        if oM6 != NULL {
            for i = 1 to len(oM6.aAppliedGates) {
                oG = oM6.aAppliedGates[i]
                if i > 1 { cJson += "," }
                cJson += '{"target":"' + escJson(oG[:target]) + '","gate":"' + escJson(oG[:gate]) + '"}'
            }
        }
        cObsStr = "false"
        if bObserveOnly { cObsStr = "true" }
        cJson += "]," + nl + '  "observe_only": ' + cObsStr + nl + "}" + nl

        cTmpPath = cStatePath + ".tmp"
        write(cTmpPath, cJson)
        if fexists(cStatePath) {
            remove(cStatePath)
        }
        rename(cTmpPath, cStatePath)

        if oM2 != NULL and oM2.oMemory != NULL and oM2.oMemory.bHasVectorDB {
            try { oM2.oMemory.oVectorDB.saveDB("data/aegis_episodic_kb") catch }
        }
        return true
    }

    /*
    * Function: loadState
    * Description: Restores persisted M1, M2, M3, and M6 state from disk.
    */
    func loadState(oM1, oM2, oM3, oM6 = NULL) {
        if not fexists(cStatePath) {
            return [:loaded = false, :episodes = 0, :baselines = 0, :edges = 0, :gates = 0]
        }
        cRaw = read(cStatePath)
        aData = []
        try {
            aData = json_decode(cRaw)
        catch
            return [:loaded = false, :episodes = 0, :baselines = 0, :edges = 0, :gates = 0]
        }
        if not islist(aData) {
            return [:loaded = false, :episodes = 0, :baselines = 0, :edges = 0, :gates = 0]
        }

        nEdges = 0
        nEps   = 0
        nBases = 0
        nGates = 0

        # 1. Restore M1 edges (update gates or add RUNTIME_SHADOW edges)
        aSavedEdges = getFieldList(aData, "m1_edges")
        for oSE in aSavedEdges {
            cFrom = getFieldStr(oSE, "from", "")
            cTo   = getFieldStr(oSE, "to", "")
            cRel  = getFieldStr(oSE, "relation", "")
            cOrig = getFieldStr(oSE, "origin", "STATIC")
            aGts  = getFieldList(oSE, "gates")
            if len(cFrom) > 0 and len(cTo) > 0 {
                bFound = false
                for i = 1 to len(oM1.aEdges) {
                    if oM1.aEdges[i][:from] = cFrom and oM1.aEdges[i][:to] = cTo {
                        oM1.aEdges[i][:gates] = aGts
                        bFound = true
                        exit
                    }
                }
                if not bFound {
                    oM1.addEdge(cFrom, cTo, cRel, aGts, cOrig)
                }
                nEdges++
            }
        }

        # 2. Restore M2 Episodes
        aSavedEps = getFieldList(aData, "m2_episodes")
        if oM2 != NULL and oM2.oMemory != NULL {
            for oEp in aSavedEps {
                aChain = getFieldList(oEp, "primitive_chain")
                cWrap  = getFieldStr(oEp, "evasion_wrapper", "NONE")
                cInt   = getFieldStr(oEp, "intent", "")
                bHN    = getFieldBool(oEp, "is_hard_negative", false)
                cSamp  = getFieldStr(oEp, "sample", "")
                oM2.oMemory.storeEpisode(aChain, cWrap, cInt, bHN, cSamp, 0.90, false, true)
                nEps++
            }
        }

        # 3. Restore M3 Baselines
        aSavedBases = getFieldList(aData, "m3_baselines")
        if oM3 != NULL {
            for oB in aSavedBases {
                cEp = getFieldStr(oB, "endpoint", "")
                if len(cEp) > 0 {
                    oRestored = [
                        :mean_len        = getFieldNum(oB, "mean_len", 0.0),
                        :mean_entropy    = getFieldNum(oB, "mean_entropy", 0.0),
                        :mean_latency_ms = getFieldNum(oB, "mean_latency_ms", 0.0),
                        :error_rate      = getFieldNum(oB, "error_rate", 0.0),
                        :sample_count    = getFieldNum(oB, "sample_count", 1)
                    ]
                    bUpdated = false
                    for i = 1 to len(oM3.aBaselines) {
                        if oM3.aBaselines[i][1] = cEp {
                            oM3.aBaselines[i][2] = oRestored
                            bUpdated = true
                            exit
                        }
                    }
                    if not bUpdated {
                        oM3.aBaselines + [cEp, oRestored]
                    }
                    nBases++
                }
            }
        }

        # 4. Restore M6 Applied Gates
        aSavedGates = getFieldList(aData, "applied_gates")
        if oM6 != NULL {
            for oG in aSavedGates {
                cTgt = getFieldStr(oG, "target", "")
                cGt  = getFieldStr(oG, "gate", "")
                if len(cTgt) > 0 and len(cGt) > 0 {
                    oM6.recordAppliedGate(cTgt, cGt)
                    nGates++
                }
            }
        }

        bObs = getFieldBool(aData, "observe_only", false)
        return [
            :loaded       = true,
            :observe_only = bObs,
            :edges        = nEdges,
            :episodes     = nEps,
            :baselines    = nBases,
            :gates        = nGates
        ]
    }

    private

    func ensureParentDir(cFilePath) {
        nSlash = 0
        for i = len(cFilePath) to 1 step -1 {
            if cFilePath[i] = "/" or cFilePath[i] = "\" {
                nSlash = i
                exit
            }
        }
        if nSlash > 1 {
            cDir = left(cFilePath, nSlash - 1)
            if iswindows() {
                cWinDir = substr(cDir, "/", "\")
                try { system('if not exist "' + cWinDir + '" mkdir "' + cWinDir + '" >nul 2>nul') catch }
            else
                try { system('mkdir -p "' + cDir + '" >/dev/null 2>&1') catch }
            }
        }
    }

    func escJson(cStr) {
        if not isstring(cStr) { return "" }
        cOut = substr(cStr, "\", "\\")
        cOut = substr(cOut, '"', '\"')
        cOut = substr(cOut, nl, "\n")
        cOut = substr(cOut, char(13), "")
        return cOut
    }

    func strListToJson(aList) {
        if not islist(aList) { return "[]" }
        cOut = "["
        for i = 1 to len(aList) {
            if i > 1 { cOut += "," }
            cOut += '"' + escJson("" + aList[i]) + '"'
        }
        cOut += "]"
        return cOut
    }

    func getFieldStr(aMap, cKey, cDef) {
        if not islist(aMap) { return cDef }
        for item in aMap {
            if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
                return "" + item[2]
            }
        }
        return cDef
    }

    func getFieldNum(aMap, cKey, nDef) {
        if not islist(aMap) { return nDef }
        for item in aMap {
            if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
                return 0.0 + item[2]
            }
        }
        return nDef
    }

    func getFieldBool(aMap, cKey, bDef) {
        if not islist(aMap) { return bDef }
        for item in aMap {
            if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
                return item[2] = true or item[2] = 1 or item[2] = "__JSON_TRUE__" or lower("" + item[2]) = "true"
            }
        }
        return bDef
    }

    func getFieldList(aMap, cKey) {
        if not islist(aMap) { return [] }
        for item in aMap {
            if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
                if islist(item[2]) { return item[2] }
            }
        }
        return []
    }
}
