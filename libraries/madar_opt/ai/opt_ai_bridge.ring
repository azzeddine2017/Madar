/*
* Project: MadarOpt - AI-to-Opt Decision Bridge
* File: ai/opt_ai_bridge.ring
* Description: Registers MadarOpt deterministic optimization engines as native
* Function-Calling Tools on Madar AI's AIAgent (zero numerical hallucination).
*/

load "../../madar_ai/agent.ring"
load "../madar_opt.ring"

func bridgeParseArray(cJson) {
    aRes = json2list("" + cJson)
    if isList(aRes) and len(aRes) = 1 and isList(aRes[1]) {
        return aRes[1]
    }
    return aRes
}

func bridgeJsonGet(aObj, cKey, defaultVal) {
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
}

class MadarOptAIBridge

    /*
    * Function: registerOptTools
    * Description: Attaches all 4 industrial optimization tools to an AIAgent instance.
    * Inputs: oAgent (AIAgent)
    */
    func registerOptTools(oAgent) {

        # Tool 1: 1D Linear Cutting Stock
        oAgent.registerTool(
            "opt_cutting_1d",
            "Solves 1D linear bar/pipe cutting stock optimization to minimize waste. Args: stock_length, kerf, demands_json (array of numbers).",
            ["stock_length", "kerf", "demands_json"],
            func(aArgs) {
                nStock  = 0.0 + aArgs[1]
                nKerf   = 0.0 + aArgs[2]
                aDemRaw = bridgeParseArray(aArgs[3])
                aDem    = []
                for x in aDemRaw { aDem + (0.0 + x) }
                aSol = madaropt_solve_cutting_stock(nStock, aDem, nKerf, "BFD")
                return list2json([
                    :status           = "OPTIMAL",
                    :bars_used        = aSol[:bars_used],
                    :theoretical_min  = aSol[:theoretical_min],
                    :waste_percentage = aSol[:waste_percentage],
                    :total_waste_mm   = aSol[:total_waste_mm]
                ])
            }
        )

        # Tool 2: 2D Rectangular Nesting
        oAgent.registerTool(
            "opt_cutting_2d",
            "Solves 2D rectangular sheet nesting with guillotine cuts and 90-deg rotation. Args: sheet_w, sheet_h, kerf, pieces_json.",
            ["sheet_w", "sheet_h", "kerf", "pieces_json"],
            func(aArgs) {
                nW = 0.0 + aArgs[1]
                nH = 0.0 + aArgs[2]
                nK = 0.0 + aArgs[3]
                aRaw = bridgeParseArray(aArgs[4])
                aPieces = []
                for p in aRaw {
                    aPieces + [
                        :id         = "" + bridgeJsonGet(p, "id", "P"),
                        :w          = 0.0 + bridgeJsonGet(p, "w", 0.0),
                        :h          = 0.0 + bridgeJsonGet(p, "h", 0.0),
                        :qty        = 0 + bridgeJsonGet(p, "qty", 1),
                        :can_rotate = true
                    ]
                }
                aSol = madaropt_solve_cutting_stock_2d(nW, nH, aPieces, nK, true)
                return list2json([
                    :status           = "OPTIMAL",
                    :sheets_used      = aSol[:sheets_used],
                    :theoretical_min  = aSol[:theoretical_min],
                    :waste_percentage = aSol[:waste_percentage]
                ])
            }
        )

        # Tool 3: Supply Chain Transportation
        oAgent.registerTool(
            "opt_transport",
            "Solves supply chain transportation network optimization using Tensor-Simplex. Args: sources_json, destinations_json, cost_matrix_json.",
            ["sources_json", "destinations_json", "cost_matrix_json"],
            func(aArgs) {
                aSrcRaw = bridgeParseArray(aArgs[1])
                aDstRaw = bridgeParseArray(aArgs[2])
                aCosts  = bridgeParseArray(aArgs[3])

                aSrc = []
                for s in aSrcRaw {
                    aSrc + [:id = "" + bridgeJsonGet(s, "id", "S"), :supply = 0.0 + bridgeJsonGet(s, "supply", 0.0)]
                }
                aDst = []
                for d in aDstRaw {
                    aDst + [:id = "" + bridgeJsonGet(d, "id", "D"), :demand = 0.0 + bridgeJsonGet(d, "demand", 0.0)]
                }

                aSol = madaropt_solve_transportation(aSrc, aDst, aCosts)
                return list2json(aSol)
            }
        )

        # Tool 4: Production Scheduling MILP
        oAgent.registerTool(
            "opt_schedule",
            "Solves production & workforce scheduling MILP with capacity and precedence. Args: horizon, capacity, jobs_json.",
            ["horizon", "capacity", "jobs_json"],
            func(aArgs) {
                nHor = 0 + aArgs[1]
                nCap = 0 + aArgs[2]
                aRaw = bridgeParseArray(aArgs[3])

                aJobs = []
                for j in aRaw {
                    aDeps = bridgeJsonGet(j, "depends_on", [])
                    if !isList(aDeps) { aDeps = [] }
                    aJobs + [
                        :id           = "" + bridgeJsonGet(j, "id", "J"),
                        :duration     = 0 + bridgeJsonGet(j, "duration", 1),
                        :priority     = 0.0 + bridgeJsonGet(j, "priority", 1.0),
                        :resource_req = 0.0 + bridgeJsonGet(j, "resource_req", 1.0),
                        :deadline     = 0 + bridgeJsonGet(j, "deadline", 0),
                        :depends_on   = aDeps
                    ]
                }

                aSol = madaropt_solve_scheduling(aJobs, nHor, nCap)
                return list2json(aSol)
            }
        )

        return oAgent
    }
