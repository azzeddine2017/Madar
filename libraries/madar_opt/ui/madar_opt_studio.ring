/*
* Project: MadarOpt Studio - DIOS Visual Workbench
* File: ui/madar_opt_studio.ring
* Description: Lightweight Native Desktop GUI (RingLibUI) for MadarOpt Decision Intelligence:
*   1. 2D Rectangular Nesting Visualizer (uiArea Vector Canvas)
*   2. Production Scheduling Gantt Chart (MILP + uiArea)
*   3. Supply Chain & Transportation Logistics (RingTensor Simplex)
*   4. 1D Cutting & What-If Scenario Simulation
*/

load "libui.ring"
load "madar_opt.ring"

# Resolve data path prefix regardless of working directory
cDataPrefix = "data/"
if !fexists("data/inputs/sample_orders_2d.csv") and fexists("../data/inputs/sample_orders_2d.csv") {
    cDataPrefix = "../data/"
}

# Global UI State
oMainWin        = NULL
oTab            = NULL
oDefaultFontBtn = NULL

# Tab 1: 2D Nesting State
cOrders2DPath   = cDataPrefix + "inputs/sample_orders_2d.csv"
oEntryW         = NULL
oEntryH         = NULL
oEntryKerf      = NULL
oChkRotate      = NULL
oLbl2DSheet     = NULL
oLbl2DStats     = NULL
oArea2D         = NULL
aSol2D          = []
nCurrentSheet   = 1

# Tab 2: Production Gantt State
cJobsJSONPath   = cDataPrefix + "inputs/sample_schedule.json"
oLblGanttStats  = NULL
oAreaGantt      = NULL
oTxtGantt       = NULL
aSolGantt       = []

# Tab 3: Supply Chain State
cNetJSONPath    = cDataPrefix + "inputs/sample_transport.json"
oLblTransStats  = NULL
oTxtTransport   = NULL
aSolTransport   = []

# Tab 4: 1D & What-If State
cOrders1DPath   = cDataPrefix + "inputs/sample_orders.csv"
cScenJSONPath   = cDataPrefix + "inputs/scenarios.json"
oComboMethod    = NULL
oLblWhatIfStats = NULL
oTxtWhatIf      = NULL

# Palette for 2D pieces & Gantt bars [R, G, B]
aPalette = [
    [0.23, 0.51, 0.96],  # Blue
    [0.06, 0.73, 0.51],  # Emerald
    [0.96, 0.62, 0.04],  # Amber
    [0.55, 0.36, 0.96],  # Violet
    [0.93, 0.27, 0.27],  # Red
    [0.02, 0.71, 0.83],  # Cyan
    [0.93, 0.28, 0.60],  # Pink
    [0.52, 0.80, 0.09]   # Lime
]

func main() {
    decimals(2)

    oDefaultFontBtn = uiNewFontButton()
    oMainWin = uiNewWindow("MadarOpt Studio - DIOS Industrial Decision Intelligence", 1080, 720, 1)
    uiWindowSetMargined(oMainWin, 1)
    uiWindowOnClosing(oMainWin, "onCloseApp()")

    oTab = uiNewTab()
    uiWindowSetChild(oMainWin, oTab)

    uiTabAppend(oTab, "2D Nesting Visualizer", buildTab2D())
    uiTabSetMargined(oTab, 0, 1)

    uiTabAppend(oTab, "Production Gantt (MILP)", buildTabGantt())
    uiTabSetMargined(oTab, 1, 1)

    uiTabAppend(oTab, "Supply Chain & Logistics", buildTabTransport())
    uiTabSetMargined(oTab, 2, 1)

    uiTabAppend(oTab, "1D Cutting & What-If", buildTabWhatIf())
    uiTabSetMargined(oTab, 3, 1)

    # Auto-run initial visualizations on startup
    run2DSolve()
    runGanttSolve()
    runTransportSolve()
    runWhatIfSolve()

    uiControlShow(oMainWin)
    uiMain()
}

