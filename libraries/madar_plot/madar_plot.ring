/*
* Project: MadarPlot - Interactive Scientific Plotting Library for Madar
* File: madar_plot.ring
* Description: Central loader and Matplotlib-style procedural + OOP API.
* Powered by HTMLLib (HTMLWriter) and RingTensor.
*/

load "core/scale_engine.ring"
load "core/axes.ring"
load "core/figure.ring"
load "core/live_server.ring"

_oMadarCurrentFig = NULL

func madarplot_version() {
    return "0.1.0-alpha"
}

func plt_figure(nW, nH, cTitle) {
    _oMadarCurrentFig = new MadarFigure(nW, nH)
    if len(cTitle) > 0 {
        _oMadarCurrentFig.suptitle(cTitle)
    }
    return _oMadarCurrentFig
}

func plt_ensure_fig() {
    if _oMadarCurrentFig = NULL {
        _oMadarCurrentFig = new MadarFigure(1040, 620)
    }
    return _oMadarCurrentFig
}

func plt_subplot(nRows, nCols, nIdx) {
    return plt_ensure_fig().subplot(nRows, nCols, nIdx)
}

func plt_plot(xData, yData, aOpts) {
    return plt_ensure_fig().gca().plot(xData, yData, aOpts)
}

func plt_scatter(xData, yData, aOpts) {
    return plt_ensure_fig().gca().scatter(xData, yData, aOpts)
}

func plt_bar(aLabels, yData, aOpts) {
    return plt_ensure_fig().gca().bar(aLabels, yData, aOpts)
}

func plt_hist(xData, nBins, aOpts) {
    return plt_ensure_fig().gca().hist(xData, nBins, aOpts)
}

func plt_heatmap(xMat, aOpts) {
    return plt_ensure_fig().gca().heatmap(xMat, aOpts)
}

func plt_surface3d(xMat, aOpts) {
    return plt_ensure_fig().gca().surface3d(xMat, aOpts)
}

func plt_scatter3d(xData, yData, zData, aOpts) {
    return plt_ensure_fig().gca().scatter3d(xData, yData, zData, aOpts)
}

func plt_serve(nPort) {
    cHTML = plt_ensure_fig().renderHTML()
    madarplot_serve_html(cHTML, nPort)
}

func plt_title(cText) {
    return plt_ensure_fig().gca().setTitle(cText)
}

func plt_xlabel(cText) {
    return plt_ensure_fig().gca().setXLabel(cText)
}

func plt_ylabel(cText) {
    return plt_ensure_fig().gca().setYLabel(cText)
}

func plt_grid(bEnable) {
    return plt_ensure_fig().gca().setGrid(bEnable)
}

func plt_legend(bEnable) {
    return plt_ensure_fig().gca().setLegend(bEnable)
}

func plt_savefig(cPath) {
    return plt_ensure_fig().savefig(cPath)
}

func plt_show(cPath) {
    return plt_ensure_fig().show(cPath)
}

