/*
* Project: MadarOpt - Enterprise DIOS REST API Server
* File: api/server.ring
* Description: Multi-threaded C++ (cpp-httplib) HTTP/JSON microservice exposing
* all MadarOpt decision intelligence engines:
*   GET  /api/health
*   POST /api/optimize/cutting-1d
*   POST /api/optimize/cutting-2d
*   POST /api/optimize/transport
*   POST /api/optimize/schedule
*   POST /api/optimize/model
* Usage:
*   cd libraries/madar_opt
*   ring api/server.ring [--port 8080]
*/

load "httplib.ring"
load "jsonlib.ring"
load "madar_opt.ring"

oServer = NULL
nPort   = 8080

func main() {
    decimals(4)
    aArgs = sysargv
    nArgCount = len(aArgs)
    for nI = 1 to nArgCount {
        if aArgs[nI] = "--port" and nI < nArgCount {
            nPort = 0 + aArgs[nI + 1]
            if nPort <= 0 { nPort = 8080 }
        }
    }

    oServer = new Server

    oServer.route(:Get,  "/",                        :handleDashboard)
    oServer.route(:Get,  "/api/health",              :handleHealth)
    oServer.route(:Post, "/api/optimize/cutting-1d", :handleCutting1D)
    oServer.route(:Post, "/api/optimize/cutting-2d", :handleCutting2D)
    oServer.route(:Post, "/api/optimize/transport",  :handleTransport)
    oServer.route(:Post, "/api/optimize/schedule",   :handleSchedule)
    oServer.route(:Post, "/api/optimize/model",      :handleGeneralModel)

    ? "===================================================================="
    ? "  MadarOpt Enterprise DIOS REST API Server"
    ? f"  Version: {madaropt_version()} | Engine: RingTensor + Two-Phase Simplex"
    ? f"  Listening on: http://0.0.0.0:{nPort}"
    ? "  Endpoints:"
    ? "    GET  /                          (Interactive Web Dashboard)"
    ? "    GET  /api/health"
    ? "    POST /api/optimize/cutting-1d"
    ? "    POST /api/optimize/cutting-2d"
    ? "    POST /api/optimize/transport"
    ? "    POST /api/optimize/schedule"
    ? "    POST /api/optimize/model"
    ? "===================================================================="

    oServer.listen("0.0.0.0", nPort)
}

# -------------------------------------------------------------------
# Endpoint: GET / (Zero-Node Interactive Web Dashboard)
# -------------------------------------------------------------------
func handleDashboard() {
    cDashPath = "api/dashboard.html"
    if !fexists(cDashPath) and fexists("../api/dashboard.html") {
        cDashPath = "../api/dashboard.html"
    }
    if fexists(cDashPath) {
        cHTML = read(cDashPath)
        oServer.response().setStatus(200)
        oServer.setContent(cHTML, "text/html; charset=utf-8")
    else
        sendError("Dashboard HTML not found", 404)
    }
}

# -------------------------------------------------------------------
# Endpoint: GET /api/health
# -------------------------------------------------------------------
func handleHealth() {
    aResp = [
        :status   = "ok",
        :service  = "MadarOpt DIOS API",
        :version  = madaropt_version(),
        :modules  = ["cutting_1d", "cutting_2d", "transportation", "scheduling", "general_milp"],
        :accel    = "RingTensor In-Core SIMD/GEMM"
    ]
    sendJSON(aResp, 200)
}