# ===================================================================
# TAB 1: 2D RECTANGULAR NESTING VISUALIZER
# ===================================================================
func buildTab2D() {
    oVBox = uiNewVerticalBox()
    uiBoxSetPadded(oVBox, 1)

    # Controls Bar
    oHBar = uiNewHorizontalBox()
    uiBoxSetPadded(oHBar, 1)

    uiBoxAppend(oHBar, uiNewLabel("Sheet W:"), 0)
    oEntryW = uiNewEntry()
    uiEntrySetText(oEntryW, "2440")
    uiBoxAppend(oHBar, oEntryW, 0)

    uiBoxAppend(oHBar, uiNewLabel("H:"), 0)
    oEntryH = uiNewEntry()
    uiEntrySetText(oEntryH, "1220")
    uiBoxAppend(oHBar, oEntryH, 0)

    uiBoxAppend(oHBar, uiNewLabel("Kerf:"), 0)
    oEntryKerf = uiNewEntry()
    uiEntrySetText(oEntryKerf, "4")
    uiBoxAppend(oHBar, oEntryKerf, 0)

    oChkRotate = uiNewCheckbox("Allow 90 deg Rotate")
    uiCheckboxSetChecked(oChkRotate, 1)
    uiBoxAppend(oHBar, oChkRotate, 0)

    oBtnLoad2D = uiNewButton("Browse CSV...")
    uiButtonOnClicked(oBtnLoad2D, "onBrowse2D()")
    uiBoxAppend(oHBar, oBtnLoad2D, 0)

    oBtnSolve2D = uiNewButton("Optimize 2D")
    uiButtonOnClicked(oBtnSolve2D, "run2DSolve()")
    uiBoxAppend(oHBar, oBtnSolve2D, 0)

    uiBoxAppend(oVBox, oHBar, 0)

    # Sheet Navigation Bar
    oHNav = uiNewHorizontalBox()
    uiBoxSetPadded(oHNav, 1)

    oBtnPrev = uiNewButton("< Prev Sheet")
    uiButtonOnClicked(oBtnPrev, "onPrevSheet()")
    uiBoxAppend(oHNav, oBtnPrev, 0)

    oLbl2DSheet = uiNewLabel("Sheet 1 / 1")
    uiBoxAppend(oHNav, oLbl2DSheet, 0)

    oBtnNext = uiNewButton("Next Sheet >")
    uiButtonOnClicked(oBtnNext, "onNextSheet()")
    uiBoxAppend(oHNav, oBtnNext, 0)

    oLbl2DStats = uiNewLabel("Ready.")
    uiBoxAppend(oHNav, oLbl2DStats, 1)

    uiBoxAppend(oVBox, oHNav, 0)

    # Vector Canvas
    oHandler2D = uiNewAreaHandler("onDraw2D()", "", "", "", "")
    oArea2D = uiNewArea(oHandler2D)
    uiBoxAppend(oVBox, oArea2D, 1)

    return oVBox
}

func onBrowse2D() {
    cFile = uiOpenFile(oMainWin)
    if len(cFile) > 0 {
        cOrders2DPath = cFile
        run2DSolve()
    }
}

func onPrevSheet() {
    if nCurrentSheet > 1 {
        nCurrentSheet--
        update2DSheetLabel()
        uiAreaQueueRedrawAll(oArea2D)
    }
}

func onNextSheet() {
    if len(aSol2D) > 0 and nCurrentSheet < len(aSol2D[:sheets]) {
        nCurrentSheet++
        update2DSheetLabel()
        uiAreaQueueRedrawAll(oArea2D)
    }
}

func update2DSheetLabel() {
    nTot = 0
    if len(aSol2D) > 0 { nTot = len(aSol2D[:sheets]) }
    uiLabelSetText(oLbl2DSheet, f"Sheet {nCurrentSheet} / {nTot}")
}

