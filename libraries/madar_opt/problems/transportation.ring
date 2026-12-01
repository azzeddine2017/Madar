/*
* Project: MadarOpt - Industrial Decision Intelligence
* Module: Problems - Supply Chain & Transportation Logistics Network
* Description: Generalized algebraic formulation for multi-source, multi-destination
* transportation and distribution optimization using OptModel and Two-Phase Simplex / MILP.
*/

class TransportationNetwork

    aSources        = []   # List of maps: [:id, :supply]
    aDestinations   = []   # List of maps: [:id, :demand]
    aCostMatrix     = []   # 2D matrix [S][D]: unit shipping cost from source i to dest j
    aCapacityMatrix = []   # Optional 2D matrix [S][D]: max route capacity (0 = unlimited)

    func init(aSrc, aDst, aCosts) {
        if isList(aSrc) { aSources = aSrc }
        if isList(aDst) { aDestinations = aDst }
        if isList(aCosts) { aCostMatrix = aCosts }
    }

    /*
    * Function: setRouteCapacities
    * Description: Sets optional per-route upper capacity bounds [S][D].
    */
    func setRouteCapacities(aCaps) {
        if isList(aCaps) { aCapacityMatrix = aCaps }
    }

    /*
    * Function: totalSupply
    * Description: Computes aggregate available supply across all sources.
    */
    func totalSupply() {
        nTotal = 0.0
        for s in aSources {
            nTotal += (0.0 + s[:supply])
        }
        return nTotal
    }

    /*
    * Function: totalDemand
    * Description: Computes aggregate required demand across all destinations.
    */
    func totalDemand() {
        nTotal = 0.0
        for d in aDestinations {
            nTotal += (0.0 + d[:demand])
        }
        return nTotal
    }

    /*
    * Function: isBalanced
    * Description: Returns true if total supply equals total demand within tolerance.
    */
    func isBalanced() {
        return fabs(totalSupply() - totalDemand()) < 0.0001
    }

    /*
    * Function: toLPModel
    * Description: Translates the Transportation Network into a Generalized OptModel.
    * Inputs: bInteger (Boolean) - false for LP (unimodular exact), true for MILP
    * Outputs: OptModel instance ready for Simplex or Branch-and-Bound
    */
    func toLPModel(bInteger) {
        nS = len(aSources)
        nD = len(aDestinations)
        nTotalVars = nS * nD

        oModel = new OptModel("Transportation_Logistics_Network")

        nVarType = OPT_CONTINUOUS
        if bInteger {
            nVarType = OPT_INTEGER
        }

        # 1. Decision Variables: x_{i,j} = quantity shipped from source i to destination j
        aObjCoeffs = []
        for nI = 1 to nS {
            cSrcID = aSources[nI][:id]
            for nJ = 1 to nD {
                cDstID = aDestinations[nJ][:id]
                oModel.addVariable(f"ship_{cSrcID}_to_{cDstID}", nVarType, 0.0, 999999999.0)
                nUnitCost = 0.0 + aCostMatrix[nI][nJ]
                aObjCoeffs + nUnitCost
            }
        }

        # 2. Objective Function: Minimize total transportation cost
        oModel.setObjective(aObjCoeffs, OPT_MINIMIZE)

        # 3. Supply Constraints: Sum_j x_{i,j} <= Supply_i for each source i
        for nI = 1 to nS {
            aRow = buildZeroRow(nTotalVars)
            for nJ = 1 to nD {
                nVarIdx = (nI - 1) * nD + nJ
                aRow[nVarIdx] = 1.0
            }
            nSup = 0.0 + aSources[nI][:supply]
            oModel.addConstraint(aRow, "<=", nSup, f"supply_{aSources[nI][:id]}")
        }

        # 4. Demand Constraints: Sum_i x_{i,j} >= Demand_j for each destination j
        for nJ = 1 to nD {
            aRow = buildZeroRow(nTotalVars)
            for nI = 1 to nS {
                nVarIdx = (nI - 1) * nD + nJ
                aRow[nVarIdx] = 1.0
            }
            nDem = 0.0 + aDestinations[nJ][:demand]
            oModel.addConstraint(aRow, ">=", nDem, f"demand_{aDestinations[nJ][:id]}")
        }

        # 5. Optional Route Capacity Constraints: x_{i,j} <= Cap_{i,j}
        if len(aCapacityMatrix) = nS {
            for nI = 1 to nS {
                if len(aCapacityMatrix[nI]) = nD {
                    for nJ = 1 to nD {
                        nCap = 0.0 + aCapacityMatrix[nI][nJ]
                        if nCap > 0.0 {
                            aRow = buildZeroRow(nTotalVars)
                            nVarIdx = (nI - 1) * nD + nJ
                            aRow[nVarIdx] = 1.0
                            oModel.addConstraint(aRow, "<=", nCap, f"cap_{aSources[nI][:id]}_{aDestinations[nJ][:id]}")
                        }
                    }
                }
            }
        }

        return oModel
    }

    /*
    * Function: solve
    * Description: Compiles and solves the transportation network using the Generalized Modeler.
    * Inputs: bInteger (Boolean) - default false (LP relaxation is naturally integral for transportation)
    * Outputs: Structured Logistics Solution Map
    */
    func solve(bInteger) {
        nS = len(aSources)
        nD = len(aDestinations)
        nTotSup = totalSupply()
        nTotDem = totalDemand()

        if nS = 0 or nD = 0 {
            return [
                :status  = OPT_ERROR,
                :message = "Empty sources or destinations list"
            ]
        }

        if nTotSup + 0.0001 < nTotDem {
            return [
                :status       = OPT_INFEASIBLE,
                :total_supply = nTotSup,
                :total_demand = nTotDem,
                :message      = f"Insufficient supply ({nTotSup}) to meet total demand ({nTotDem})"
            ]
        }

        oModel = toLPModel(bInteger)
        aRes = oModel.solve()

        if aRes[:status] != OPT_OPTIMAL {
            return [
                :status  = aRes[:status],
                :message = "Optimization solver did not reach optimality"
            ]
        }

        aVars = aRes[:variables]
        aActiveRoutes = []
        aSrcShipped = []
        for nI = 1 to nS {
            aSrcShipped + 0.0
        }

        nTotalShipped = 0.0
        for nI = 1 to nS {
            cSrcID = aSources[nI][:id]
            for nJ = 1 to nD {
                cDstID = aDestinations[nJ][:id]
                nVarIdx = (nI - 1) * nD + nJ
                nQty = aVars[nVarIdx]

                if nQty > 0.0001 {
                    nUnitCost = 0.0 + aCostMatrix[nI][nJ]
                    nRouteCost = nQty * nUnitCost
                    nTotalShipped += nQty
                    aSrcShipped[nI] += nQty

                    aActiveRoutes + [
                        :from       = cSrcID,
                        :to         = cDstID,
                        :qty        = nQty,
                        :unit_cost  = nUnitCost,
                        :route_cost = nRouteCost
                    ]
                }
            }
        }

        aSrcUtil = []
        for nI = 1 to nS {
            nSup = 0.0 + aSources[nI][:supply]
            nPct = 0.0
            if nSup > 0.0 {
                nPct = (aSrcShipped[nI] / nSup) * 100.0
            }
            aSrcUtil + [
                :id          = aSources[nI][:id],
                :supply      = nSup,
                :shipped     = aSrcShipped[nI],
                :utilization = nPct
            ]
        }

        nIters = 0
        if aRes[:iterations] != NULL {
            nIters = aRes[:iterations]
        }

        return [
            :status             = OPT_OPTIMAL,
            :total_cost         = aRes[:objective_value],
            :total_supply       = nTotSup,
            :total_demand       = nTotDem,
            :total_shipped      = nTotalShipped,
            :sources_count      = nS,
            :destinations_count = nD,
            :routes             = aActiveRoutes,
            :source_utilization = aSrcUtil,
            :iterations         = nIters,
            :latency_us         = aRes[:latency_us],
            :latency_ms         = aRes[:latency_ms]
        ]
    }

    private

    func buildZeroRow(nLen) {
        aRow = []
        for nK = 1 to nLen {
            aRow + 0.0
        }
        return aRow
    }