# -------------------------------------------------------------------
# Endpoint: POST /api/optimize/cutting-1d
# Expected JSON: {"stock_length": 6000, "kerf": 4, "method": "BFD", "demands": [1200, 1500, ...]}
# -------------------------------------------------------------------
func handleCutting1D() {
    try {
        aReq = parseBodyJSON()
        if len(aReq) = 0 {
            sendError("Invalid or empty JSON request body", 400)
            return
        }

        nStock  = 0.0 + jsonGet(aReq, "stock_length", 6000.0)
        nKerf   = 0.0 + jsonGet(aReq, "kerf", 4.0)
        cMethod = upper("" + jsonGet(aReq, "method", "BFD"))
        aDemandsRaw = jsonGet(aReq, "demands", [])

        if !isList(aDemandsRaw) or len(aDemandsRaw) = 0 {
            sendError("Missing or empty 'demands' array", 400)
            return
        }

        aDemands = []
        for x in aDemandsRaw {
            aDemands + (0.0 + x)
        }

        nStart = nanotime()
        aSol = madaropt_solve_cutting_stock(nStock, aDemands, nKerf, cMethod)
        nMs = ((nanotime() - nStart) / 1000.0) / 1000.0

        aSol[:latency_ms] = nMs
        aSol[:status]     = "OPTIMAL"
        sendJSON(aSol, 200)
    catch
        sendError("Cutting 1D failed: " + cCatchError, 500)
    }
}

# -------------------------------------------------------------------
# Endpoint: POST /api/optimize/cutting-2d
# Expected JSON:
# {
#   "sheet_width": 2440, "sheet_height": 1220, "kerf": 4, "allow_rotation": true,
#   "pieces": [{"id": "P1", "w": 1200, "h": 600, "qty": 4, "can_rotate": true}]
# }
# -------------------------------------------------------------------
func handleCutting2D() {
    try {
        aReq = parseBodyJSON()
        if len(aReq) = 0 {
            sendError("Invalid or empty JSON request body", 400)
            return
        }

        nSheetW = 0.0 + jsonGet(aReq, "sheet_width", 2440.0)
        nSheetH = 0.0 + jsonGet(aReq, "sheet_height", 1220.0)
        nKerf   = 0.0 + jsonGet(aReq, "kerf", 4.0)
        bRotate = jsonGetBool(aReq, "allow_rotation", true)
        aRawPieces = jsonGet(aReq, "pieces", [])

        if !isList(aRawPieces) or len(aRawPieces) = 0 {
            sendError("Missing or empty 'pieces' array", 400)
            return
        }

        aPieces = []
        for pObj in aRawPieces {
            cID  = "" + jsonGet(pObj, "id", "P")
            nW   = 0.0 + jsonGet(pObj, "w", 0.0)
            nH   = 0.0 + jsonGet(pObj, "h", 0.0)
            nQty = 0 + jsonGet(pObj, "qty", 1)
            bPRot = jsonGetBool(pObj, "can_rotate", bRotate)
            if nW > 0 and nH > 0 and nQty > 0 {
                aPieces + [:id = cID, :w = nW, :h = nH, :qty = nQty, :can_rotate = bPRot]
            }
        }

        if len(aPieces) = 0 {
            sendError("No valid pieces with positive dimensions", 400)
            return
        }

        nStart = nanotime()
        aSol = madaropt_solve_cutting_stock_2d(nSheetW, nSheetH, aPieces, nKerf, bRotate)
        nMs = ((nanotime() - nStart) / 1000.0) / 1000.0

        aSol[:latency_ms] = nMs
        aSol[:status]     = "OPTIMAL"
        sendJSON(aSol, 200)
    catch
        sendError("Cutting 2D failed: " + cCatchError, 500)
    }
}

