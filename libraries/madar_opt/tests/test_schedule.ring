/*
* Project: MadarOpt - Industrial Decision Intelligence
* Test Suite: Production & Workforce Scheduling (Time-Indexed Binary MILP)
*/

load "../madar_opt.ring"

func main() {
    decimals(2)
    ? "===================================================================="
    ? "  MadarOpt Test Suite: Production & Workforce Scheduling (MILP)"
    ? "===================================================================="

    nPassed = 0
    nTotal  = 4

    # ---------------------------------------------------------------
    # Test 1: Single-Machine Weighted Completion Time (Smith's Rule)
    # ---------------------------------------------------------------
    ? "Test 1: Single-Machine Weighted Completion Time..."
    # Job A: dur=2, priority=10 (ratio 5.0)
    # Job B: dur=1, priority=10 (ratio 10.0) -> Must run first!
    # Optimal: B at [1..1] (cost 10*1=10), A at [2..3] (cost 10*3=30) -> Total = 40
    aJobs1 = [
        [:id = "J_A", :duration = 2, :priority = 10, :resource_req = 1],
        [:id = "J_B", :duration = 1, :priority = 10, :resource_req = 1]
    ]
    oSched1 = new ProductionScheduler(aJobs1, 4, 1)
    aSol1 = oSched1.solve()

    if aSol1[:status] = OPT_OPTIMAL and fabs(aSol1[:weighted_cost] - 40.0) < 0.001 and aSol1[:makespan] = 3 {
        ? f"  [PASS] Optimal Weighted Cost = {aSol1[:weighted_cost]}, Makespan = {aSol1[:makespan]} slots ({aSol1[:latency_us]} us)"
        nPassed++
    else
        ? f"  [FAIL] Expected Cost=40, Makespan=3. Got: status={aSol1[:status]}, cost={aSol1[:weighted_cost]}, makespan={aSol1[:makespan]}"
    }

    # ---------------------------------------------------------------
    # Test 2: Multi-Machine Capacity & Precedence Constraints
    # ---------------------------------------------------------------
    ? "Test 2: Multi-Machine (Cap=2) with Precedence Constraints..."
    # J1 (dur=2) -> J2 (dur=2, depends on J1), J3 (dur=2, independent)
    # With Cap=2: J1 [1..2] & J3 [1..2] in parallel, then J2 [3..4] -> Makespan = 4!
    aJobs2 = [
        [:id = "J1", :duration = 2, :priority = 5, :resource_req = 1, :depends_on = []],
        [:id = "J2", :duration = 2, :priority = 5, :resource_req = 1, :depends_on = ["J1"]],
        [:id = "J3", :duration = 2, :priority = 5, :resource_req = 1, :depends_on = []]
    ]
    oSched2 = new ProductionScheduler(aJobs2, 6, 2)
    aSol2 = oSched2.solve()

    if aSol2[:status] = OPT_OPTIMAL and aSol2[:makespan] = 4 {
        # Verify J2 starts after J1 ends
        nJ1End = aSol2[:schedule][1][:end_slot]
        nJ2Start = aSol2[:schedule][2][:start_slot]
        if nJ2Start > nJ1End {
            ? f"  [PASS] Parallelized across 2 machines with precedence respected (Makespan: {aSol2[:makespan]}, Util: {aSol2[:utilization_pct]}%)"
            nPassed++
        else
            ? f"  [FAIL] Precedence violated: J1 end={nJ1End}, J2 start={nJ2Start}"
        }
    else
        ? f"  [FAIL] Expected Makespan=4, Got: status={aSol2[:status]}, makespan={aSol2[:makespan]}"
    }

    # ---------------------------------------------------------------
    # Test 3: JSON Ingestion & CSV/JSON Schedule Export
    # ---------------------------------------------------------------
    ? "Test 3: JSON Work Order Ingestion & Gantt Export..."
    oLoader = new OptDataLoader
    aData = oLoader.loadScheduleJSON("../data/inputs/sample_schedule.json")

    if len(aData[:jobs]) = 5 {
        aSol3 = madaropt_solve_scheduling(aData[:jobs], aData[:horizon_slots], aData[:capacity_per_slot])

        cOutCSV  = "../data/outputs/test_schedule_plan.csv"
        cOutJSON = "../data/outputs/test_schedule_plan.json"
        oExporter = new OptPlanExporter
        oExporter.exportScheduleCSV(aSol3, cOutCSV)
        oExporter.exportScheduleJSON(aSol3, cOutJSON)

        if aSol3[:status] = OPT_OPTIMAL and fexists(cOutCSV) and fexists(cOutJSON) {
            ? f"  [PASS] Loaded '{aData[:project]}' -> Makespan = {aSol3[:makespan]}/{aData[:horizon_slots]} slots, Util = {aSol3[:utilization_pct]}%"
            nPassed++
        else
            ? f"  [FAIL] Failed to solve or export schedule (status={aSol3[:status]})"
        }
    else
        ? "  [FAIL] Failed to parse sample_schedule.json"
    }

    # ---------------------------------------------------------------
    # Test 4: Deadline Infeasibility Guard
    # ---------------------------------------------------------------
    ? "Test 4: Deadline Infeasibility Guard..."
    aJobsInf = [
        [:id = "TOO_LONG", :duration = 5, :deadline = 3, :priority = 1, :resource_req = 1]
    ]
    aSolInf = madaropt_solve_scheduling(aJobsInf, 8, 1)

    if aSolInf[:status] = OPT_INFEASIBLE {
        ? f"  [PASS] Correctly detected infeasibility: {aSolInf[:message]}"
        nPassed++
    else
        ? f"  [FAIL] Expected OPT_INFEASIBLE, got {aSolInf[:status]}"
    }

    ? "===================================================================="
    ? f"  RESULTS: {nPassed}/{nTotal} Scheduling Tests Passed Successfully."
    ? "===================================================================="

    if nPassed < nTotal {
        bye 1
    }
}

