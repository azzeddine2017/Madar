/*
* Project: MadarPlot + MadarOpt Visual Intelligence Report
* Description: Demonstrates Phase 3 integration — visualizing MadarOpt's RingTensor
* Logistics Distance Matrix (Heatmap), What-If Scenario Waste (Bar), and 3D Surface.
*/

load "../madar_plot.ring"
load "../../madar_opt/madar_opt.ring"

func main() {
    # 1. Compute 6-City Logistics Distance Matrix via MadarOpt RingTensor Kernel
    oKernel = new OptTensorKernel
    aCoords = [[0,0], [12,5], [25,18], [8,22], [30,4], [18,14]]
    tDist = oKernel.calculateDistanceMatrix(aCoords)

    # 2. Run MadarOpt 1D What-If Simulation
    oLoader = new OptDataLoader
    aDemands = oLoader.loadOrdersCSV("../../madar_opt/data/inputs/sample_orders.csv")
    oEngine = new OptScenarioEngine
    aMatrix = oEngine.simulate(aDemands, "../../madar_opt/data/inputs/scenarios.json", "BFD")

    aScenNames = []
    aWastePcts = []
    for e in aMatrix[:evaluations] {
        aScenNames + e[:id]
        aWastePcts + e[:waste_percentage]
    }

    # 3. Build Combined Interactive Report
    oFig = new MadarFigure(1200, 600)
    oFig.suptitle("MadarOpt DIOS + MadarPlot Visual Intelligence Report")

    oFig.subplot(1, 2, 1)
    oFig.setTitle("6-City Logistics Distance Matrix (RingTensor)")
    oFig.heatmap(tDist, [:cmap = "viridis"])

    oFig.subplot(1, 2, 2)
    oFig.setTitle("What-If Scenario Scrap Waste (%)")
    oFig.setYLabel("Waste %")
    oFig.bar(aScenNames, aWastePcts, [:label = "Scrap %", :color = "#10b981"])

    cOut = "../outputs/madaropt_visual_report.html"
    oFig.savefig(cOut)
    ? f"[OK] Generated MadarOpt + MadarPlot report -> {cOut}"
}

