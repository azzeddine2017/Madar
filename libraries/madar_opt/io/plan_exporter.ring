/*
* Project: MadarOpt - Industrial Decision Intelligence
* Module: I/O - Plan & Artifact Exporter
* Description: Exports production-ready deterministic cutting schedules to CSV and JSON
* for ERP, MES, and CNC machines.
*/

class OptPlanExporter

    /*
    * Function: exportCSV
    * Description: Writes an actionable shopfloor cutting table to CSV.
    * Columns: Bar_Index, Piece_Count, Total_Used_mm, Scrap_Waste_mm, Waste_Percent, Cutting_Pattern
    * Inputs: aSolution (Map), cOutputPath (String), nStockLength, nKerf
    */
    func exportCSV(aSolution, cOutputPath, nStockLength, nKerf) {
        aBins = aSolution[:bins]
        nBinsCount = len(aBins)

        cOut = "Bar_Index,Piece_Count,Total_Used_mm,Scrap_Waste_mm,Waste_Percent,Cutting_Pattern" + nl

        for nB = 1 to nBinsCount {
            aItems = aBins[nB]
            nCount = len(aItems)

            nUsed = 0.0
            cPattern = ""
            for nK = 1 to nCount {
                nUsed += aItems[nK]
                if nK > 1 {
                    cPattern += " + "
                }
                cPattern += "" + aItems[nK]
            }

            if nCount > 1 and nKerf > 0 {
                nUsed += (nCount - 1) * nKerf
            }

            nScrap = nStockLength - nUsed
            nWastePct = 0.0
            if nStockLength > 0 {
                nWastePct = (nScrap / nStockLength) * 100.0
            }

            cLine = "" + nB + "," + nCount + "," + nUsed + "," + nScrap + "," + nWastePct + ",'" + cPattern + "'" + nl
            cOut += cLine
        }

        write(cOutputPath, cOut)
        return true
    }

    /*
    * Function: exportJSON
    * Description: Writes standard JSON schema representation of the cutting schedule.
    * Inputs: aSolution (Map), cOutputPath (String), nStockLength, nKerf
    */
    func exportJSON(aSolution, cOutputPath, nStockLength, nKerf) {
        cQ = char(34)
        aBins = aSolution[:bins]
        nBinsCount = len(aBins)

        cJSON = "{" + nl
        cJSON += '  ' + cQ + 'engine' + cQ + ': ' + cQ + 'MadarOpt 0.1.0-alpha' + cQ + ',' + nl
        cJSON += '  ' + cQ + 'summary' + cQ + ': {' + nl
        cJSON += '    ' + cQ + 'bars_used' + cQ + ': ' + aSolution[:bars_used] + ',' + nl
        cJSON += '    ' + cQ + 'theoretical_minimum' + cQ + ': ' + aSolution[:theoretical_min] + ',' + nl
        cJSON += '    ' + cQ + 'total_stock_mm' + cQ + ': ' + aSolution[:total_stock_mm] + ',' + nl
        cJSON += '    ' + cQ + 'total_demand_mm' + cQ + ': ' + aSolution[:total_demand_mm] + ',' + nl
        cJSON += '    ' + cQ + 'total_waste_mm' + cQ + ': ' + aSolution[:total_waste_mm] + ',' + nl
        cJSON += '    ' + cQ + 'waste_percentage' + cQ + ': ' + aSolution[:waste_percentage] + nl
        cJSON += '  },' + nl
        cJSON += '  ' + cQ + 'cutting_schedule' + cQ + ': [' + nl

        for nB = 1 to nBinsCount {
            aItems = aBins[nB]
            nCount = len(aItems)

            nUsed = 0.0
            cItemsArr = "["
            for nK = 1 to nCount {
                nUsed += aItems[nK]
                if nK > 1 {
                    cItemsArr += ", "
                }
                cItemsArr += "" + aItems[nK]
            }
            cItemsArr += "]"

            if nCount > 1 and nKerf > 0 {
                nUsed += (nCount - 1) * nKerf
            }
            nScrap = nStockLength - nUsed

            cJSON += '    {' + nl
            cJSON += '      ' + cQ + 'bar_index' + cQ + ': ' + nB + ',' + nl
            cJSON += '      ' + cQ + 'piece_count' + cQ + ': ' + nCount + ',' + nl
            cJSON += '      ' + cQ + 'total_used_mm' + cQ + ': ' + nUsed + ',' + nl
            cJSON += '      ' + cQ + 'scrap_mm' + cQ + ': ' + nScrap + ',' + nl
            cJSON += '      ' + cQ + 'cuts' + cQ + ': ' + cItemsArr + nl

            if nB < nBinsCount {
                cJSON += '    },' + nl
            else
                cJSON += '    }' + nl
            }
        }

        cJSON += '  ]' + nl
        cJSON += '}' + nl

        write(cOutputPath, cJSON)
        return true
    }

    /*
    * Function: exportLayout2DCSV
    * Description: Writes 2D rectangular sheet layout coordinates to CSV.
    * Columns: Sheet_Index,Piece_ID,X,Y,Width,Height,Rotated
    * Inputs: aSolution (Map), cOutputPath (String)
    */
    func exportLayout2DCSV(aSolution, cOutputPath) {
        aSheets = aSolution[:sheets]
        nSheetsCount = len(aSheets)

        cOut = "Sheet_Index,Piece_ID,X,Y,Width,Height,Rotated" + nl

        for nS = 1 to nSheetsCount {
            sheet = aSheets[nS]
            aPlacements = sheet[:placements]
            nPlCount = len(aPlacements)

            for nP = 1 to nPlCount {
                pl = aPlacements[nP]
                cRot = "0"
                if pl[:rotated] {
                    cRot = "1"
                }
                cLine = "" + nS + "," + pl[:id] + "," + pl[:x] + "," + pl[:y] + "," + pl[:w] + "," + pl[:h] + "," + cRot + nl
                cOut += cLine
            }
        }

        write(cOutputPath, cOut)
        return true
    }

    /*
    * Function: exportLayout2DJSON
    * Description: Writes 2D nesting layout to structured JSON.
    * Inputs: aSolution (Map), cOutputPath (String)
    */
    func exportLayout2DJSON(aSolution, cOutputPath) {
        cQ = char(34)
        aSheets = aSolution[:sheets]
        nSheetsCount = len(aSheets)

        cJSON = "{" + nl
        cJSON += '  ' + cQ + 'engine' + cQ + ': ' + cQ + 'MadarOpt 0.1.0-alpha' + cQ + ',' + nl
        cJSON += '  ' + cQ + 'summary' + cQ + ': {' + nl
        cJSON += '    ' + cQ + 'sheets_used' + cQ + ': ' + aSolution[:sheets_used] + ',' + nl
        cJSON += '    ' + cQ + 'theoretical_min' + cQ + ': ' + aSolution[:theoretical_min] + ',' + nl
        cJSON += '    ' + cQ + 'total_stock_area' + cQ + ': ' + aSolution[:total_stock_area] + ',' + nl
        cJSON += '    ' + cQ + 'total_demand_area' + cQ + ': ' + aSolution[:total_demand_area] + ',' + nl
        cJSON += '    ' + cQ + 'total_scrap_area' + cQ + ': ' + aSolution[:total_scrap_area] + ',' + nl
        cJSON += '    ' + cQ + 'waste_percentage' + cQ + ': ' + aSolution[:waste_percentage] + nl
        cJSON += '  },' + nl
        cJSON += '  ' + cQ + 'sheets' + cQ + ': [' + nl

        for nS = 1 to nSheetsCount {
            sheet = aSheets[nS]
            aPlacements = sheet[:placements]
            nPlCount = len(aPlacements)

            cJSON += '    {' + nl
            cJSON += '      ' + cQ + 'sheet_index' + cQ + ': ' + nS + ',' + nl
            cJSON += '      ' + cQ + 'piece_count' + cQ + ': ' + nPlCount + ',' + nl
            cJSON += '      ' + cQ + 'placements' + cQ + ': [' + nl

            for nP = 1 to nPlCount {
                pl = aPlacements[nP]
                cRot = "false"
                if pl[:rotated] {
                    cRot = "true"
                }

                cJSON += '        {' + nl
                cJSON += '          ' + cQ + 'id' + cQ + ': ' + cQ + pl[:id] + cQ + ',' + nl
                cJSON += '          ' + cQ + 'x' + cQ + ': ' + pl[:x] + ',' + nl
                cJSON += '          ' + cQ + 'y' + cQ + ': ' + pl[:y] + ',' + nl
                cJSON += '          ' + cQ + 'w' + cQ + ': ' + pl[:w] + ',' + nl
                cJSON += '          ' + cQ + 'h' + cQ + ': ' + pl[:h] + ',' + nl
                cJSON += '          ' + cQ + 'rotated' + cQ + ': ' + cRot + nl

                if nP < nPlCount {
                    cJSON += '        },' + nl
                else
                    cJSON += '        }' + nl
                }
            }

            cJSON += '      ]' + nl
            if nS < nSheetsCount {
                cJSON += '    },' + nl
            else
                cJSON += '    }' + nl
            }
        }

        cJSON += '  ]' + nl
        cJSON += '}' + nl

        write(cOutputPath, cJSON)
        return true
    }

    /*
    * Function: exportTransportCSV
    * Description: Writes optimal logistics shipping routes to CSV.
    * Columns: From_Source,To_Destination,Quantity,Unit_Cost,Route_Cost
    * Inputs: aSolution (Map), cOutputPath (String)
    */
    func exportTransportCSV(aSolution, cOutputPath) {
        aRoutes = aSolution[:routes]
        nRouteCount = len(aRoutes)

        cOut = "From_Source,To_Destination,Quantity,Unit_Cost,Route_Cost" + nl

        for nR = 1 to nRouteCount {
            r = aRoutes[nR]
            cLine = "" + r[:from] + "," + r[:to] + "," + r[:qty] + "," + r[:unit_cost] + "," + r[:route_cost] + nl
            cOut += cLine
        }

        write(cOutputPath, cOut)
        return true
    }

    /*
    * Function: exportTransportJSON
    * Description: Writes optimal transportation network plan to structured JSON.
    * Inputs: aSolution (Map), cOutputPath (String)
    */
    func exportTransportJSON(aSolution, cOutputPath) {
        cQ = char(34)
        aRoutes = aSolution[:routes]
        nRouteCount = len(aRoutes)

        cJSON = "{" + nl
        cJSON += '  ' + cQ + 'engine' + cQ + ': ' + cQ + 'MadarOpt 0.1.0-alpha' + cQ + ',' + nl
        cJSON += '  ' + cQ + 'module' + cQ + ': ' + cQ + 'TransportationNetwork' + cQ + ',' + nl
        cJSON += '  ' + cQ + 'summary' + cQ + ': {' + nl
        cJSON += '    ' + cQ + 'total_cost' + cQ + ': ' + aSolution[:total_cost] + ',' + nl
        cJSON += '    ' + cQ + 'total_supply' + cQ + ': ' + aSolution[:total_supply] + ',' + nl
        cJSON += '    ' + cQ + 'total_demand' + cQ + ': ' + aSolution[:total_demand] + ',' + nl
        cJSON += '    ' + cQ + 'total_shipped' + cQ + ': ' + aSolution[:total_shipped] + ',' + nl
        cJSON += '    ' + cQ + 'active_routes' + cQ + ': ' + nRouteCount + ',' + nl
        cJSON += '    ' + cQ + 'latency_ms' + cQ + ': ' + aSolution[:latency_ms] + nl
        cJSON += '  },' + nl
        cJSON += '  ' + cQ + 'routes' + cQ + ': [' + nl

        for nR = 1 to nRouteCount {
            r = aRoutes[nR]
            cJSON += '    {' + nl
            cJSON += '      ' + cQ + 'from' + cQ + ': ' + cQ + r[:from] + cQ + ',' + nl
            cJSON += '      ' + cQ + 'to' + cQ + ': ' + cQ + r[:to] + cQ + ',' + nl
            cJSON += '      ' + cQ + 'qty' + cQ + ': ' + r[:qty] + ',' + nl
            cJSON += '      ' + cQ + 'unit_cost' + cQ + ': ' + r[:unit_cost] + ',' + nl
            cJSON += '      ' + cQ + 'route_cost' + cQ + ': ' + r[:route_cost] + nl

            if nR < nRouteCount {
                cJSON += '    },' + nl
            else
                cJSON += '    }' + nl
            }
        }

        cJSON += '  ]' + nl
        cJSON += '}' + nl

        write(cOutputPath, cJSON)
        return true
    }

    /*
    * Function: exportScheduleCSV
    * Description: Writes optimal Gantt production schedule to CSV.
    * Columns: Job_ID,Start_Slot,End_Slot,Duration,Resource_Req,Priority
    */
    func exportScheduleCSV(aSolution, cOutputPath) {
        aSched = aSolution[:schedule]
        nCount = len(aSched)

        cOut = "Job_ID,Start_Slot,End_Slot,Duration,Resource_Req,Priority" + nl
        for nI = 1 to nCount {
            s = aSched[nI]
            cOut += "" + s[:id] + "," + s[:start_slot] + "," + s[:end_slot] + "," + s[:duration] + "," + s[:resource_req] + "," + s[:priority] + nl
        }

        write(cOutputPath, cOut)
        return true
    }

    /*
    * Function: exportScheduleJSON
    * Description: Writes optimal production schedule to structured JSON.
    */
    func exportScheduleJSON(aSolution, cOutputPath) {
        cQ = char(34)
        aSched = aSolution[:schedule]
        nCount = len(aSched)

        cJSON = "{" + nl
        cJSON += '  ' + cQ + 'engine' + cQ + ': ' + cQ + 'MadarOpt 0.1.0-alpha' + cQ + ',' + nl
        cJSON += '  ' + cQ + 'module' + cQ + ': ' + cQ + 'ProductionScheduler' + cQ + ',' + nl
        cJSON += '  ' + cQ + 'summary' + cQ + ': {' + nl
        cJSON += '    ' + cQ + 'weighted_cost' + cQ + ': ' + aSolution[:weighted_cost] + ',' + nl
        cJSON += '    ' + cQ + 'makespan' + cQ + ': ' + aSolution[:makespan] + ',' + nl
        cJSON += '    ' + cQ + 'horizon_slots' + cQ + ': ' + aSolution[:horizon_slots] + ',' + nl
        cJSON += '    ' + cQ + 'capacity_per_slot' + cQ + ': ' + aSolution[:capacity] + ',' + nl
        cJSON += '    ' + cQ + 'utilization_pct' + cQ + ': ' + aSolution[:utilization_pct] + ',' + nl
        cJSON += '    ' + cQ + 'latency_ms' + cQ + ': ' + aSolution[:latency_ms] + nl
        cJSON += '  },' + nl
        cJSON += '  ' + cQ + 'schedule' + cQ + ': [' + nl

        for nI = 1 to nCount {
            s = aSched[nI]
            cJSON += '    {' + nl
            cJSON += '      ' + cQ + 'job_id' + cQ + ': ' + cQ + s[:id] + cQ + ',' + nl
            cJSON += '      ' + cQ + 'start_slot' + cQ + ': ' + s[:start_slot] + ',' + nl
            cJSON += '      ' + cQ + 'end_slot' + cQ + ': ' + s[:end_slot] + ',' + nl
            cJSON += '      ' + cQ + 'duration' + cQ + ': ' + s[:duration] + ',' + nl
            cJSON += '      ' + cQ + 'resource_req' + cQ + ': ' + s[:resource_req] + ',' + nl
            cJSON += '      ' + cQ + 'priority' + cQ + ': ' + s[:priority] + nl

            if nI < nCount {
                cJSON += '    },' + nl
            else
                cJSON += '    }' + nl
            }
        }

        cJSON += '  ]' + nl
        cJSON += '}' + nl

        write(cOutputPath, cJSON)
        return true
    }