# -------------------------------------------------------------------
# Endpoint: POST /api/optimize/transport
# Expected JSON:
# {
#   "sources": [{"id": "WH1", "supply": 300}, ...],
#   "destinations": [{"id": "DC1", "demand": 250}, ...],
#   "cost_matrix": [[3, 1, ...], ...],
#   "capacity_matrix": [[...]] (optional)
# }
# -------------------------------------------------------------------
func handleTransport() {
    try {
        aReq = parseBodyJSON()
        if len(aReq) = 0 {
            sendError("Invalid or empty JSON request body", 400)
            return
        }

        aRawSrc = jsonGet(aReq, "sources", [])
        aRawDst = jsonGet(aReq, "destinations", [])
        aCosts  = jsonGet(aReq, "cost_matrix", [])
        aCaps   = jsonGet(aReq, "capacity_matrix", [])

        aSources = []
        for sObj in aRawSrc {
            aSources + [
                :id     = "" + jsonGet(sObj, "id", "S"),
                :supply = 0.0 + jsonGet(sObj, "supply", 0.0)
            ]
        }

        aDestinations = []
        for dObj in aRawDst {
            aDestinations + [
                :id     = "" + jsonGet(dObj, "id", "D"),
                :demand = 0.0 + jsonGet(dObj, "demand", 0.0)
            ]
        }

        if len(aSources) = 0 or len(aDestinations) = 0 or len(aCosts) != len(aSources) {
            sendError("Invalid sources, destinations, or cost_matrix dimensions", 400)
            return
        }

        oNet = new TransportationNetwork(aSources, aDestinations, aCosts)
        if isList(aCaps) and len(aCaps) = len(aSources) {
            oNet.setRouteCapacities(aCaps)
        }

        aSol = oNet.solve(false)
        if aSol[:status] != OPT_OPTIMAL {
            sendJSON([:status = statusName(aSol[:status]), :message = aSol[:message]], 422)
            return
        }

        aSol[:status] = "OPTIMAL"
        sendJSON(aSol, 200)
    catch
        sendError("Transport optimization failed: " + cCatchError, 500)
    }
}

# -------------------------------------------------------------------
# Endpoint: POST /api/optimize/schedule
# Expected JSON:
# {
#   "horizon_slots": 8, "capacity_per_slot": 2,
#   "jobs": [{"id": "J1", "duration": 2, "priority": 10, "resource_req": 1, "deadline": 6, "depends_on": []}]
# }
# -------------------------------------------------------------------
func handleSchedule() {
    try {
        aReq = parseBodyJSON()
        if len(aReq) = 0 {
            sendError("Invalid or empty JSON request body", 400)
            return
        }

        nHorizon  = 0 + jsonGet(aReq, "horizon_slots", 10)
        nCapacity = 0 + jsonGet(aReq, "capacity_per_slot", 1)
        aRawJobs  = jsonGet(aReq, "jobs", [])

        if !isList(aRawJobs) or len(aRawJobs) = 0 {
            sendError("Missing or empty 'jobs' array", 400)
            return
        }

        aJobs = []
        for jObj in aRawJobs {
            aDeps = jsonGet(jObj, "depends_on", [])
            if !isList(aDeps) { aDeps = [] }
            aJobs + [
                :id           = "" + jsonGet(jObj, "id", "JOB"),
                :duration     = 0 + jsonGet(jObj, "duration", 1),
                :priority     = 0.0 + jsonGet(jObj, "priority", 1.0),
                :resource_req = 0.0 + jsonGet(jObj, "resource_req", 1.0),
                :deadline     = 0 + jsonGet(jObj, "deadline", 0),
                :depends_on   = aDeps
            ]
        }

        aSol = madaropt_solve_scheduling(aJobs, nHorizon, nCapacity)
        if aSol[:status] != OPT_OPTIMAL {
            sendJSON([:status = statusName(aSol[:status]), :message = aSol[:message]], 422)
            return
        }

        aSol[:status] = "OPTIMAL"
        sendJSON(aSol, 200)
    catch
        sendError("Scheduling failed: " + cCatchError, 500)
    }
}

