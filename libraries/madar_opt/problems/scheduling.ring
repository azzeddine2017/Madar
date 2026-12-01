/*
* Project: MadarOpt - Industrial Decision Intelligence
* Module: Problems - Production & Workforce Scheduling (MILP)
* Description: Time-indexed binary MILP formulation for job-shop / machine / shift
* scheduling with capacity limits, deadlines, priorities, and precedence constraints.
*/

class ProductionScheduler

    aJobs            = []   # List of maps: [:id, :duration, :priority, :resource_req, :deadline, :depends_on]
    nHorizonSlots    = 10   # Total discrete time slots (1 .. T)
    nCapacityPerSlot = 1    # Available machines / operators per slot

    func init(aJobList, nHorizon, nCapacity) {
        if isList(aJobList) { aJobs = aJobList }
        if nHorizon > 0 { nHorizonSlots = nHorizon }
        if nCapacity > 0 { nCapacityPerSlot = nCapacity }
    }

    /*
    * Function: toMILPModel
    * Description: Translates the scheduling problem into a time-indexed Binary OptModel.
    * Returns: [:model, :var_map] where :var_map maps each job index to its valid start-slot vars.
    */
    func toMILPModel() {
        nJCount = len(aJobs)
        oModel = new OptModel("Production_Scheduling_MILP")

        # Build valid start-slot variables x_{j,t} in {0, 1}
        aVarMap = []      # aVarMap[j] = list of [:slot, :var_idx]
        aJobByID = []     # Lookup map: [id -> job_index]
        aObjCoeffs = []
        nVarCounter = 0

        for nJ = 1 to nJCount {
            job = aJobs[nJ]
            cID = job[:id]
            nDur = 1
            if job[:duration] > 0 { nDur = floor(job[:duration]) }

            nDeadline = nHorizonSlots
            if job[:deadline] != NULL and job[:deadline] > 0 and job[:deadline] < nHorizonSlots {
                nDeadline = floor(job[:deadline])
            }

            nPriority = 1.0
            if job[:priority] != NULL and job[:priority] > 0 {
                nPriority = 0.0 + job[:priority]
            }

            nMaxStart = nDeadline - nDur + 1
            aValidSlots = []

            if nMaxStart >= 1 {
                for nT = 1 to nMaxStart {
                    nVarCounter++
                    oModel.addVariable(f"x_{cID}_t{nT}", OPT_BINARY, 0.0, 1.0)
                    # Objective: minimize weighted completion time w_j * (t + d_j - 1)
                    nEndSlot = nT + nDur - 1
                    aObjCoeffs + (nPriority * nEndSlot)
                    aValidSlots + [:slot = nT, :var_idx = nVarCounter]
                }
            }

            aVarMap + aValidSlots
            aJobByID[cID] = nJ
        }

        if nVarCounter = 0 {
            return [:model = oModel, :var_map = aVarMap, :total_vars = 0]
        }

        oModel.setObjective(aObjCoeffs, OPT_MINIMIZE)

        # 1. Assignment Constraints: Each job must start exactly once (Sum_t x_{j,t} == 1)
        for nJ = 1 to nJCount {
            aRow = buildZeroRow(nVarCounter)
            for v in aVarMap[nJ] {
                aRow[v[:var_idx]] = 1.0
            }
            oModel.addConstraint(aRow, "==", 1.0, f"assign_{aJobs[nJ][:id]}")
        }

        # 2. Resource / Machine Capacity Constraints per time slot k = 1 .. T
        for nK = 1 to nHorizonSlots {
            aRow = buildZeroRow(nVarCounter)
            bHasActive = false

            for nJ = 1 to nJCount {
                job = aJobs[nJ]
                nDur = 1
                if job[:duration] > 0 { nDur = floor(job[:duration]) }
                nReq = 1.0
                if job[:resource_req] != NULL and job[:resource_req] > 0 {
                    nReq = 0.0 + job[:resource_req]
                }

                for v in aVarMap[nJ] {
                    nStart = v[:slot]
                    nEnd   = nStart + nDur - 1
                    if nK >= nStart and nK <= nEnd {
                        aRow[v[:var_idx]] = nReq
                        bHasActive = true
                    }
                }
            }

            if bHasActive {
                oModel.addConstraint(aRow, "<=", 0.0 + nCapacityPerSlot, f"cap_slot_{nK}")
            }
        }

        # 3. Precedence Constraints: Start(j) - Start(p) >= Duration(p)
        for nJ = 1 to nJCount {
            job = aJobs[nJ]
            if job[:depends_on] != NULL and isList(job[:depends_on]) {
                for cPredID in job[:depends_on] {
                    if aJobByID[cPredID] != NULL {
                        nPredIdx = aJobByID[cPredID]
                        nPredDur = 1.0
                        if aJobs[nPredIdx][:duration] > 0 {
                            nPredDur = 0.0 + floor(aJobs[nPredIdx][:duration])
                        }

                        aRow = buildZeroRow(nVarCounter)
                        for v in aVarMap[nJ] {
                            aRow[v[:var_idx]] = 0.0 + v[:slot]
                        }
                        for vp in aVarMap[nPredIdx] {
                            aRow[vp[:var_idx]] = -1.0 * vp[:slot]
                        }
                        oModel.addConstraint(aRow, ">=", nPredDur, f"prec_{cPredID}_before_{job[:id]}")
                    }
                }
            }
        }

        return [:model = oModel, :var_map = aVarMap, :total_vars = nVarCounter]
    }

    /*
    * Function: solve
    * Description: Solves the Production Scheduling MILP and returns a decoded Gantt schedule.
    */
    func solve() {
        nJCount = len(aJobs)
        if nJCount = 0 {
            return [:status = OPT_ERROR, :message = "Empty jobs list"]
        }

        # Quick feasibility check: every job must have at least 1 valid start slot
        for job in aJobs {
            nDur = 1
            if job[:duration] > 0 { nDur = floor(job[:duration]) }
            nDeadline = nHorizonSlots
            if job[:deadline] != NULL and job[:deadline] > 0 and job[:deadline] < nHorizonSlots {
                nDeadline = floor(job[:deadline])
            }
            if nDur > nDeadline {
                return [
                    :status  = OPT_INFEASIBLE,
                    :message = f"Job '{job[:id]}' duration ({nDur}) exceeds its deadline ({nDeadline})"
                ]
            }
        }

        aBuilt = toMILPModel()
        oModel = aBuilt[:model]
        aVarMap = aBuilt[:var_map]

        aRes = oModel.solve()
        if aRes[:status] != OPT_OPTIMAL {
            return [
                :status  = aRes[:status],
                :message = "No feasible schedule found within horizon and capacity limits"
            ]
        }

        aVars = aRes[:variables]
        aSchedule = []
        nMakespan = 0
        nTotalWorkUnits = 0.0

        for nJ = 1 to nJCount {
            job = aJobs[nJ]
            nDur = 1
            if job[:duration] > 0 { nDur = floor(job[:duration]) }
            nReq = 1.0
            if job[:resource_req] != NULL and job[:resource_req] > 0 {
                nReq = 0.0 + job[:resource_req]
            }
            nPriority = 1.0
            if job[:priority] != NULL and job[:priority] > 0 {
                nPriority = 0.0 + job[:priority]
            }

            nAssignedStart = 0
            for v in aVarMap[nJ] {
                if aVars[v[:var_idx]] > 0.5 {
                    nAssignedStart = v[:slot]
                    exit
                }
            }

            nEndSlot = nAssignedStart + nDur - 1
            if nEndSlot > nMakespan {
                nMakespan = nEndSlot
            }
            nTotalWorkUnits += (nDur * nReq)

            aSchedule + [
                :id           = job[:id],
                :start_slot   = nAssignedStart,
                :end_slot     = nEndSlot,
                :duration     = nDur,
                :resource_req = nReq,
                :priority     = nPriority
            ]
        }

        nUtilPct = 0.0
        if nMakespan > 0 and nCapacityPerSlot > 0 {
            nUtilPct = (nTotalWorkUnits / (nMakespan * nCapacityPerSlot)) * 100.0
        }

        return [
            :status          = OPT_OPTIMAL,
            :weighted_cost   = aRes[:objective_value],
            :makespan        = nMakespan,
            :horizon_slots   = nHorizonSlots,
            :capacity        = nCapacityPerSlot,
            :utilization_pct = nUtilPct,
            :schedule        = aSchedule,
            :nodes_explored  = aRes[:nodes_explored],
            :latency_us      = aRes[:latency_us],
            :latency_ms      = aRes[:latency_ms]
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

