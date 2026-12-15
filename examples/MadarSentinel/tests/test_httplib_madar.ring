/*
* Test: test_httplib_madar.ring
* Description: Verifies RingHTTPLib Request introspection methods:
*              remote_addr(), remote_port(), target(), raw_query(),
*              method(), path(), params(), headers(), and Client Result helpers.
*/

load "httplib.ring"
load "libcurl.ring"
load "jsonlib.ring"

nTestPort = 18095
oSrv = NULL
nPassed = 0
nFailed = 0

func main() {
    bServerMode = false
    for cArg in sysargv {
        if cArg = "--server" {
            bServerMode = true
        }
    }

    if bServerMode {
        runTestServer()
        return
    }

    runClientTests()
}

func runTestServer() {
    oSrv = new Server()
    oSrv.route(:Get, "/health", func {
        oSrv.response().setStatus(200)
        oSrv.setContent('{"ok":true}', "application/json")
    })
    oSrv.route(:Get, "/shutdown", func {
        oSrv.response().setStatus(200)
        oSrv.setContent('{"bye":true}', "application/json")
        oSrv.stop()
    })
    oSrv.route(:Get, "/.*", :handleEcho)
    oSrv.route(:Post, "/.*", :handleEcho)
    oSrv.listen("127.0.0.1", nTestPort)
}

func handleEcho() {
    oReq = oSrv.request()
    aOut = [
        ["remote_addr", oReq.remote_addr()],
        ["remote_port", oReq.remote_port()],
        ["target",      oReq.target()],
        ["raw_query",   oReq.raw_query()],
        ["method",      oReq.method()],
        ["path",        oReq.path()],
        ["params",      oReq.params()],
        ["headers",     oReq.headers()]
    ]
    oSrv.response().setStatus(200)
    oSrv.setContent(list2json(aOut), "application/json")
}

func runClientTests() {
    ? "=== RingHTTPLib Request Introspection Test ==="
    cRingExe = exefilename()
    cScript = currentdir() + "/test_httplib_madar.ring"
    if isWindows() {
        system('start "" /B "' + cRingExe + '" "' + cScript + '" --server')
    else
        system('"' + cRingExe + '" "' + cScript + '" --server &')
    }

    # Wait for server to bind
    oCli = new Client(f"127.0.0.1:{nTestPort}")
    bReady = false
    for i = 1 to 30 {
        try
            oRes = oCli.get_response("/health")
            if oRes.is_valid() and oRes.status() = 200 {
                bReady = true
                exit
            }
        catch
        done
        sleep(0.1)
    }
    if not bReady {
        ? "[FAIL] Test server did not start on port " + nTestPort
        shutdown(1)
    }

    # Test 1: Arbitrary URL + custom headers via libcurl
    oCurl = curl_easy_init()
    oHdrs = curl_slist_append(NULL, "X-Custom-Test: madar-ok")
    curl_easy_setopt(oCurl, CURLOPT_HTTPHEADER, oHdrs)
    curl_easy_setopt(oCurl, CURLOPT_URL, f"http://127.0.0.1:{nTestPort}/test/path?alpha=1&beta=hello")
    cBody = curl_easy_perform_silent(oCurl)
    curl_slist_free_all(oHdrs)
    curl_easy_cleanup(oCurl)

    aData = json2list(cBody)
    assertEqual("remote_addr()", getVal(aData, "remote_addr"), "127.0.0.1")
    assertTrue("remote_port() > 0", getVal(aData, "remote_port") > 0)
    assertEqual("target()", getVal(aData, "target"), "/test/path?alpha=1&beta=hello")
    assertEqual("raw_query()", getVal(aData, "raw_query"), "alpha=1&beta=hello")
    assertEqual("method()", getVal(aData, "method"), "GET")
    assertEqual("path()", getVal(aData, "path"), "/test/path")

    aParams = getVal(aData, "params")
    assertTrue("params() has alpha=1", hasPair(aParams, "alpha", "1"))
    assertTrue("params() has beta=hello", hasPair(aParams, "beta", "hello"))

    aHeaders = getVal(aData, "headers")
    assertTrue("headers() has X-Custom-Test=madar-ok", hasPair(aHeaders, "X-Custom-Test", "madar-ok"))

    # Test 2: URL without query string -> raw_query() is ""
    oRes2 = oCli.get_response("/plain")
    assertTrue("Client.get_response() valid", oRes2.is_valid())
    assertEqual("Client.get_response() status", oRes2.status(), 200)
    aData2 = json2list(oRes2.body())
    assertEqual("raw_query() empty", getVal(aData2, "raw_query"), "")
    assertEqual("target() /plain", getVal(aData2, "target"), "/plain")

    # Shutdown server
    try oCli.get_response("/shutdown") catch done

    ? f"Summary: {nPassed} passed, {nFailed} failed"
    if nFailed > 0 { shutdown(1) }
}

func getVal(aList, cKey) {
    for aPair in aList {
        if islist(aPair) and len(aPair) >= 2 and aPair[1] = cKey {
            return aPair[2]
        }
    }
    return ""
}

func hasPair(aList, cKey, cVal) {
    if not islist(aList) { return false }
    for aPair in aList {
        if islist(aPair) and len(aPair) >= 2 {
            if lower(aPair[1]) = lower(cKey) and aPair[2] = cVal {
                return true
            }
        }
    }
    return false
}

func assertEqual(cName, vActual, vExpected) {
    if vActual = vExpected {
        nPassed++
        ? f"  [PASS] {cName}: {vActual}"
    else
        nFailed++
        ? f"  [FAIL] {cName}: expected '{vExpected}', got '{vActual}'"
    }
}

func assertTrue(cName, bCond) {
    if bCond {
        nPassed++
        ? f"  [PASS] {cName}"
    else
        nFailed++
        ? f"  [FAIL] {cName}"
    }
}
