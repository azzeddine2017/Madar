/*
* Project: MadarOpt - Industrial Decision Intelligence
* Test Suite: Supply Chain & Transportation Logistics Network
*/

load "../madar_opt.ring"

func main() {
    decimals(2)
    ? "===================================================================="
    ? "  MadarOpt Test Suite: Supply Chain & Transportation Network"
    ? "===================================================================="

    nPassed = 0
    nTotal  = 4

    # ---------------------------------------------------------------
    # Test 1: Classic Balanced Transportation Problem (3x4 Network)
    # ---------------------------------------------------------------
    ? "Test 1: Balanced 3x4 Transportation Network (Exact Global Optimum)..."
    aSources = [
        [:id = "S1", :supply = 300.0],
        [:id = "S2", :supply = 400.0],
        [:id = "S3", :supply = 500.0]
    ]
    aDestinations = [
        [:id = "D1", :demand = 250.0],
        [:id = "D2", :demand = 350.0],
        [:id = "D3", :demand = 400.0],
        [:id = "D4", :demand = 200.0]
    ]
    aCosts = [
        [3.0, 1.0, 7.0, 4.0],
        [2.0, 6.0, 5.0, 9.0],
        [8.0, 3.0, 3.0, 2.0]
    ]

    oNet = new TransportationNetwork(aSources, aDestinations, aCosts)
    aSol = oNet.solve(false)

    if aSol[:status] = OPT_OPTIMAL and fabs(aSol[:total_cost] - 2850.0) < 0.001 and fabs(aSol[:total_shipped] - 1200.0) < 0.001 {
        ? f"  [PASS] Optimal Cost = ${aSol[:total_cost]}, Shipped = {aSol[:total_shipped]} units across {len(aSol[:routes])} routes ({aSol[:latency_us]} us)"
        nPassed++
    else
        ? f"  [FAIL] Expected Cost=2850.0, Got: status={aSol[:status]}, cost={aSol[:total_cost]}"
    }

    # ---------------------------------------------------------------
    # Test 2: Unbalanced Network (Supply > Demand) & Route Capacity
    # ---------------------------------------------------------------
    ? "Test 2: Unbalanced Network (Supply > Demand) with Route Capacity..."
    aSrc2 = [
        [:id = "F1", :supply = 100.0],
        [:id = "F2", :supply = 100.0]
    ]
    aDst2 = [
        [:id = "C1", :demand = 60.0],
        [:id = "C2", :demand = 70.0]
    ]
    aCost2 = [
        [4.0, 8.0],
        [6.0, 3.0]
    ]
    # Cap F1->C1 at 40 units (forces 20 units from F2->C1)
    # Optimal: F1->C1=40 (160), F2->C1=20 (120), F2->C2=70 (210) -> Total = 490
    aCap2 = [
        [40.0, 0.0],
        [0.0,  0.0]
    ]

    oNet2 = new TransportationNetwork(aSrc2, aDst2, aCost2)
    oNet2.setRouteCapacities(aCap2)
    aSol2 = oNet2.solve(false)

    if aSol2[:status] = OPT_OPTIMAL and fabs(aSol2[:total_cost] - 490.0) < 0.001 and fabs(aSol2[:total_shipped] - 130.0) < 0.001 {
        ? f"  [PASS] Capacitated Unbalanced Cost = ${aSol2[:total_cost]}, Shipped = {aSol2[:total_shipped]} units"
        nPassed++
    else
        ? f"  [FAIL] Expected Cost=490.0, Got: status={aSol2[:status]}, cost={aSol2[:total_cost]}"
    }

    # ---------------------------------------------------------------
    # Test 3: JSON Ingestion & CSV/JSON Plan Export
    # ---------------------------------------------------------------
    ? "Test 3: JSON Network Ingestion & CSV/JSON Export..."
    oLoader = new OptDataLoader
    aNetData = oLoader.loadTransportJSON("../data/inputs/sample_transport.json")

    if len(aNetData[:sources]) = 3 and len(aNetData[:destinations]) = 4 {
        aSol3 = madaropt_solve_transportation(aNetData[:sources], aNetData[:destinations], aNetData[:cost_matrix])

        cOutCSV  = "../data/outputs/test_transport_plan.csv"
        cOutJSON = "../data/outputs/test_transport_plan.json"
        oExporter = new OptPlanExporter
        oExporter.exportTransportCSV(aSol3, cOutCSV)
        oExporter.exportTransportJSON(aSol3, cOutJSON)

        if aSol3[:status] = OPT_OPTIMAL and fexists(cOutCSV) and fexists(cOutJSON) {
            ? f"  [PASS] Loaded '{aNetData[:project]}' -> Cost = ${aSol3[:total_cost]}, Exported CSV & JSON"
            nPassed++
        else
            ? "  [FAIL] Failed to solve or export loaded JSON network"
        }
    else
        ? "  [FAIL] Failed to parse sample_transport.json"
    }

    # ---------------------------------------------------------------
    # Test 4: Infeasible Supply Guard
    # ---------------------------------------------------------------
    ? "Test 4: Infeasible Demand Guard (Supply < Demand)..."
    aSrcInf = [[:id = "S1", :supply = 50.0]]
    aDstInf = [[:id = "D1", :demand = 100.0]]
    aCostInf = [[5.0]]
    aSolInf = madaropt_solve_transportation(aSrcInf, aDstInf, aCostInf)

    if aSolInf[:status] = OPT_INFEASIBLE {
        ? f"  [PASS] Correctly detected infeasibility: {aSolInf[:message]}"
        nPassed++
    else
        ? f"  [FAIL] Expected OPT_INFEASIBLE, got {aSolInf[:status]}"
    }

    ? "===================================================================="
    ? f"  RESULTS: {nPassed}/{nTotal} Transportation Tests Passed Successfully."
    ? "===================================================================="

    if nPassed < nTotal {
        bye 1
    }
}

