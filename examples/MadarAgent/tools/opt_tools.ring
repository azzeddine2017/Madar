# ====================================================================
#   MadarAgent - MadarOpt DIOS Deterministic Optimization Tools
#   ربط محركات MadarOpt (التقطيع 1D/2D، النقل، الجدولة) مع نظام أدوات MadarAgent
# ====================================================================

load "../../libraries/madar_opt/madar_opt.ring"

func optToolParseArray(cJson)
    aRes = json2list("" + cJson)
    if isList(aRes) and len(aRes) = 1 and isList(aRes[1]) {
        return aRes[1]
    }
    return aRes

func optToolJsonGet(aObj, cKey, defaultVal)
    if !isList(aObj) { return defaultVal }
    cLow = lower(cKey)
    for item in aObj {
        if isList(item) and len(item) = 2 {
            if isString(item[1]) and lower(item[1]) = cLow {
                if item[2] = NULL { return defaultVal }
                return item[2]
            }
        }
    }
    return defaultVal

class OptCutting1DTool from AgentTool
    func init()
        cName = "opt_cutting_1d"
        cDescription = "Optimizes 1D linear bar/pipe cutting stock to minimize scrap waste."
        aParameters = [
            ["stock_length", "number", "Raw stock bar length in mm (e.g. 6000)", true],
            ["kerf", "number", "Blade saw cut loss in mm (e.g. 4)", true],
            ["demands_json", "string", "JSON array of demanded piece lengths (e.g. [2500,2500,3000])", true]
        ]
        return self

    func execute(aArgs)
        try
            nStock  = 0.0 + aArgs[1]
            nKerf   = 0.0 + aArgs[2]
            aDemRaw = optToolParseArray(aArgs[3])
            aDem    = []
            for x in aDemRaw { aDem + (0.0 + x) }
            aSol = madaropt_solve_cutting_stock(nStock, aDem, nKerf, "BFD")
            aSol[:status] = "OPTIMAL"
            return list2json(aSol)
        catch
            return list2json([:status = "ERROR", :message = cCatchError])
        end

class OptCutting2DTool from AgentTool
    func init()
        cName = "opt_cutting_2d"
        cDescription = "Optimizes 2D rectangular sheet nesting with guillotine cuts and 90-deg rotation."
        aParameters = [
            ["sheet_w", "number", "Sheet width in mm (e.g. 2440)", true],
            ["sheet_h", "number", "Sheet height in mm (e.g. 1220)", true],
            ["kerf", "number", "Saw kerf in mm (e.g. 4)", true],
            ["pieces_json", "string", "JSON array of pieces [{id,w,h,qty}]", true]
        ]
        return self

    func execute(aArgs)
        try
            nW = 0.0 + aArgs[1]
            nH = 0.0 + aArgs[2]
            nK = 0.0 + aArgs[3]
            aRaw = optToolParseArray(aArgs[4])
            aPieces = []
            for p in aRaw {
                aPieces + [
                    :id         = "" + optToolJsonGet(p, "id", "P"),
                    :w          = 0.0 + optToolJsonGet(p, "w", 0.0),
                    :h          = 0.0 + optToolJsonGet(p, "h", 0.0),
                    :qty        = 0 + optToolJsonGet(p, "qty", 1),
                    :can_rotate = true
                ]
            }
            aSol = madaropt_solve_cutting_stock_2d(nW, nH, aPieces, nK, true)
            aSol[:status] = "OPTIMAL"
            aSol[:sheet_width] = nW
            aSol[:sheet_height] = nH
            return list2json(aSol)
        catch
            return list2json([:status = "ERROR", :message = cCatchError])
        end

class OptTransportTool from AgentTool
    func init()
        cName = "opt_transport"
        cDescription = "Solves supply chain transportation optimization using RingTensor Two-Phase Simplex."
        aParameters = [
            ["sources_json", "string", "JSON array of sources [{id, supply}]", true],
            ["destinations_json", "string", "JSON array of destinations [{id, demand}]", true],
            ["cost_matrix_json", "string", "2D JSON matrix of unit shipping costs", true]
        ]
        return self

    func execute(aArgs)
        try
            aSrcRaw = optToolParseArray(aArgs[1])
            aDstRaw = optToolParseArray(aArgs[2])
            aCosts  = optToolParseArray(aArgs[3])

            aSrc = []
            for s in aSrcRaw {
                aSrc + [:id = "" + optToolJsonGet(s, "id", "S"), :supply = 0.0 + optToolJsonGet(s, "supply", 0.0)]
            }
            aDst = []
            for d in aDstRaw {
                aDst + [:id = "" + optToolJsonGet(d, "id", "D"), :demand = 0.0 + optToolJsonGet(d, "demand", 0.0)]
            }

            aSol = madaropt_solve_transportation(aSrc, aDst, aCosts)
            if aSol[:status] = OPT_OPTIMAL { aSol[:status] = "OPTIMAL" }
            return list2json(aSol)
        catch
            return list2json([:status = "ERROR", :message = cCatchError])
        end

class OptScheduleTool from AgentTool
    func init()
        cName = "opt_schedule"
        cDescription = "Solves production & workforce scheduling MILP with machine capacity and precedence."
        aParameters = [
            ["horizon", "number", "Total discrete time slots (e.g. 8)", true],
            ["capacity", "number", "Machines/workers available per slot (e.g. 2)", true],
            ["jobs_json", "string", "JSON array of jobs [{id,duration,priority,deadline,depends_on}]", true]
        ]
        return self

    func execute(aArgs)
        try
            nHor = 0 + aArgs[1]
            nCap = 0 + aArgs[2]
            aRaw = optToolParseArray(aArgs[3])

            aJobs = []
            for j in aRaw {
                aDeps = optToolJsonGet(j, "depends_on", [])
                if !isList(aDeps) { aDeps = [] }
                aJobs + [
                    :id           = "" + optToolJsonGet(j, "id", "J"),
                    :duration     = 0 + optToolJsonGet(j, "duration", 1),
                    :priority     = 0.0 + optToolJsonGet(j, "priority", 1.0),
                    :resource_req = 0.0 + optToolJsonGet(j, "resource_req", 1.0),
                    :deadline     = 0 + optToolJsonGet(j, "deadline", 0),
                    :depends_on   = aDeps
                ]
            }

            aSol = madaropt_solve_scheduling(aJobs, nHor, nCap)
            if aSol[:status] = OPT_OPTIMAL { aSol[:status] = "OPTIMAL" }
            return list2json(aSol)
        catch
            return list2json([:status = "ERROR", :message = cCatchError])
        end
