/*
* Project: MadarPlot - Interactive Scientific Plotting Library for Madar
* Module: Core - Axes Container
* Description: Represents a single coordinate system (subplot) holding 2D series
* (line, scatter, bar, hist), labels, limits, legend, and grid settings.
*/

class MadarAxes

    cTitle    = ""
    cXLabel   = ""
    cYLabel   = ""
    bGrid     = true
    bLegend   = true
    aXLim     = []      # [xmin, xmax] optional override
    aYLim     = []      # [ymin, ymax] optional override
    aSeries   = []      # List of series maps
    oScaler   = NULL

    # Matplotlib classic tab10 palette
    aPalette  = [
        "#1f77b4", "#ff7f0e", "#2ca02c", "#d62728", "#9467bd",
        "#8c564b", "#e377c2", "#7f7f7f", "#bcbd22", "#17becf"
    ]

    func init() {
        oScaler = new MadarScaleEngine
        return self
    }

    func setTitle(cText) { cTitle = "" + cText; return self }
    func setXLabel(cText) { cXLabel = "" + cText; return self }
    func setYLabel(cText) { cYLabel = "" + cText; return self }
    func setGrid(bEnable) { bGrid = bEnable; return self }
    func setLegend(bEnable) { bLegend = bEnable; return self }
    func setXLim(nMin, nMax) { aXLim = [0.0 + nMin, 0.0 + nMax]; return self }
    func setYLim(nMin, nMax) { aYLim = [0.0 + nMin, 0.0 + nMax]; return self }

    /*
    * Function: plot
    * Description: Adds a 2D continuous line series (supports RingTensor or List).
    */
    func plot(xData, yData, aOpts) {
        aX = oScaler.toList(xData)
        aY = oScaler.toList(yData)
        if len(aY) = 0 and len(aX) > 0 {
            # Single-argument style: plot(y) -> x = 1..N
            aY = aX
            aX = []
            for nI = 1 to len(aY) { aX + (0.0 + nI) }
        }

        cColor = optGet(aOpts, :color, nextColor())
        cLabel = optGet(aOpts, :label, f"Series {len(aSeries) + 1}")
        nWidth = 0.0 + optGet(aOpts, :linewidth, 2.2)
        cStyle = optGet(aOpts, :style, "solid") # "solid" or "dashed"

        aSeries + [
            :type      = "line",
            :x         = aX,
            :y         = aY,
            :color     = cColor,
            :label     = cLabel,
            :linewidth = nWidth,
            :style     = cStyle
        ]
        return self
    }

    /*
    * Function: scatter
    * Description: Adds a 2D scatter point series (supports RingTensor or List).
    */
    func scatter(xData, yData, aOpts) {
        aX = oScaler.toList(xData)
        aY = oScaler.toList(yData)

        cColor = optGet(aOpts, :color, nextColor())
        cLabel = optGet(aOpts, :label, f"Scatter {len(aSeries) + 1}")
        nSize  = 0.0 + optGet(aOpts, :size, 5.0)
        nAlpha = 0.0 + optGet(aOpts, :alpha, 0.85)

        aSeries + [
            :type   = "scatter",
            :x      = aX,
            :y      = aY,
            :color  = cColor,
            :label  = cLabel,
            :size   = nSize,
            :alpha  = nAlpha
        ]
        return self
    }

    /*
    * Function: bar
    * Description: Adds a categorical bar chart series.
    */
    func bar(aLabels, yData, aOpts) {
        aY = oScaler.toList(yData)
        cColor = optGet(aOpts, :color, nextColor())
        cLabel = optGet(aOpts, :label, f"Bar {len(aSeries) + 1}")

        aXIdx = []
        for nI = 1 to len(aY) {
            aXIdx + (0.0 + nI)
        }

        aSeries + [
            :type   = "bar",
            :labels = aLabels,
            :x      = aXIdx,
            :y      = aY,
            :color  = cColor,
            :label  = cLabel
        ]
        return self
    }

    /*
    * Function: hist
    * Description: Computes histogram bins and adds a bar-like density/count series.
    */
    func hist(xData, nBins, aOpts) {
        aHist = oScaler.computeHistogram(xData, nBins)
        cColor = optGet(aOpts, :color, nextColor())
        cLabel = optGet(aOpts, :label, f"Hist {len(aSeries) + 1}")

        aSeries + [
            :type      = "hist",
            :x         = aHist[:centers],
            :y         = aHist[:counts],
            :edges     = aHist[:edges],
            :bin_width = aHist[:bin_width],
            :color     = cColor,
            :label     = cLabel
        ]
        return self
    }

    /*
    * Function: heatmap
    * Description: Adds a 2D Heatmap from a 2D RingTensor or 2D Ring List.
    */
    func heatmap(xMat, aOpts) {
        aM = oScaler.toMatrix2D(xMat)
        cCmap    = optGet(aOpts, :cmap, "viridis")
        aXLabels = optGet(aOpts, :xlabels, [])
        aYLabels = optGet(aOpts, :ylabels, [])

        aSeries + [
            :type    = "heatmap",
            :matrix  = aM[:matrix],
            :rows    = aM[:rows],
            :cols    = aM[:cols],
            :zmin    = aM[:min],
            :zmax    = aM[:max],
            :cmap    = cCmap,
            :xlabels = aXLabels,
            :ylabels = aYLabels,
            :x       = [0.5, aM[:cols] + 0.5],
            :y       = [0.5, aM[:rows] + 0.5]
        ]
        return self
    }

    /*
    * Function: surface3d
    * Description: Adds a 3D surface heightmap (supports 2D RingTensor or 2D List).
    */
    func surface3d(xMat, aOpts) {
        aM = oScaler.toMatrix2D(xMat)
        bWire = optGet(aOpts, :wireframe, true)
        cCmap = optGet(aOpts, :cmap, "viridis")

        aSeries + [
            :type      = "surface3d",
            :matrix    = aM[:matrix],
            :rows      = aM[:rows],
            :cols      = aM[:cols],
            :zmin      = aM[:min],
            :zmax      = aM[:max],
            :wireframe = bWire,
            :cmap      = cCmap,
            :x         = [1.0, aM[:cols]],
            :y         = [1.0, aM[:rows]]
        ]
        return self
    }

    /*
    * Function: scatter3d
    * Description: Adds a 3D scatter point cloud (supports RingTensor or List).
    */
    func scatter3d(xData, yData, zData, aOpts) {
        aX = oScaler.toList(xData)
        aY = oScaler.toList(yData)
        aZ = oScaler.toList(zData)
        cColor = optGet(aOpts, :color, nextColor())
        nSize  = 0.0 + optGet(aOpts, :size, 0.18)
        cLabel = optGet(aOpts, :label, f"Scatter3D {len(aSeries) + 1}")

        aSeries + [
            :type  = "scatter3d",
            :x     = aX,
            :y     = aY,
            :z     = aZ,
            :color = cColor,
            :size  = nSize,
            :label = cLabel
        ]
        return self
    }

    /*
    * Function: buildSpec
    * Description: Computes nice axis limits & ticks and returns structured spec map.
    */
    func buildSpec() {
        bCategorical = false
        bIs3D = false
        bIsHeatmap = false
        aCatLabels = []
        aAllX = []
        aAllY = []

        for s in aSeries {
            if s[:type] = "surface3d" or s[:type] = "scatter3d" {
                bIs3D = true
            elseif s[:type] = "heatmap"
                bIsHeatmap = true
            elseif s[:type] = "bar"
                bCategorical = true
                aCatLabels = s[:labels]
                aAllY + 0.0
            elseif s[:type] = "hist"
                aAllY + 0.0
                for e in s[:edges] { aAllX + e }
            }
            for vx in s[:x] { aAllX + (0.0 + vx) }
            for vy in s[:y] { aAllY + (0.0 + vy) }
        }

        aXBounds = oScaler.minMax(aAllX)
        aYBounds = oScaler.minMax(aAllY)

        if len(aXLim) = 2 { aXBounds = aXLim }
        if len(aYLim) = 2 { aYBounds = aYLim }

        if bCategorical {
            aXBounds = [0.4, len(aCatLabels) + 0.6]
        }

        aXTicks = oScaler.niceTicks(aXBounds[1], aXBounds[2], 6)
        aYTicks = oScaler.niceTicks(aYBounds[1], aYBounds[2], 6)

        if bCategorical {
            aXTicks[:min] = 0.4
            aXTicks[:max] = len(aCatLabels) + 0.6
        }

        return [
            :title       = cTitle,
            :xlabel      = cXLabel,
            :ylabel      = cYLabel,
            :grid        = bGrid,
            :legend      = bLegend,
            :is_3d       = bIs3D,
            :is_heatmap  = bIsHeatmap,
            :categorical = bCategorical,
            :categories  = aCatLabels,
            :xticks      = aXTicks,
            :yticks      = aYTicks,
            :series      = aSeries
        ]
    }

    private

    func nextColor() {
        nIdx = (len(aSeries) % len(aPalette)) + 1
        return aPalette[nIdx]
    }

    func optGet(aOpts, cKey, defaultVal) {
        if !isList(aOpts) { return defaultVal }
        if aOpts[cKey] != NULL {
            return aOpts[cKey]
        }
        return defaultVal
    }