func run2DSolve() {
    nW = 0.0 + uiEntryText(oEntryW)
    nH = 0.0 + uiEntryText(oEntryH)
    nKerf = 0.0 + uiEntryText(oEntryKerf)
    bRot = (uiCheckboxChecked(oChkRotate) = 1)

    if nW <= 0 { nW = 2440.0 }
    if nH <= 0 { nH = 1220.0 }

    oLoader = new OptDataLoader
    aPieces = oLoader.loadOrders2DCSV(cOrders2DPath)
    if len(aPieces) = 0 {
        uiLabelSetText(oLbl2DStats, "Error: No valid 2D pieces in " + cOrders2DPath)
        return
    }

    nStart = nanotime()
    aSol2D = madaropt_solve_cutting_stock_2d(nW, nH, aPieces, nKerf, bRot)
    nMs = ((nanotime() - nStart) / 1000.0) / 1000.0

    # Export layout automatically to isolated data/outputs
    oExporter = new OptPlanExporter
    oExporter.exportLayout2DCSV(aSol2D, cDataPrefix + "outputs/layout_2d.csv")
    oExporter.exportLayout2DJSON(aSol2D, cDataPrefix + "outputs/layout_2d.json")

    nCurrentSheet = 1
    update2DSheetLabel()
    uiLabelSetText(oLbl2DStats, f"Sheets Used: {aSol2D[:sheets_used]} (Theo Min: {aSol2D[:theoretical_min]}) | Waste: {aSol2D[:waste_percentage]}% | Time: {nMs} ms")
    uiAreaQueueRedrawAll(oArea2D)
}

func onDraw2D() {
    nAreaW = uiEventAreaWidth()
    nAreaH = uiEventAreaHeight()
    oCtx = uiEventContext()

    # Background
    drawFilledRect(oCtx, 0, 0, nAreaW, nAreaH, 0.95, 0.96, 0.98, 1.0)

    if len(aSol2D) = 0 or len(aSol2D[:sheets]) = 0 {
        return
    }

    nSheetW = 0.0 + uiEntryText(oEntryW)
    nSheetH = 0.0 + uiEntryText(oEntryH)
    if nSheetW <= 0 { nSheetW = 2440.0 }
    if nSheetH <= 0 { nSheetH = 1220.0 }

    nPad = 30.0
    nAvailW = nAreaW - (2.0 * nPad)
    nAvailH = nAreaH - (2.0 * nPad)
    if nAvailW <= 10 or nAvailH <= 10 { return }

    nScaleX = nAvailW / nSheetW
    nScaleY = nAvailH / nSheetH
    nScale = nScaleX
    if nScaleY < nScale { nScale = nScaleY }

    nDrawSheetW = nSheetW * nScale
    nDrawSheetH = nSheetH * nScale
    nOffX = (nAreaW - nDrawSheetW) / 2.0
    nOffY = (nAreaH - nDrawSheetH) / 2.0

    # Draw Raw Stock Sheet (Scrap background)
    drawFilledRect(oCtx, nOffX, nOffY, nDrawSheetW, nDrawSheetH, 0.85, 0.87, 0.90, 1.0)
    drawStrokedRect(oCtx, nOffX, nOffY, nDrawSheetW, nDrawSheetH, 0.20, 0.25, 0.33, 2.0)

    sheet = aSol2D[:sheets][nCurrentSheet]
    aPlacements = sheet[:placements]
    nPlCount = len(aPlacements)

    for nP = 1 to nPlCount {
        pl = aPlacements[nP]
        nColIdx = ((nP - 1) % len(aPalette)) + 1
        aRGB = aPalette[nColIdx]

        nX = nOffX + (pl[:x] * nScale)
        nY = nOffY + (pl[:y] * nScale)
        nW = pl[:w] * nScale
        nH = pl[:h] * nScale

        drawFilledRect(oCtx, nX, nY, nW, nH, aRGB[1], aRGB[2], aRGB[3], 0.85)
        drawStrokedRect(oCtx, nX, nY, nW, nH, 0.10, 0.12, 0.16, 1.5)

        if nW > 35 and nH > 18 {
            cRotTag = ""
            if pl[:rotated] { cRotTag = " [R]" }
            cLabel = f"{pl[:id]}{cRotTag}" + nl + f"{floor(pl[:w])}x{floor(pl[:h])}"
            drawCanvasText(oCtx, cLabel, nX + 4, nY + 4, nW - 8, 9)
        }
    }
}

