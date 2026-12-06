/*
* Project: MadarPlot - Live HTTPLib Preview Server
* Module: Core - Live Server
* Description: Serves any rendered MadarFigure over HTTP using Ring's httplib.
*/

load "httplib.ring"

_cMadarPlotLiveHTML = ""
_oMadarPlotServer   = NULL

func madarplot_serve_html(cHTML, nPort) {
    if nPort <= 0 { nPort = 8095 }
    _cMadarPlotLiveHTML = cHTML
    _oMadarPlotServer = new Server
    _oMadarPlotServer.route(:Get, "/", :madarplot_handle_root)
    ? f"[MadarPlot] Live Interactive Server listening on http://127.0.0.1:{nPort}/"
    _oMadarPlotServer.listen("0.0.0.0", nPort)
}

func madarplot_handle_root() {
    _oMadarPlotServer.response().setStatus(200)
    _oMadarPlotServer.setContent(_cMadarPlotLiveHTML, "text/html; charset=utf-8")
}

