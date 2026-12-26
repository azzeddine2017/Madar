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
load "libcurl.ring"

class TopologyAutoDiscover {

    nAutoDiscoveredCount
    aDiscoveredLogs

    func init() {
        nAutoDiscoveredCount = 0
        aDiscoveredLogs      = []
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
                    for oNode in aNodes {
                        cId   = getFieldStr(oNode, "id", "")
                        cType = getFieldStr(oNode, "type", "COMPONENT")
                        nZone = getFieldNum(oNode, "zone", 1)
                        cSens = getFieldStr(oNode, "sensitivity", "LOW")
                        cInt  = getFieldStr(oNode, "intent", "")
                        if len(cId) > 0 {
                            oM1.addNode(cId, cType, nZone, cSens, cInt)
                            nLoadedNodes++
                        }
                    }
                    aEdges = getFieldList(aTopo, "edges")
                    for oEdge in aEdges {
                        cFrom  = getFieldStr(oEdge, "from", "")
                        cTo    = getFieldStr(oEdge, "to", "")
                        cRel   = getFieldStr(oEdge, "relation", "FLOW")
                        aGates = getFieldList(oEdge, "gates")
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
    * Function: discoverLocalEnvironment
    * Description: Auto-Discovery 2.0 - Probes common local ports, scans safe
    *              MCP/AI config tool names, detects sensitive files & logs by
    *              path only, and activates M2 preconditions.
    */
    func discoverLocalEnvironment(oM1, oM2 = NULL, bProbePorts = true, cScanDir = ".") {
        nNewNodes = 0
        aPreconds = []

        # 1. Active Local Ports Probe (short timeout <= 80ms)
        if bProbePorts {
            aPorts = [
                [3000,  "COMPONENT", 1, "MEDIUM",   "Local web/API service (port 3000)"],
                [5000,  "COMPONENT", 1, "MEDIUM",   "Local Flask/API service (port 5000)"],
                [6379,  "ASSET",     3, "CRITICAL", "Local Redis cache/DB (port 6379)"],
                [8000,  "COMPONENT", 1, "MEDIUM",   "Local HTTP service (port 8000)"],
                [8080,  "COMPONENT", 1, "MEDIUM",   "Local HTTP proxy/app (port 8080)"],
                [8090,  "COMPONENT", 1, "HIGH",     "Local MadarSentinel/API (port 8090)"],
                [11434, "COMPONENT", 2, "HIGH",     "Local Ollama LLM service (port 11434)"]
            ]
            for aP in aPorts {
                nProbePort = aP[1]
                if isLocalPortOpen(nProbePort) {
                    cNodeId = f"svc_port_{nProbePort}"
                    if oM1.getNode(cNodeId) = NULL {
                        oM1.addNode(cNodeId, aP[2], aP[3], aP[4], aP[5])
                        oM1.recordRuntimeEdge("public_api", cNodeId, "AUTO_DISCOVERED_PORT")
                        nNewNodes++
                        nAutoDiscoveredCount++
                    }
                }
            }
        }

        # 2. MCP / AI Config Discovery (tool names only, never reading secrets)
        aMcpFiles = [
            cScanDir + "/mcp_config.json",
            cScanDir + "/claude_desktop_config.json",
            cScanDir + "/../MadarSentinel/mcp/mcp_guard.ring"
        ]
        aToolKeywords = [
            ["exec",       "SINK",      3, "CRITICAL", "MCP exec tool"],
            ["shell",      "SINK",      3, "CRITICAL", "MCP shell tool"],
            ["fetch",      "COMPONENT", 1, "HIGH",     "MCP URL fetch tool"],
            ["filesystem", "ASSET",     3, "HIGH",     "MCP filesystem tool"]
        ]
        for cMcpPath in aMcpFiles {
            if fexists(cMcpPath) {
                cLow = lower(read(cMcpPath))
                for aTK in aToolKeywords {
                    if substr(cLow, aTK[1]) > 0 {
                        cTNode = "mcp_tool_" + aTK[1]
                        if oM1.getNode(cTNode) = NULL {
                            oM1.addNode(cTNode, aTK[2], aTK[3], aTK[4], aTK[5])
                            nNewNodes++
                            nAutoDiscoveredCount++
                        }
                    }
                }
            }
        }

        # 3. Sensitive Files & Local Log Discovery (paths/names only)
        aSens = [
            [".env",                 "env_secrets",       "CRITICAL", "Environment variables file"],
            [".ssh",                 "ssh_keys",          "CRITICAL", "SSH key directory"],
            ["secrets.json",         "root_secrets",      "CRITICAL", "Secrets JSON file"],
            ["config/secrets.json",  "config_secrets",    "CRITICAL", "App secrets file"]
        ]
        for aSpec in aSens {
            if fexists(cScanDir + "/" + aSpec[1]) or fexists(aSpec[1]) {
                if oM1.getNode(aSpec[2]) = NULL {
                    oM1.addNode(aSpec[2], "ASSET", 3, aSpec[3], aSpec[4])
                    nNewNodes++
                    nAutoDiscoveredCount++
                }
            }
        }

        aLogCandidates = ["sample_access.log", "access.log", "data/aegis_watch.log"]
        for cLog in aLogCandidates {
            if fexists(cScanDir + "/" + cLog) or fexists(cLog) {
                addUniqueLog(cLog)
            }
        }

        # 4. Activate M2 primitive preconditions for all discovered nodes
        if oM2 != NULL {
            aPreconds = oM2.matchPreconditions(oM1)
        }

        return [
            :new_nodes     = nNewNodes,
            :total_auto    = nAutoDiscoveredCount,
            :logs_found    = aDiscoveredLogs,
            :preconditions = aPreconds
        ]
    }

    /*
    * Function: isLocalPortOpen
    * Description: Short-timeout (80ms) local TCP connect probe via libcurl.
    */
    func isLocalPortOpen(nPort) {
        return isTargetPortOpen("127.0.0.1", nPort)
    }

    /*
    * Function: isTargetPortOpen
    * Description: Short-timeout (80ms) TCP connect probe against cIp:nPort.
    */
    func isTargetPortOpen(cIp, nPort) {
        pCurl = curl_easy_init()
        if isnull(pCurl) { return false }
        cUrl = f"http://{cIp}:{nPort}/"
        curl_easy_setopt(pCurl, CURLOPT_URL, cUrl)
        curl_easy_setopt(pCurl, CURLOPT_CONNECTTIMEOUT_MS, 80)
        curl_easy_setopt(pCurl, CURLOPT_TIMEOUT_MS, 100)
        curl_easy_setopt(pCurl, CURLOPT_NOBODY, 1)
        nRes = curl_easy_perform(pCurl)
        curl_easy_cleanup(pCurl)
        return (nRes = 0 or nRes = 52 or nRes = 8)
    }

    /*
    * Function: scanTargetIP
    * Description: Probes common service ports on cIp, registers discovered
    *              nodes/edges in M1, updates M2 preconditions, and returns
    *              open ports + new ImmunityTickets.
    */
    func scanTargetIP(cIp, oM1, oM2 = NULL, oM5 = NULL, oM4 = NULL) {
        if not isstring(cIp) or len(trim(cIp)) = 0 { cIp = "127.0.0.1" }
        cIp = trim(cIp)
        cCleanIp = substr(substr(cIp, ".", "_"), ":", "_")

        aPorts = [
            [22,    "SINK",      3, "CRITICAL", "SSH remote shell"],
            [80,    "COMPONENT", 1, "MEDIUM",   "HTTP service"],
            [443,   "COMPONENT", 1, "MEDIUM",   "HTTPS service"],
            [3000,  "COMPONENT", 1, "HIGH",     "Web/API app port 3000"],
            [5000,  "COMPONENT", 1, "HIGH",     "Flask/API app port 5000"],
            [6379,  "ASSET",     3, "CRITICAL", "Redis cache/DB"],
            [8000,  "COMPONENT", 1, "MEDIUM",   "HTTP app port 8000"],
            [8080,  "COMPONENT", 1, "MEDIUM",   "HTTP proxy/app port 8080"],
            [8090,  "COMPONENT", 1, "HIGH",     "MadarSentinel/API port 8090"],
            [8095,  "COMPONENT", 1, "MEDIUM",   "MadarAegis Cockpit port 8095"],
            [11434, "COMPONENT", 2, "HIGH",     "Ollama LLM API port 11434"]
        ]

        aOpenPorts = []
        nAdded     = 0
        for aP in aPorts {
            nScanPort = aP[1]
            if isTargetPortOpen(cIp, nScanPort) {
                aOpenPorts + nScanPort
                cNodeId = f"svc_{cCleanIp}_{nScanPort}"
                if oM1.getNode(cNodeId) = NULL {
                    oM1.addNode(cNodeId, aP[2], aP[3], aP[4], f"{aP[5]} on {cIp}:{nScanPort}")
                    oM1.recordRuntimeEdge("public_api", cNodeId, "SCAN_DISCOVERED_PORT")
                    nAdded++
                    nAutoDiscoveredCount++
                }
            }
        }

        if oM2 != NULL {
            oM2.matchPreconditions(oM1)
        }
        aTickets = []
        if oM5 != NULL and oM4 != NULL {
            aTickets = oM5.runSelfAudit(oM1, oM2, oM4)
        }

        return [
            :ip          = cIp,
            :open_ports  = aOpenPorts,
            :nodes_added = nAdded,
            :tickets     = aTickets
        ]
    }

    /*
    * Function: observeRuntimeTraffic
    * Description: Records live observed source -> target traffic into M1 so
    *              undocumented edges are flagged as RUNTIME_SHADOW.
    */
    func observeRuntimeTraffic(oM1, cFrom, cTo, cRelation = "RUNTIME_HTTP") {
        cCleanFrom = sanitizeNodePath(cFrom)
        cCleanTo   = sanitizeNodePath(cTo)
        if len(cCleanTo) = 0 { cCleanTo = "public_api" }
        if oM1.getNode(cCleanFrom) = NULL {
            oM1.addNode(cCleanFrom, "SOURCE", 0, "LOW", "Runtime-observed source")
        }
        if oM1.getNode(cCleanTo) = NULL {
            oM1.addNode(cCleanTo, "COMPONENT", 1, "MEDIUM", "Runtime-observed endpoint")
        }
        return oM1.recordRuntimeEdge(cCleanFrom, cCleanTo, cRelation)
    }

    func sanitizeNodePath(cRaw) {
        cOut = trim("" + cRaw)
        nQ = substr(cOut, "?")
        if nQ > 0 { cOut = left(cOut, nQ - 1) }
        cOut = substr(cOut, '"', "")
        cOut = substr(cOut, "'", "")
        return trim(cOut)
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

    func addUniqueLog(cLog) {
        for cExisting in aDiscoveredLogs {
            if cExisting = cLog { return }
        }
        aDiscoveredLogs + cLog
    }
}