# ===================================================================
# TAB 2: PRODUCTION SCHEDULING & GANTT CHART (MILP)
# ===================================================================
func buildTabGantt() {
    oVBox = uiNewVerticalBox()
    uiBoxSetPadded(oVBox, 1)

    oHBar = uiNewHorizontalBox()
    uiBoxSetPadded(oHBar, 1)

    oBtnBrowseSched = uiNewButton("Browse Jobs JSON...")
    uiButtonOnClicked(oBtnBrowseSched, "onBrowseGantt()")
    uiBoxAppend(oHBar, oBtnBrowseSched, 0)

    oBtnSolveSched = uiNewButton("Optimize Schedule (MILP)")
    uiButtonOnClicked(oBtnSolveSched, "runGanttSolve()")
    uiBoxAppend(oHBar, oBtnSolveSched, 0)

    oLblGanttStats = uiNewLabel("Ready.")
    uiBoxAppend(oHBar, oLblGanttStats, 1)

    uiBoxAppend(oVBox, oHBar, 0)

    oHandlerGantt = uiNewAreaHandler("onDrawGantt()", "", "", "", "")
    oAreaGantt = uiNewArea(oHandlerGantt)
    uiBoxAppend(oVBox, oAreaGantt, 1)

    oTxtGantt = uiNewNonWrappingMultilineEntry()
    uiMultilineEntrySetReadOnly(oTxtGantt, 1)
    uiBoxAppend(oVBox, oTxtGantt, 1)

    return oVBox
}

func onBrowseGantt() {
    cFile = uiOpenFile(oMainWin)
    if len(cFile) > 0 {
        cJobsJSONPath = cFile
        runGanttSolve()
    }
}

func runGanttSolve() {
    oLoader = new OptDataLoader
    aData = oLoader.loadScheduleJSON(cJobsJSONPath)
    if len(aData) = 0 or len(aData[:jobs]) = 0 {
        uiLabelSetText(oLblGanttStats, "Error: Invalid schedule JSON")
        return
    }

    aSolGantt = madaropt_solve_scheduling(aData[:jobs], aData[:horizon_slots], aData[:capacity_per_slot])
    if aSolGantt[:status] != OPT_OPTIMAL {
        uiLabelSetText(oLblGanttStats, "Infeasible: " + aSolGantt[:message])
        return
    }

    oExporter = new OptPlanExporter
    oExporter.exportScheduleCSV(aSolGantt, cDataPrefix + "outputs/schedule_plan.csv")
    oExporter.exportScheduleJSON(aSolGantt, cDataPrefix + "outputs/schedule_plan.json")

    uiLabelSetText(oLblGanttStats, f"{aData[:project]} | Makespan: {aSolGantt[:makespan]}/{aSolGantt[:horizon_slots]} | Util: {aSolGantt[:utilization_pct]}% | Latency: {aSolGantt[:latency_ms]} ms")

    cReport = "Job ID           | Start | End | Duration | Resources | Priority" + nl
    cReport += "------------------------------------------------------------------" + nl
    for s in aSolGantt[:schedule] {
        cReport += f"{padStr(s[:id], 16)} | {padStr(''+s[:start_slot], 5)} | {padStr(''+s[:end_slot], 3)} | {padStr(''+s[:duration], 8)} | {padStr(''+s[:resource_req], 9)} | {s[:priority]}" + nl
    }
    uiMultilineEntrySetText(oTxtGantt, cReport)
    uiAreaQueueRedrawAll(oAreaGantt)
}

func onDrawGantt() {
    nAreaW = uiEventAreaWidth()
    nAreaH = uiEventAreaHeight()
    oCtx = uiEventContext()

    drawFilledRect(oCtx, 0, 0, nAreaW, nAreaH, 0.97, 0.98, 0.99, 1.0)

    if len(aSolGantt) = 0 or aSolGantt[:status] != OPT_OPTIMAL {
        return
    }

    aSched = aSolGantt[:schedule]
    nJobs = len(aSched)
    nHorizon = aSolGantt[:horizon_slots]
    if nJobs = 0 or nHorizon <= 0 { return }

    nLeftMargin = 120.0
    nTopMargin  = 35.0
    nChartW = nAreaW - nLeftMargin - 30.0
    nChartH = nAreaH - nTopMargin - 20.0
    if nChartW <= 40 or nChartH <= 40 { return }

    nSlotW = nChartW / nHorizon
    nRowH  = nChartH / nJobs
    if nRowH > 40.0 { nRowH = 40.0 }

    # Draw vertical time slot grid lines & headers
    for nT = 1 to nHorizon {
        nX = nLeftMargin + ((nT - 1) * nSlotW)
        drawLine(oCtx, nX, nTopMargin, nX, nTopMargin + (nJobs * nRowH), 0.82, 0.85, 0.88, 1.0)
        drawCanvasText(oCtx, f"T{nT}", nX + 4, 10, nSlotW - 4, 9)
    }
    drawLine(oCtx, nLeftMargin + nChartW, nTopMargin, nLeftMargin + nChartW, nTopMargin + (nJobs * nRowH), 0.82, 0.85, 0.88, 1.0)

    # Draw Gantt Bars
    for nJ = 1 to nJobs {
        s = aSched[nJ]
        nY = nTopMargin + ((nJ - 1) * nRowH) + 4.0
        nBarH = nRowH - 8.0

        drawCanvasText(oCtx, s[:id], 10, nY + 2, nLeftMargin - 16, 9)

        nBarX = nLeftMargin + ((s[:start_slot] - 1) * nSlotW)
        nBarW = s[:duration] * nSlotW

        nColIdx = ((nJ - 1) % len(aPalette)) + 1
        aRGB = aPalette[nColIdx]

        drawFilledRect(oCtx, nBarX, nY, nBarW, nBarH, aRGB[1], aRGB[2], aRGB[3], 0.90)
        drawStrokedRect(oCtx, nBarX, nY, nBarW, nBarH, 0.15, 0.18, 0.24, 1.2)
        drawCanvasText(oCtx, f"[{s[:start_slot]}..{s[:end_slot]}]", nBarX + 5, nY + 2, nBarW - 6, 8)
    }
}

