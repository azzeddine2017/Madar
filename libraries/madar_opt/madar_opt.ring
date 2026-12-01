/*
* Project: MadarOpt - Industrial Decision Intelligence & Optimization Engine
* File: madar_opt.ring
* Description: Central entry-point and loader for MadarOpt library.
*/

load "core/numerical_kernel.ring"
load "core/tensor_kernel.ring"
load "core/scenario_engine.ring"
load "problems/cutting_stock_1d.ring"
load "problems/cutting_stock_2d.ring"
load "problems/transportation.ring"
load "problems/scheduling.ring"
load "solvers/heuristic_solver.ring"
load "solvers/heuristic_2d_solver.ring"
load "solvers/genetic_solver.ring"
load "io/data_loader.ring"
load "io/plan_exporter.ring"
load "io/decision_reporter.ring"
load "modeler/model.ring"

/*
* Function: madaropt_version
* Description: Returns current version of MadarOpt engine.
*/
func madaropt_version() {
    return "0.1.0-alpha"
}

/*
* Function: madaropt_solve_cutting_stock
* Description: Quick facade function to solve 1D cutting stock problems with automatic solver selection.
* Inputs: nStockLength, aDemands, nBladeKerf, cMethod ("BFD", "FFD", "GA")
* Outputs: Structured Solution Evaluation Map
*/
func madaropt_solve_cutting_stock(nStockLength, aDemands, nBladeKerf, cMethod) {
    oProblem = new CuttingStock1D(nStockLength, aDemands, nBladeKerf)
    if cMethod = "GA" {
        oSolver = new GeneticCuttingSolver
        return oSolver.solve(oProblem)
    elseif cMethod = "FFD"
        oSolver = new HeuristicCuttingSolver
        return oSolver.solveFFD(oProblem)
    else
        # Default: Best-Fit Decreasing (BFD)
        oSolver = new HeuristicCuttingSolver
        return oSolver.solveBFD(oProblem)
    }
}

/*
* Function: madaropt_solve_cutting_stock_2d
* Description: Solves 2D rectangular sheet cutting stock & nesting problems.
* Inputs: nSheetW, nSheetH, aPieces, nKerf, bRotate
* Outputs: Structured Solution Evaluation Map
*/
func madaropt_solve_cutting_stock_2d(nSheetW, nSheetH, aPieces, nKerf, bRotate) {
    oProblem = new CuttingStock2D(nSheetW, nSheetH, aPieces, nKerf, bRotate)
    oSolver = new Heuristic2DCuttingSolver
    return oSolver.solve(oProblem)
}

/*
* Function: madaropt_solve_transportation
* Description: Solves a multi-source, multi-destination supply chain transportation problem.
* Inputs: aSources, aDestinations, aCostMatrix
* Outputs: Structured Logistics Solution Map
*/
func madaropt_solve_transportation(aSources, aDestinations, aCostMatrix) {
    oNet = new TransportationNetwork(aSources, aDestinations, aCostMatrix)
    return oNet.solve(false)
}

/*
* Function: madaropt_solve_scheduling
* Description: Solves a production & workforce scheduling MILP problem.
*/
func madaropt_solve_scheduling(aJobs, nHorizon, nCapacity) {
    oSched = new ProductionScheduler(aJobs, nHorizon, nCapacity)
    return oSched.solve()
}

