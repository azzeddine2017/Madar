/*
* Module: core/m1_autodiscover.ring
* Description: [M1] TopologyAutoDiscover - Discovers real system topology from
*              aegis_topology.json and runtime environment (sensitive file paths
*              by name only, never reading secret values), and tracks live
*              RUNTIME_SHADOW drift.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"
load "simplejson.ring"

class TopologyAutoDiscover {

    func init() {
    }

    /*
    * Function: discover
    * Description: Populates SystemSelfModel from aegis_topology.json (if present)
    *              and safe runtime environment inspection.
    */
    func discover(oM1, cTopoPath = "aegis_topology.json", cScanDir = ".") {
        nLoadedNodes = 0
        nLoadedEdges = 0

        # 1. Load explicit topology descriptor if available
        if len(cTopoPath) > 0 and fexists(cTopoPath) {
            cRaw = read(cTopoPath)
            try {
                aTopo = json_decode(cRaw)
                if islist(aTopo) {
                    aNodes = getFieldList(aTopo, "nodes")
                    for oN in aNodes {
                        cId   = getFieldStr(oN, "id", "")
                        cType = getFieldStr(oN, "type", "COMPONENT")
                        nZone = getFieldNum(oN, "zone", 1)
                        cSens = getFieldStr(oN, "sensitivity", "LOW")
                        cInt  = getFieldStr(oN, "intent", "")
                        if len(cId) > 0 {
                            oM1.addNode(cId, cType, nZone, cSens, cInt)
                            nLoadedNodes++
                        }
                    }
                    aEdges = getFieldList(aTopo, "edges")
                    for oE in aEdges {
                        cFrom  = getFieldStr(oE, "from", "")
                        cTo    = getFieldStr(oE, "to", "")
                        cRel   = getFieldStr(oE, "relation", "FLOW")
                        aGates = getFieldList(oE, "gates")
                        if len(cFrom) > 0 and len(cTo) > 0 {
                            oM1.addEdge(cFrom, cTo, cRel, aGates, "STATIC")
                            nLoadedEdges++
                        }
                    }
                }
            catch
            }
        }

        # 2. Ensure core ingress & egress anchors exist
        if oM1.getNode("public_api") = NULL {
            oM1.addNode("public_api", "SOURCE", 0, "LOW", "External HTTP ingress")
            nLoadedNodes++
        }
        if oM1.getNode("net_out") = NULL {
            oM1.addNode("net_out", "SINK", 3, "HIGH", "External egress NET_OUT")
            nLoadedNodes++
        }

        # 3. Safe filesystem presence scan (file names only, NEVER read secret contents)
        aSensitivePaths = [
            [".env", "env_secrets", "CRITICAL", "Environment variables file"],
            [".ssh", "ssh_keys", "CRITICAL", "SSH key directory"],
            ["config/secrets.json", "config_secrets", "CRITICAL", "App secrets file"],
            ["data/aegis_state.json", "aegis_state_store", "MEDIUM", "Persistent guardian state"]
        ]
        for aSpec in aSensitivePaths {
            cFull = cScanDir + "/" + aSpec[1]
            if fexists(cFull) or fexists(aSpec[1]) {
                if oM1.getNode(aSpec[2]) = NULL {
                    oM1.addNode(aSpec[2], "ASSET", 3, aSpec[3], aSpec[4])
                    nLoadedNodes++
                }
            }
        }

        return [
            :nodes_discovered = nLoadedNodes,
            :edges_discovered = nLoadedEdges
        ]
    }

    /*
    * Function: observeRuntimeTraffic
    * Description: Records live observed source -> target traffic into M1 so
    *              undocumented edges are flagged as RUNTIME_SHADOW.
    */
    func observeRuntimeTraffic(oM1, cFrom, cTo, cRelation = "RUNTIME_HTTP") {
        if oM1.getNode(cFrom) = NULL {
            oM1.addNode(cFrom, "SOURCE", 0, "LOW", "Runtime-observed source")
        }
        if oM1.getNode(cTo) = NULL {
            oM1.addNode(cTo, "COMPONENT", 1, "MEDIUM", "Runtime-observed endpoint")
        }
        return oM1.recordRuntimeEdge(cFrom, cTo, cRelation)
    }

    private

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
                return 0 + item[2]
            }
        }
        return nDef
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