# ===================================================================
# TAB 3: SUPPLY CHAIN & TRANSPORTATION LOGISTICS
# ===================================================================
func buildTabTransport() {
    oVBox = uiNewVerticalBox()
    uiBoxSetPadded(oVBox, 1)

    oHBar = uiNewHorizontalBox()
    uiBoxSetPadded(oHBar, 1)

    oBtnBrowseTrans = uiNewButton("Browse Network JSON...")
    uiButtonOnClicked(oBtnBrowseTrans, "onBrowseTransport()")
    uiBoxAppend(oHBar, oBtnBrowseTrans, 0)

    oBtnSolveTrans = uiNewButton("Optimize Logistics (Tensor Simplex)")
    uiButtonOnClicked(oBtnSolveTrans, "runTransportSolve()")
    uiBoxAppend(oHBar, oBtnSolveTrans, 0)

    oLblTransStats = uiNewLabel("Ready.")
    uiBoxAppend(oHBar, oLblTransStats, 1)

    uiBoxAppend(oVBox, oHBar, 0)

    oTxtTransport = uiNewNonWrappingMultilineEntry()
    uiMultilineEntrySetReadOnly(oTxtTransport, 1)
    uiBoxAppend(oVBox, oTxtTransport, 1)

    return oVBox
}

func onBrowseTransport() {
    cFile = uiOpenFile(oMainWin)
    if len(cFile) > 0 {
        cNetJSONPath = cFile
        runTransportSolve()
    }
}

func runTransportSolve() {
    oLoader = new OptDataLoader
    aNet = oLoader.loadTransportJSON(cNetJSONPath)
    if len(aNet) = 0 or len(aNet[:sources]) = 0 {
        uiLabelSetText(oLblTransStats, "Error: Invalid transport network JSON")
        return
    }

    oProb = new TransportationNetwork(aNet[:sources], aNet[:destinations], aNet[:cost_matrix])
    if len(aNet[:capacity_matrix]) > 0 {
        oProb.setRouteCapacities(aNet[:capacity_matrix])
    }
    aSolTransport = oProb.solve(false)

    if aSolTransport[:status] != OPT_OPTIMAL {
        uiLabelSetText(oLblTransStats, "Failed: " + aSolTransport[:message])
        return
    }

    oExporter = new OptPlanExporter
    oExporter.exportTransportCSV(aSolTransport, cDataPrefix + "outputs/transport_plan.csv")
    oExporter.exportTransportJSON(aSolTransport, cDataPrefix + "outputs/transport_plan.json")

    uiLabelSetText(oLblTransStats, f"{aNet[:project]} | Optimal Cost: ${aSolTransport[:total_cost]} | Shipped: {aSolTransport[:total_shipped]} | Latency: {aSolTransport[:latency_ms]} ms")

    cReport = "From Source      | To Destination   | Quantity   | Unit Cost | Route Cost" + nl
    cReport += "---------------------------------------------------------------------------" + nl
    for r in aSolTransport[:routes] {
        cReport += f"{padStr(r[:from], 16)} | {padStr(r[:to], 16)} | {padStr(''+r[:qty], 10)} | ${padStr(''+r[:unit_cost], 8)} | ${r[:route_cost]}" + nl
    }
    cReport += nl + "Source Utilization:" + nl
    cReport += "---------------------------------------------------------------------------" + nl
    for u in aSolTransport[:source_utilization] {
        cReport += f"{padStr(u[:id], 16)} | Shipped: {u[:shipped]} / {u[:supply]} ({u[:utilization]}%)" + nl
    }

    uiMultilineEntrySetText(oTxtTransport, cReport)
}