# -------------------------------------------------------------------
# Endpoint: POST /api/optimize/model (Generalized LP/MILP Solver)
# Expected JSON:
# {
#   "name": "ProductMix",
#   "sense": "MAXIMIZE", // or "MINIMIZE"
#   "variables": [{"name": "x1", "type": "CONTINUOUS", "lb": 0, "ub": 100}, ...],
#   "objective": [3.0, 5.0],
#   "constraints": [{"coeffs": [1.0, 0.0], "sense": "<=", "rhs": 4.0, "name": "c1"}, ...]
# }
# -------------------------------------------------------------------
func handleGeneralModel() {
    try {
        aReq = parseBodyJSON()
        if len(aReq) = 0 {
            sendError("Invalid or empty JSON request body", 400)
            return
        }

        cName  = "" + jsonGet(aReq, "name", "API_Model")
        cSense = upper("" + jsonGet(aReq, "sense", "MINIMIZE"))
        aVars  = jsonGet(aReq, "variables", [])
        aObj   = jsonGet(aReq, "objective", [])
        aCons  = jsonGet(aReq, "constraints", [])

        if !isList(aVars) or len(aVars) = 0 or !isList(aCons) or len(aCons) = 0 {
            sendError("Model requires non-empty 'variables' and 'constraints' arrays", 400)
            return
        }

        oModel = new OptModel(cName)
        for vObj in aVars {
            cVName = "" + jsonGet(vObj, "name", "x")
            cVType = upper("" + jsonGet(vObj, "type", "CONTINUOUS"))
            nLB = 0.0 + jsonGet(vObj, "lb", 0.0)
            nUB = 0.0 + jsonGet(vObj, "ub", 999999999.0)

            nType = OPT_CONTINUOUS
            if cVType = "INTEGER" {
                nType = OPT_INTEGER
            elseif cVType = "BINARY"
                nType = OPT_BINARY
            }
            oModel.addVariable(cVName, nType, nLB, nUB)
        }

        nSense = OPT_MINIMIZE
        if cSense = "MAXIMIZE" or cSense = "MAX" {
            nSense = OPT_MAXIMIZE
        }

        aObjFloats = []
        for cVal in aObj {
            aObjFloats + (0.0 + cVal)
        }
        oModel.setObjective(aObjFloats, nSense)

        for cObj in aCons {
            aCoeffsRaw = jsonGet(cObj, "coeffs", [])
            aCoeffs = []
            for cv in aCoeffsRaw {
                aCoeffs + (0.0 + cv)
            }
            cCSense = "" + jsonGet(cObj, "sense", "<=")
            nRHS    = 0.0 + jsonGet(cObj, "rhs", 0.0)
            cCName  = "" + jsonGet(cObj, "name", "c")
            oModel.addConstraint(aCoeffs, cCSense, nRHS, cCName)
        }

        aRes = oModel.solve()
        if aRes[:status] != OPT_OPTIMAL {
            sendJSON([:status = statusName(aRes[:status]), :message = aRes[:message]], 422)
            return
        }

        aRes[:status] = "OPTIMAL"
        sendJSON(aRes, 200)
    catch
        sendError("General model solve failed: " + cCatchError, 500)
    }
}

# -------------------------------------------------------------------
# HTTP & JSON Utility Helpers
# -------------------------------------------------------------------
func parseBodyJSON() {
    oReq = oServer.request()
    cBody = trim(oReq.body())
    if len(cBody) = 0 {
        return []
    }
    aParsed = json2list(cBody)
    if !isList(aParsed) {
        return []
    }
    return aParsed
}

func jsonGet(aObj, cTargetKey, defaultVal) {
    if !isList(aObj) { return defaultVal }
    cLowTarget = lower(cTargetKey)
    for item in aObj {
        if isList(item) and len(item) = 2 {
            if isString(item[1]) and lower(item[1]) = cLowTarget {
                if item[2] = NULL { return defaultVal }
                return item[2]
            }
        }
    }
    return defaultVal
}

func jsonGetBool(aObj, cTargetKey, bDefault) {
    val = jsonGet(aObj, cTargetKey, NULL)
    if val = NULL { return bDefault }
    if isNumber(val) { return val != 0 }
    if isString(val) {
        cLow = lower(trim(val))
        return (cLow = "true" or cLow = "1")
    }
    return bDefault
}

func statusName(nCode) {
    if nCode = OPT_OPTIMAL { return "OPTIMAL" }
    if nCode = OPT_INFEASIBLE { return "INFEASIBLE" }
    if nCode = OPT_UNBOUNDED { return "UNBOUNDED" }
    return "ERROR"
}

func sendJSON(aData, nStatusCode) {
    cJSON = list2json(aData)
    oServer.response().setStatus(nStatusCode)
    oServer.setContent(cJSON, "application/json")
}

func sendError(cMessage, nStatusCode) {
    aErr = [
        :status  = "ERROR",
        :message = cMessage
    ]
    sendJSON(aErr, nStatusCode)
}

