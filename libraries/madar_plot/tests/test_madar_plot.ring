/*
* Project: MadarPlot - Interactive Scientific Plotting Library
* Test Suite: ScaleEngine, RingTensor Integration, Subplots & HTMLLib Export
*/

load "../madar_plot.ring"

func main() {
    decimals(2)
    ? "===================================================================="
    ? "  MadarPlot Test Suite: Scientific Interactive Plotting (HTMLLib)"
    ? "===================================================================="

    nPassed = 0
    nTotal  = 6

    # ---------------------------------------------------------------
    # Test 1: ScaleEngine Nice Ticks & Histogram Binning
    # ---------------------------------------------------------------
    ? "Test 1: ScaleEngine Nice Ticks & Histogram Binning..."
    oScaler = new MadarScaleEngine
    aTicks = oScaler.niceTicks(0.12, 9.85, 6)
    aHist  = oScaler.computeHistogram([1, 2, 2, 3, 4, 5, 5, 5, 8, 9], 4)

    if aTicks[:min] <= 0.0 and aTicks[:max] >= 10.0 and len(aHist[:counts]) = 4 {
        ? f"  [PASS] Nice Ticks: [{aTicks[:min]} .. {aTicks[:max]}] step={aTicks[:step]}, Hist bins={len(aHist[:counts])}"
        nPassed++
    else
        ? "  [FAIL] ScaleEngine tick or histogram mismatch"
    }

    # ---------------------------------------------------------------
    # Test 2: RingTensor Direct Extraction
    # ---------------------------------------------------------------
    ? "Test 2: RingTensor-to-Plot Data Extraction..."
    tX = tensor_from_list([1.0, 2.0, 3.0, 4.0, 5.0], "Float32")
    tY = tensor_from_list([2.0, 4.1, 5.9, 8.2, 10.1], "Float32")
    aExtracted = oScaler.toList(tX)
    if len(aExtracted) = 5 and fabs(aExtracted[5] - 5.0) < 0.01 {
        ? "  [PASS] RingTensor extracted seamlessly into MadarPlot"
        nPassed++
    else
        ? "  [FAIL] RingTensor extraction failed"
    }

    # ---------------------------------------------------------------
    # Test 3: 2x2 Subplot Grid (Line, Scatter, Bar, Histogram) -> HTML
    # ---------------------------------------------------------------
    ? "Test 3: 2x2 Subplot Grid & HTMLLib Interactive SVG Export..."
    oFig = new MadarFigure(1100, 700)
    oFig.suptitle("MadarPlot 2x2 Scientific & Industrial Showcase")

    # Subplot 1: Sine & Cosine waves
    aX = []
    aSin = []
    aCos = []
    for nI = 0 to 60 {
        nRad = nI * 0.1
        aX + nRad
        aSin + sin(nRad)
        aCos + cos(nRad)
    }
    oFig.subplot(2, 2, 1)
    oFig.setTitle("Trigonometric Waves (Zoom & Pan)")
    oFig.setXLabel("Angle (rad)")
    oFig.setYLabel("Amplitude")
    oFig.plot(aX, aSin, [:label = "sin(x)", :color = "#2563eb", :linewidth = 2.5])
    oFig.plot(aX, aCos, [:label = "cos(x)", :color = "#dc2626", :style = "dashed"])

    # Subplot 2: RingTensor Scatter
    oFig.subplot(2, 2, 2)
    oFig.setTitle("RingTensor Linear Regression Scatter")
    oFig.setXLabel("Feature X")
    oFig.setYLabel("Target Y")
    oFig.scatter(tX, tY, [:label = "Samples (RingTensor)", :color = "#059669", :size = 6])

    # Subplot 3: Categorical Bar Chart
    oFig.subplot(2, 2, 3)
    oFig.setTitle("MadarOpt Cutting Waste by Strategy (%)")
    oFig.setYLabel("Waste %")
    oFig.bar(["FFD", "BFD", "GA_Tensor", "MILP"], [6.8, 4.95, 3.89, 3.10], [:label = "Scrap %", :color = "#d97706"])

    # Subplot 4: Histogram
    aDist = []
    for nI = 1 to 80 {
        aDist + ((nI % 17) + (nI % 7))
    }
    oFig.subplot(2, 2, 4)
    oFig.setTitle("Latency Distribution (Histogram)")
    oFig.setXLabel("Latency (ms)")
    oFig.setYLabel("Frequency")
    oFig.hist(aDist, 8, [:label = "Samples", :color = "#7c3aed"])

    cOut1 = "../outputs/demo_subplots.html"
    oFig.savefig(cOut1)

    if fexists(cOut1) {
        cHTML = read(cOut1)
        if substr(cHTML, "MADAR_PLOT_SPEC") > 0 and substr(cHTML, "Trigonometric Waves") > 0 {
            ? f"  [PASS] Exported 2x2 interactive figure -> {cOut1} ({len(cHTML)} bytes)"
            nPassed++
        else
            ? "  [FAIL] Generated HTML missing plot spec"
        }
    else
        ? "  [FAIL] Output file not created"
    }

    # ---------------------------------------------------------------
    # Test 4: Matplotlib-Style Procedural API (plt_*)
    # ---------------------------------------------------------------
    ? "Test 4: Procedural PyPlot-Style API (plt_*)..."
    plt_figure(800, 480, "Training Loss Convergence")
    plt_plot([1, 2, 3, 4, 5, 6, 7], [2.4, 1.8, 1.25, 0.85, 0.52, 0.34, 0.21], [:label = "Train Loss", :color = "#0284c7"])
    plt_title("Loss Curve (Madar AI)")
    plt_xlabel("Epoch")
    plt_ylabel("Cross-Entropy Loss")
    plt_grid(true)

    cOut2 = "../outputs/demo_pyplot.html"
    plt_savefig(cOut2)

    if fexists(cOut2) and len(read(cOut2)) > 2000 {
        ? f"  [PASS] Procedural plt_* API exported -> {cOut2}"
        nPassed++
    else
        ? "  [FAIL] Procedural plt_* export failed"
    }

    # ---------------------------------------------------------------
    # Test 5: RingTensor 2D Heatmap & 3D Surface + Scatter3D (Three.js)
    # ---------------------------------------------------------------
    ? "Test 5: RingTensor 2D Heatmap & Three.js 3D Surface/Scatter3D..."
    tHeat = tensor([5, 5], "Float32")
    for nR = 1 to 5 {
        for nC = 1 to 5 {
            tensor_set(tHeat, nR, nC, (nR * 2.0) + cos(nC))
        }
    }

    aSurf = []
    for nR = 1 to 15 {
        aRow = []
        for nC = 1 to 15 {
            nDx = (nR - 8) * 0.5
            nDy = (nC - 8) * 0.5
            nRad = sqrt(nDx*nDx + nDy*nDy) + 0.001
            aRow + (sin(nRad * 2.0) / nRad)
        }
        aSurf + aRow
    }

    oFig3D = new MadarFigure(1200, 600)
    oFig3D.suptitle("MadarPlot Phase 2: RingTensor Heatmap & Three.js 3D")

    oFig3D.subplot(1, 2, 1)
    oFig3D.setTitle("5x5 RingTensor Matrix Heatmap")
    oFig3D.heatmap(tHeat, [:cmap = "plasma"])

    oFig3D.subplot(1, 2, 2)
    oFig3D.setTitle("3D Sinc Surface (OrbitControls)")
    oFig3D.surface3d(aSurf, [:cmap = "viridis", :wireframe = true])

    cOut3 = "../outputs/demo_3d_heatmap.html"
    oFig3D.savefig(cOut3)

    if fexists(cOut3) {
        cH3 = read(cOut3)
        if substr(cH3, "three") > 0 and substr(cH3, "heatmap") > 0 and substr(cH3, "surface3d") > 0 {
            ? f"  [PASS] Exported RingTensor Heatmap + Three.js 3D Surface -> {cOut3} ({len(cH3)} bytes)"
            nPassed++
        else
            ? "  [FAIL] Missing 3D or heatmap spec in generated HTML"
        }
    else
        ? "  [FAIL] 3D/Heatmap HTML not created"
    }

    # ---------------------------------------------------------------
    # Test 6: Scatter3D API Verification
    # ---------------------------------------------------------------
    ? "Test 6: Scatter3D Point Cloud Generation..."
    oFigS3 = new MadarFigure(800, 500)
    oFigS3.suptitle("3D Spiral Scatter")
    aSX = [] aSY = [] aSZ = []
    for nK = 1 to 30 {
        nT = nK * 0.3
        aSX + (cos(nT) * 3.0)
        aSY + (sin(nT) * 3.0)
        aSZ + (nT * 0.4)
    }
    oFigS3.scatter3d(aSX, aSY, aSZ, [:color = "#38bdf8", :size = 0.22])
    cS3HTML = oFigS3.renderHTML()
    if substr(cS3HTML, "scatter3d") > 0 and substr(cS3HTML, "OrbitControls") > 0 {
        ? "  [PASS] Scatter3D rendered with Three.js OrbitControls"
        nPassed++
    else
        ? "  [FAIL] Scatter3D render mismatch"
    }

    ? "===================================================================="
    ? f"  RESULTS: {nPassed}/{nTotal} MadarPlot Tests Passed Successfully."
    ? "===================================================================="

    if nPassed < nTotal {
        bye 1
    }
}