# ===================================================================
# TAB 4: 1D CUTTING & WHAT-IF SCENARIO SIMULATION
# ===================================================================
func buildTabWhatIf() {
    oVBox = uiNewVerticalBox()
    uiBoxSetPadded(oVBox, 1)

    oHBar = uiNewHorizontalBox()
    uiBoxSetPadded(oHBar, 1)

    uiBoxAppend(oHBar, uiNewLabel("Solver:"), 0)
    oComboMethod = uiNewCombobox()
    uiComboboxAppend(oComboMethod, "BFD")
    uiComboboxAppend(oComboMethod, "FFD")
    uiComboboxAppend(oComboMethod, "GA")
    uiComboboxSetSelected(oComboMethod, 0)
    uiBoxAppend(oHBar, oComboMethod, 0)

    oBtnRunWhatIf = uiNewButton("Run What-If Simulation")
    uiButtonOnClicked(oBtnRunWhatIf, "runWhatIfSolve()")
    uiBoxAppend(oHBar, oBtnRunWhatIf, 0)

    oLblWhatIfStats = uiNewLabel("Ready.")
    uiBoxAppend(oHBar, oLblWhatIfStats, 1)

    uiBoxAppend(oVBox, oHBar, 0)

    oTxtWhatIf = uiNewNonWrappingMultilineEntry()
    uiMultilineEntrySetReadOnly(oTxtWhatIf, 1)
    uiBoxAppend(oVBox, oTxtWhatIf, 1)

    return oVBox
}

func runWhatIfSolve() {
    aMethods = ["BFD", "FFD", "GA"]
    nIdx = uiComboboxSelected(oComboMethod) + 1
    if nIdx < 1 or nIdx > 3 { nIdx = 1 }
    cMethod = aMethods[nIdx]

    oLoader = new OptDataLoader
    aDemands = oLoader.loadOrdersCSV(cOrders1DPath)
    if len(aDemands) = 0 {
        uiLabelSetText(oLblWhatIfStats, "Error: Could not load " + cOrders1DPath)
        return
    }

    oEngine = new OptScenarioEngine
    nStart = nanotime()
    aMatrix = oEngine.simulate(aDemands, cScenJSONPath, cMethod)
    nMs = ((nanotime() - nStart) / 1000.0) / 1000.0

    if len(aMatrix) = 0 {
        uiLabelSetText(oLblWhatIfStats, "Error running What-If simulation")
        return
    }

    oReporter = new OptDecisionReporter
    oReporter.exportComparisonCSV(aMatrix, cDataPrefix + "outputs/scenario_comparison.csv")
    oReporter.exportExecutiveBriefJSON(aMatrix, cDataPrefix + "outputs/executive_decision_brief.json")

    uiLabelSetText(oLblWhatIfStats, f"Winner: {aMatrix[:recommended_winner]} | Cheapest: {aMatrix[:cheapest_scenario]} | Greenest: {aMatrix[:greenest_scenario]} | Time: {nMs} ms")

    cReport = "Scenario ID          | Stock(mm) | Bars | Waste(%) | Total Cost | Status" + nl
    cReport += "--------------------------------------------------------------------------------" + nl
    for e in aMatrix[:evaluations] {
        cStatus = "Alternative"
        if e[:id] = aMatrix[:recommended_winner] { cStatus = "* WINNER" }
        cReport += f"{padStr(e[:id], 20)} | {padStr(''+e[:stock_length_mm], 9)} | {padStr(''+e[:bars_used], 4)} | {padStr(''+e[:waste_percentage]+'%', 8)} | ${padStr(''+e[:total_cost_usd], 9)} | {cStatus}" + nl
    }
    uiMultilineEntrySetText(oTxtWhatIf, cReport)
}

