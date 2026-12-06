/*
* Project: MadarPlot - Interactive Scientific Plotting Library for Madar
* Module: Core - Scale, Nice Ticks & RingTensor Adapter
* Description: Implements Heckbert's Nice Numbers algorithm for axis ticks,
* histogram binning, and seamless RingTensor-to-List extraction.
*/

class MadarScaleEngine

    /*
    * Function: toList
    * Description: Converts RingTensor or Ring List into a flat numeric Ring List.
    */
    func toList(xData) {
        if istensor(xData) {
            return tensor_to_list(xData)
        }
        if isList(xData) {
            return xData
        }
        return []
    }

    /*
    * Function: minMax
    * Description: Returns [nMin, nMax] of a numeric list.
    */
    func minMax(aVals) {
        if len(aVals) = 0 {
            return [0.0, 1.0]
        }
        nMin = 0.0 + aVals[1]
        nMax = 0.0 + aVals[1]
        for v in aVals {
            nv = 0.0 + v
            if nv < nMin { nMin = nv }
            if nv > nMax { nMax = nv }
        }
        if fabs(nMax - nMin) < 0.000001 {
            nMin -= 1.0
            nMax += 1.0
        }
        return [nMin, nMax]
    }

    /*
    * Function: niceNumber
    * Description: Heckbert's nice number rounding (1, 2, 5 * 10^k).
    */
    func niceNumber(nRange, bRound) {
        if nRange <= 0.0 { return 1.0 }
        nExp = floor(log(nRange) / log(10.0))
        nFrac = nRange / pow(10.0, nExp)

        nNice = 10.0
        if bRound {
            if nFrac < 1.5 {
                nNice = 1.0
            elseif nFrac < 3.0
                nNice = 2.0
            elseif nFrac < 7.0
                nNice = 5.0
            else
                nNice = 10.0
            }
        else
            if nFrac <= 1.0 {
                nNice = 1.0
            elseif nFrac <= 2.0
                nNice = 2.0
            elseif nFrac <= 5.0
                nNice = 5.0
            else
                nNice = 10.0
            }
        }
        return nNice * pow(10.0, nExp)
    }

    /*
    * Function: niceTicks
    * Description: Generates clean human-readable axis ticks [:min, :max, :step, :ticks].
    */
    func niceTicks(nMin, nMax, nMaxTicks) {
        if nMaxTicks < 2 { nMaxTicks = 5 }
        nRange = niceNumber(nMax - nMin, false)
        nTickSpacing = niceNumber(nRange / (nMaxTicks - 1), true)
        nNiceMin = floor(nMin / nTickSpacing) * nTickSpacing
        nNiceMax = ceil(nMax / nTickSpacing) * nTickSpacing

        aTicks = []
        nCur = nNiceMin
        nLimit = nNiceMax + (0.5 * nTickSpacing)
        while nCur <= nLimit {
            aTicks + nCur
            nCur += nTickSpacing
        }

        return [
            :min   = nNiceMin,
            :max   = nNiceMax,
            :step  = nTickSpacing,
            :ticks = aTicks
        ]
    }

    /*
    * Function: computeHistogram
    * Description: Bins continuous numeric data into nBins buckets.
    * Outputs: [:edges, :centers, :counts, :bin_width]
    */
    func computeHistogram(xData, nBins) {
        aVals = toList(xData)
        if len(aVals) = 0 {
            return [:edges = [], :centers = [], :counts = [], :bin_width = 1.0]
        }
        if nBins < 1 { nBins = 10 }

        aBounds = minMax(aVals)
        nMin = aBounds[1]
        nMax = aBounds[2]
        nWidth = (nMax - nMin) / nBins
        if nWidth <= 0.0 { nWidth = 1.0 }

        aCounts = []
        for nB = 1 to nBins {
            aCounts + 0
        }

        for v in aVals {
            nv = 0.0 + v
            nIdx = floor((nv - nMin) / nWidth) + 1
            if nIdx < 1 { nIdx = 1 }
            if nIdx > nBins { nIdx = nBins }
            aCounts[nIdx] = aCounts[nIdx] + 1
        }

        aEdges = []
        aCenters = []
        for nB = 0 to nBins {
            aEdges + (nMin + nB * nWidth)
        }
        for nB = 1 to nBins {
            aCenters + (nMin + (nB - 0.5) * nWidth)
        }

        return [
            :edges     = aEdges,
            :centers   = aCenters,
            :counts    = aCounts,
            :bin_width = nWidth
        ]
    }

    /*
    * Function: toMatrix2D
    * Description: Converts a 2D RingTensor or 2D List into [:matrix, :rows, :cols, :min, :max].
    */
    func toMatrix2D(xMat) {
        aMat = []
        nRows = 0
        nCols = 0
        nMin = 999999999.0
        nMax = -999999999.0

        if istensor(xMat) {
            aShape = tensor_shape(xMat)
            if len(aShape) >= 2 {
                nRows = aShape[1]
                nCols = aShape[2]
                for nR = 1 to nRows {
                    aRow = []
                    for nC = 1 to nCols {
                        nVal = 0.0 + tensor_get(xMat, nR, nC)
                        if nVal < nMin { nMin = nVal }
                        if nVal > nMax { nMax = nVal }
                        aRow + nVal
                    }
                    aMat + aRow
                }
            }
        elseif isList(xMat) and len(xMat) > 0
            nRows = len(xMat)
            if isList(xMat[1]) {
                nCols = len(xMat[1])
                for nR = 1 to nRows {
                    aRow = []
                    for nC = 1 to nCols {
                        nVal = 0.0 + xMat[nR][nC]
                        if nVal < nMin { nMin = nVal }
                        if nVal > nMax { nMax = nVal }
                        aRow + nVal
                    }
                    aMat + aRow
                }
            }
        }

        if nRows = 0 or nCols = 0 {
            nMin = 0.0
            nMax = 1.0
        elseif fabs(nMax - nMin) < 0.000001
            nMax = nMin + 1.0
        }

        return [
            :matrix = aMat,
            :rows   = nRows,
            :cols   = nCols,
            :min    = nMin,
            :max    = nMax
        ]
    }

