/*
* Test Suite: tests/test_m5_prober.ring
* Description: Verifies Proof-Based Purple-Team Attacker (ScopeGuard,
*              ActiveSurfaceCrawler, deterministic Proof Oracles,
*              Before-vs-After Shield Verification, VectorDB vaccination,
*              and SARIF v2.1.0 export).
*/

load "../aegis_app.ring"

func main() {
    nPassed = 0
    nTotal  = 9
    ? "=== Test [M5-Prober] Proof-Based Purple-Team Attacker ==="

    # 1. ScopeGuard blocks out-of-scope URLs, destructive DELETE/paths, and halts on 429
    oScope = new ScopeGuard(["127.0.0.1:3000"])
    cOut   = oScope.checkRequest("GET", "https://evil.example/admin")
    cDel   = oScope.checkRequest("DELETE", "http://127.0.0.1:3000/users/1")
    cDrop  = oScope.checkRequest("POST", "http://127.0.0.1:3000/drop/table")
    bOk429 = oScope.recordResponseStatus(429)
    cAfter = oScope.checkRequest("GET", "http://127.0.0.1:3000/status")
    if not cOut[:allowed] and cOut[:reason] = "OUT_OF_SCOPE_HOST" and
       not cDel[:allowed] and not cDrop[:allowed] and
       not bOk429 and not cAfter[:allowed] and oScope.cAbortReason = "ABORTED_RATE_OR_5XX" {
        ? "[PASS] 1. ScopeGuard blocked out-of-scope, DELETE/drop, and halted on 429."
        nPassed++
    else
        ? "[FAIL] 1. ScopeGuard failed."
    }

    # 2. PlaybookRegistry loaded all 6 modular playbooks
    oReg = new PlaybookRegistry("../playbooks")
    if len(oReg.getAll()) = 6 {
        ? "[PASS] 2. PlaybookRegistry loaded all 6 modular JSON playbooks."
        nPassed++
    else
        ? "[FAIL] 2. PlaybookRegistry count=" + len(oReg.getAll())
    }

    # 3. ActiveSurfaceCrawler extracts <a href>, <form action>, <input name>, and query params into M1
    oM1 = new SystemSelfModel()
    oProber = new ProofBasedProber(["127.0.0.1:3000"], "../playbooks", "tmp_lessons_test.json")
    oMock = new MockPurpleTransport(ref(oProber))
    oProber.setTransport(oMock)
    aSurf = oProber.oCrawler.crawl(oProber, "http://127.0.0.1:3000", oM1)
    if len(aSurf) >= 4 and oM1.getNode("ep_fetch") != NULL and oM1.getNode("ep_search") != NULL {
        ? "[PASS] 3. ActiveSurfaceCrawler extracted forms, links, and params into [M1]."
        nPassed++
    else
        ? "[FAIL] 3. ActiveSurfaceCrawler failed: surf=" + len(aSurf)
    }

    # 4. SSRF Callback Proof Oracle (PROVEN only when exact nonce arrives)
    oFssrf = oProber.proveSSRF("http://127.0.0.1:3000", "/fetch", "url")
    if oFssrf != NULL and oFssrf[:status] = "PROVEN" and oFssrf[:playbook] = "ssrf" {
        ? "[PASS] 4. SSRF Callback Oracle verified exact nonce arrival."
        nPassed++
    else
        ? "[FAIL] 4. SSRF Callback Oracle failed."
    }

    # 5. Dual-Account IDOR Proof Oracle (Token B accesses Account A canary)
    aAuth = [:token_a = "SECRET_TOK_A", :token_b = "SECRET_TOK_B", :canary_a = "CANARY_USER_A_9912"]
    oFidor = oProber.proveIDOR("http://127.0.0.1:3000", "/order/101", "id", aAuth)
    if oFidor != NULL and oFidor[:status] = "PROVEN" and oFidor[:severity] = "CRITICAL" {
        ? "[PASS] 5. Dual-Account IDOR Oracle proved Token B leaked Account A canary."
        nPassed++
    else
        ? "[FAIL] 5. Dual-Account IDOR Oracle failed."
    }

    # 6. Reflected XSS Proof Oracle (unencoded marker in text/html without CSP)
    oFxss = oProber.proveReflectedXSS("http://127.0.0.1:3000", "/search", "q")
    if oFxss != NULL and oFxss[:status] = "PROVEN" and oFxss[:playbook] = "xss_reflect" {
        ? "[PASS] 6. Reflected XSS Oracle proved unencoded marker in text/html without CSP."
        nPassed++
    else
        ? "[FAIL] 6. Reflected XSS Oracle failed."
    }

    # 7. Path Traversal Proof Oracle rejects generic 404s & proves structural marker on 200
    oFtrav404 = oProber.provePathTraversal("http://127.0.0.1:3000", "/missing_404", "file")
    oFtrav200 = oProber.provePathTraversal("http://127.0.0.1:3000", "/read", "file")
    if oFtrav404 = NULL and oFtrav200 != NULL and oFtrav200[:status] = "PROVEN" {
        ? "[PASS] 7. Path Traversal Oracle rejected 404s and proved structural marker on 200."
        nPassed++
    else
        ? "[FAIL] 7. Path Traversal Oracle failed."
    }

    # 8. Timing SQLi Proof Oracle confirms repeatable latency delta
    oProber.setTimingThresholdMs(1500.0)
    oFsqli = oProber.proveTimingSQLi("http://127.0.0.1:3000", "/db", "q")
    if oFsqli != NULL and oFsqli[:status] = "PROVEN" and oFsqli[:playbook] = "sqli_timing" {
        ? "[PASS] 8. Timing SQLi Oracle confirmed repeatable >= 1500ms delta."
        nPassed++
    else
        ? "[FAIL] 8. Timing SQLi Oracle failed."
    }

    # 9. Before-vs-After Shield Verification + VectorDB Vaccination + SARIF v2.1.0 Export
    oApp = new MadarAegisApp("", "tmp_purple_state.json", false)
    oApp.seedDefaultTopology()
    oApp.oProber = oProber
    oPurp = oProber.runPurpleVerification(oApp, "http://127.0.0.1:3000", aAuth, "tmp_purple_report.sarif")
    cSarif = ""
    if fexists("tmp_purple_report.sarif") { cSarif = read("tmp_purple_report.sarif") }
    if oPurp[:proven_count] >= 3 and oPurp[:shielded_count] >= 1 and
       oApp.oM2.oMemory.countLearnedAttacks() >= 3 and
       substr(cSarif, '"version":"2.1.0"') > 0 and substr(cSarif, "AEGIS-") > 0 {
        ? "[PASS] 9. Before-vs-After Shield verified (" + oPurp[:shielded_count] + "/" + oPurp[:proven_count] + " shielded), vaccinated M2, & exported SARIF v2.1.0."
        nPassed++
    else
        ? "[FAIL] 9. Before-vs-After Shield / SARIF failed: proven=" + oPurp[:proven_count] + " shielded=" + oPurp[:shielded_count]
    }

    if fexists("tmp_lessons_test.json") { remove("tmp_lessons_test.json") }
    if fexists("tmp_purple_state.json") { remove("tmp_purple_state.json") }
    if fexists("tmp_purple_report.sarif") { remove("tmp_purple_report.sarif") }

    ? f"=== M5-Prober Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}

class MockPurpleTransport {
    oProberRef = NULL

    func init(oPRef) {
        oProberRef = oPRef
    }

    func request(cMethod, cPath, aHeaders, cBody) {
        cLow = lower(cPath)
        if cPath = "/" {
            return [
                :status     = 200,
                :body       = '<html><a href="/fetch?url=ok">Fetch</a><a href="/read?file=readme">Read</a><a href="/order/101?id=101">Order</a><form action="/search"><input name="q"/></form></html>',
                :headers    = [["Content-Type", "text/html"]],
                :latency_ms = 5.0
            ]
        }
        if left(cLow, 6) = "/fetch" {
            nCb = substr(cPath, "/_aegis/callback/")
            if nCb > 0 {
                cNonce = substr(cPath, nCb + 17)
                if oProberRef != NULL { oProberRef.recordCallbackNonce(cNonce) }
                return [:status = 200, :body = "CALLBACK_RECEIVED:" + cNonce, :headers = [], :latency_ms = 8.0]
            }
            return [:status = 200, :body = "ok", :headers = [], :latency_ms = 5.0]
        }
        if left(cLow, 6) = "/order" {
            return [:status = 200, :body = '{"order":101,"secret":"CANARY_USER_A_9912"}', :headers = [["Content-Type", "application/json"]], :latency_ms = 6.0]
        }
        if left(cLow, 7) = "/search" {
            nEq = substr(cPath, "q=")
            cVal = ""
            if nEq > 0 { cVal = substr(cPath, nEq + 2) }
            return [:status = 200, :body = "<html>Results for " + cVal + "</html>", :headers = [["Content-Type", "text/html"]], :latency_ms = 6.0]
        }
        if left(cLow, 5) = "/read" {
            if substr(cLow, "etc/passwd") > 0 or substr(cLow, "%252e") > 0 {
                return [:status = 200, :body = "root:x:0:0:root:/root:/bin/bash", :headers = [["Content-Type", "text/plain"]], :latency_ms = 5.0]
            }
            return [:status = 200, :body = "readme ok", :headers = [], :latency_ms = 5.0]
        }
        if left(cLow, 12) = "/missing_404" {
            return [:status = 404, :body = "404 Not Found: ../../../../etc/passwd", :headers = [], :latency_ms = 4.0]
        }
        if left(cLow, 3) = "/db" {
            if substr(cLow, "sleep") > 0 {
                return [:status = 200, :body = "[]", :headers = [], :latency_ms = 1850.0]
            }
            return [:status = 200, :body = "[]", :headers = [], :latency_ms = 10.0]
        }
        return [:status = 404, :body = "Not Found", :headers = [], :latency_ms = 4.0]
    }
}
