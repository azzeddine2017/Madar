/*
* Project: MadarOpt - Industrial Decision Intelligence
* Module: I/O - Enterprise Data Ingestion (CSV / Orders)
* Description: Ingests production work orders, ERP cutting lists, and raw stock inventories.
*/

load "stdlibcore.ring"
load "jsonlib.ring"

class OptDataLoader

    /*
    * Function: loadOrdersCSV
    * Description: Reads CSV file containing manufacturing cutting orders.
    * Expected format:
    * item_id,length,quantity
    * P101,2450.0,10
    * Inputs: cFilePath (String)
    * Outputs: List of Numbers (Expanded individual piece lengths)
    */
    func loadOrdersCSV(cFilePath) {
        if !fexists(cFilePath) {
            ? f"[MadarOpt Error] Orders file not found: {cFilePath}"
            return []
        }

        cContent = read(cFilePath)
        aLines = split(cContent, nl)
        aExpandedDemands = []

        nLineCount = len(aLines)
        for nL = 1 to nLineCount {
            cLine = trim(aLines[nL])
            # Skip empty lines and comment/header lines
            if len(cLine) = 0 or substr(cLine, "#") = 1 {
                continue
            }

            aParts = split(cLine, ",")
            if len(aParts) >= 2 {
                # Check if line is header (e.g. "item_id,length...")
                cFirst = lower(trim(aParts[1]))
                if cFirst = "item_id" or cFirst = "id" or cFirst = "length" {
                    continue
                }

                # Try parsing columns: [item_id, length, quantity] or [length, quantity]
                nLength = 0.0
                nQty    = 1

                if len(aParts) >= 3 {
                    nLength = 0.0 + trim(aParts[2])
                    nQty    = 0 + trim(aParts[3])
                else
                    nLength = 0.0 + trim(aParts[1])
                    nQty    = 0 + trim(aParts[2])
                }

                if nLength > 0 and nQty > 0 {
                    for nQ = 1 to nQty {
                        aExpandedDemands + nLength
                    }
                }
            }
        }

        return aExpandedDemands
    }

    /*
    * Function: loadOrders2DCSV
    * Description: Reads CSV file containing 2D rectangular manufacturing cutting orders.
    * Expected format:
    * item_id,width,height,quantity,can_rotate
    * G101,800.0,600.0,4,1
    * Inputs: cFilePath (String)
    * Outputs: List of Piece Maps
    */
    func loadOrders2DCSV(cFilePath) {
        if !fexists(cFilePath) {
            ? f"[MadarOpt Error] 2D Orders file not found: {cFilePath}"
            return []
        }

        cContent = read(cFilePath)
        aLines = split(cContent, nl)
        aPieces = []

        nLineCount = len(aLines)
        for nL = 1 to nLineCount {
            cLine = trim(aLines[nL])
            if len(cLine) = 0 or substr(cLine, "#") = 1 {
                continue
            }

            aParts = split(cLine, ",")
            if len(aParts) >= 3 {
                cFirst = lower(trim(aParts[1]))
                if cFirst = "item_id" or cFirst = "id" or cFirst = "width" {
                    continue
                }

                cID   = trim(aParts[1])
                nW    = 0.0 + trim(aParts[2])
                nH    = 0.0 + trim(aParts[3])
                nQty  = 1
                bRot  = true

                if len(aParts) >= 4 {
                    nQty = 0 + trim(aParts[4])
                }
                if len(aParts) >= 5 {
                    bRot = (trim(aParts[5]) = "1" or lower(trim(aParts[5])) = "true")
                }

                if nW > 0 and nH > 0 and nQty > 0 {
                    aPieces + [
                        :id         = cID,
                        :w          = nW,
                        :h          = nH,
                        :qty        = nQty,
                        :can_rotate = bRot
                    ]
                }
            }
        }

        return aPieces
    }

    /*
    * Function: loadTransportJSON
    * Description: Reads JSON file defining a Supply Chain Transportation Network
    * (sources, destinations, cost_matrix, optional capacity_matrix).
    * Inputs: cFilePath (String)
    * Outputs: Map [:sources, :destinations, :cost_matrix, :capacity_matrix, :project]
    */
    func loadTransportJSON(cFilePath) {
        if !fexists(cFilePath) {
            ? f"[MadarOpt Error] Transport network file not found: {cFilePath}"
            return []
        }

        cContent = read(cFilePath)
        aJSON = JSON2List(cContent)

        cProject = "Supply Chain Network"
        aSources = []
        aDestinations = []
        aCostMatrix = []
        aCapMatrix = []

        for item in aJSON {
            if isList(item) and len(item) = 2 {
                cKey = lower(item[1])
                if cKey = "project" {
                    cProject = item[2]
                elseif cKey = "sources"
                    for sItem in item[2] {
                        cID = ""
                        nSup = 0.0
                        for kv in sItem {
                            if isList(kv) and len(kv) = 2 {
                                cK = lower(kv[1])
                                if cK = "id" { cID = kv[2] }
                                if cK = "supply" { nSup = 0.0 + kv[2] }
                            }
                        }
                        if len(cID) > 0 {
                            aSources + [:id = cID, :supply = nSup]
                        }
                    }
                elseif cKey = "destinations"
                    for dItem in item[2] {
                        cID = ""
                        nDem = 0.0
                        for kv in dItem {
                            if isList(kv) and len(kv) = 2 {
                                cK = lower(kv[1])
                                if cK = "id" { cID = kv[2] }
                                if cK = "demand" { nDem = 0.0 + kv[2] }
                            }
                        }
                        if len(cID) > 0 {
                            aDestinations + [:id = cID, :demand = nDem]
                        }
                    }
                elseif cKey = "cost_matrix"
                    aCostMatrix = item[2]
                elseif cKey = "capacity_matrix"
                    aCapMatrix = item[2]
                }
            }
        }

        return [
            :project         = cProject,
            :sources         = aSources,
            :destinations    = aDestinations,
            :cost_matrix     = aCostMatrix,
            :capacity_matrix = aCapMatrix
        ]
    }

    /*
    * Function: loadScheduleJSON
    * Description: Reads JSON file defining a Production Scheduling work order.
    * Inputs: cFilePath (String)
    * Outputs: Map [:project, :horizon_slots, :capacity_per_slot, :jobs]
    */
    func loadScheduleJSON(cFilePath) {
        if !fexists(cFilePath) {
            ? f"[MadarOpt Error] Schedule file not found: {cFilePath}"
            return []
        }

        cContent = read(cFilePath)
        aJSON = JSON2List(cContent)

        cProject = "Production Schedule"
        nHorizon = 10
        nCapacity = 1
        aJobs = []

        for item in aJSON {
            if isList(item) and len(item) = 2 {
                cKey = lower(item[1])
                if cKey = "project" {
                    cProject = item[2]
                elseif cKey = "horizon_slots"
                    nHorizon = 0 + item[2]
                elseif cKey = "capacity_per_slot"
                    nCapacity = 0 + item[2]
                elseif cKey = "jobs"
                    for jItem in item[2] {
                        cID = ""
                        nDur = 1
                        nPri = 1.0
                        nReq = 1.0
                        nDead = 0
                        aDeps = []

                        for kv in jItem {
                            if isList(kv) and len(kv) = 2 {
                                cK = lower(kv[1])
                                if cK = "id" { cID = kv[2] }
                                if cK = "duration" { nDur = 0 + kv[2] }
                                if cK = "priority" { nPri = 0.0 + kv[2] }
                                if cK = "resource_req" { nReq = 0.0 + kv[2] }
                                if cK = "deadline" { nDead = 0 + kv[2] }
                                if cK = "depends_on" and isList(kv[2]) { aDeps = kv[2] }
                            }
                        }

                        if len(cID) > 0 {
                            aJobs + [
                                :id           = cID,
                                :duration     = nDur,
                                :priority     = nPri,
                                :resource_req = nReq,
                                :deadline     = nDead,
                                :depends_on   = aDeps
                            ]
                        }
                    }
                }
            }
        }

        return [
            :project           = cProject,
            :horizon_slots     = nHorizon,
            :capacity_per_slot = nCapacity,
            :jobs              = aJobs
        ]
    }