# ===================================================================
# VECTOR DRAWING & UTILITY HELPERS
# ===================================================================
func drawFilledRect(oCtx, nX, nY, nW, nH, r, g, b, a) {
    oBrush = new_uiDrawBrush()
    uicrsourcergba(oBrush, r, g, b, a)
    oPath = uiDrawNewPath(uiDrawFillModeWinding)
    uiDrawPathAddRectangle(oPath, nX, nY, nW, nH)
    uiDrawPathEnd(oPath)
    uiDrawFill(oCtx, oPath, oBrush)
    uiDrawFreePath(oPath)
}

func drawStrokedRect(oCtx, nX, nY, nW, nH, r, g, b, nThickness) {
    oBrush = new_uiDrawBrush()
    uicrsourcergba(oBrush, r, g, b, 1.0)
    oSP = new_uiDrawStrokeParams()
    set_uiDrawStrokeParams_Cap(oSP, uiDrawLineCapFlat)
    set_uiDrawStrokeParams_Join(oSP, uiDrawLineJoinMiter)
    set_uiDrawStrokeParams_MiterLimit(oSP, uiDrawDefaultMiterLimit)
    set_uiDrawStrokeParams_NumDashes(oSP, 0)
    set_uiDrawStrokeParams_DashPhase(oSP, 0)
    set_uiDrawStrokeParams_Thickness(oSP, nThickness)

    oPath = uiDrawNewPath(uiDrawFillModeWinding)
    uiDrawPathAddRectangle(oPath, nX, nY, nW, nH)
    uiDrawPathEnd(oPath)
    uiDrawStroke(oCtx, oPath, oBrush, oSP)
    uiDrawFreePath(oPath)
}

func drawLine(oCtx, x1, y1, x2, y2, r, g, b, nThickness) {
    oBrush = new_uiDrawBrush()
    uicrsourcergba(oBrush, r, g, b, 1.0)
    oSP = new_uiDrawStrokeParams()
    set_uiDrawStrokeParams_Cap(oSP, uiDrawLineCapFlat)
    set_uiDrawStrokeParams_Join(oSP, uiDrawLineJoinMiter)
    set_uiDrawStrokeParams_MiterLimit(oSP, uiDrawDefaultMiterLimit)
    set_uiDrawStrokeParams_NumDashes(oSP, 0)
    set_uiDrawStrokeParams_DashPhase(oSP, 0)
    set_uiDrawStrokeParams_Thickness(oSP, nThickness)

    oPath = uiDrawNewPath(uiDrawFillModeWinding)
    uiDrawPathNewFigure(oPath, x1, y1)
    uiDrawPathLineTo(oPath, x2, y2)
    uiDrawPathEnd(oPath)
    uiDrawStroke(oCtx, oPath, oBrush, oSP)
    uiDrawFreePath(oPath)
}

func drawCanvasText(oCtx, cText, nX, nY, nWidth, nSize) {
    oAttrStr = uiNewAttributedString(cText)
    nLen = uiAttributedStringLen(oAttrStr)
    if nLen > 0 {
        oSizeAttr = uiNewSizeAttribute(nSize)
        uiAttributedStringSetAttribute(oAttrStr, oSizeAttr, 0, nLen)
    }

    oFont = new_uiFontDescriptor()
    uiFontButtonFont(oDefaultFontBtn, oFont)

    oParams = new_uiDrawTextLayoutParams()
    set_uiDrawTextLayoutParams_String(oParams, oAttrStr)
    set_uiDrawTextLayoutParams_DefaultFont(oParams, oFont)
    set_uiDrawTextLayoutParams_Width(oParams, nWidth)
    set_uiDrawTextLayoutParams_Align(oParams, uiDrawTextAlignLeft)

    oLayout = uiDrawNewTextLayout(oParams)
    uiDrawText(oCtx, oLayout, nX, nY)
    uiDrawFreeTextLayout(oLayout)
    uiFreeFontButtonFont(oFont)
    uiFreeAttributedString(oAttrStr)
}

func padStr(cVal, nLen) {
    cOut = "" + cVal
    while len(cOut) < nLen {
        cOut += " "
    }
    return cOut
}

func onCloseApp() {
    uiQuit()
    return 1
}
