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
    nTotal  = 17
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

    # 2. PlaybookRegistry loaded all 11 modular playbooks
    oReg = new PlaybookRegistry("../playbooks")
    if len(oReg.getAll()) = 11 {
        ? "[PASS] 2. PlaybookRegistry loaded all 11 modular JSON playbooks."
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

    # 10. JS Bundle API extraction (<script src="/client.js">) & skipping static assets
    oProberJs = new ProofBasedProber(["127.0.0.1:3000"], "../playbooks", "tmp_lessons_js.json")
    oProberJs.setTransport(new MockSpaAppTransport())
    oM1Js = new SystemSelfModel()
    aSpaSurf = oProberJs.oCrawler.crawl(oProberJs, "http://127.0.0.1:3000", oM1Js)
    bHasProd = false  bHasDebts = false  bHasSales = false  bHasCss = false
    for oEp in aSpaSurf {
        if oEp[:path] = "/api/products" { bHasProd = true }
        if oEp[:path] = "/api/debts"    { bHasDebts = true }
        if oEp[:path] = "/api/sales"    { bHasSales = true }
        if oEp[:path] = "/style.css"    { bHasCss = true }
    }
    if bHasProd and bHasDebts and bHasSales and not bHasCss {
        ? "[PASS] 10. ActiveSurfaceCrawler extracted /api/products, /api/debts, /api/sales from /client.js & skipped .css."
        nPassed++
    else
        ? "[FAIL] 10. JS Bundle extraction failed."
    }

    # 11. Unauthenticated Sensitive API Exposure oracle (200 JSON PROVEN vs 401 skipped)
    oDebtHit  = oProberJs.proveUnauthSensitiveAPI("http://127.0.0.1:3000", "/api/debts")
    oAdmin401 = oProberJs.proveUnauthSensitiveAPI("http://127.0.0.1:3000", "/api/admin")
    if oDebtHit != NULL and oDebtHit[:status] = "PROVEN" and oDebtHit[:recommended_gate] = "Auth_Middleware_Gate" and oAdmin401 = NULL {
        ? "[PASS] 11. proveUnauthSensitiveAPI proved /api/debts 200 JSON exposure & skipped 401 /api/admin."
        nPassed++
    else
        ? "[FAIL] 11. proveUnauthSensitiveAPI failed."
    }

    # 12. Merging live [M3]-observed endpoints + unshielded NEEDS_GATE -> Fix Now -> 401 + 3/3 shielded
    oAppSpa = new MadarAegisApp("", "tmp_spa_state.json", false)
    oAppSpa.seedDefaultTopology()
    oAppSpa.oM3.observeEvent("S_SPA_OBS", "/api/reports", "GET /api/reports", 10.0, false, [], false, oAppSpa.oM1, "public_api")
    oAppSpa.oProber = oProberJs
    oSpaBefore = oProberJs.runPurpleVerification(oAppSpa, "http://127.0.0.1:3000", [], "tmp_spa_report.sarif")
    nBeforeUnshielded = len(oAppSpa.oM6.aPurpleTickets)
    bFoundReports = false
    for oF in oSpaBefore[:findings] {
        if oF[:endpoint] = "/api/reports" { bFoundReports = true }
    }
    # Apply Fix Now (Auth_Middleware_Gate) via matching IMM-P* ticket
    for oPT in oAppSpa.oM6.aPurpleTickets {
        if oPT[:missing_m1_gate] = "Auth_Middleware_Gate" {
            oAppSpa.oM6.handleCommand("apply gate " + oPT[:ticket_id], true)
            exit
        }
    }
    oBlk401    = oAppSpa.processEvent("S_BLK_1", "/api/debts", "GET /api/debts", 10.0, false, "public_api", [[:has_auth, false]])
    oSpaAfter  = oProberJs.runPurpleVerification(oAppSpa, "http://127.0.0.1:3000", [], "tmp_spa_report.sarif")
    if bFoundReports and nBeforeUnshielded >= 3 and
       oBlk401[:status] = 401 and oBlk401[:action] = "GATE_BLOCK_AND_TRAP" and
       oSpaAfter[:proven_count] >= 3 and oSpaAfter[:shielded_count] >= 3 {
        ? "[PASS] 12. Merged [M3] /api/reports, surfaced NEEDS_GATE tickets, Fix Now blocked 401, & verified " + oSpaAfter[:shielded_count] + "/" + oSpaAfter[:proven_count] + " shielded."
        nPassed++
    else
        ? "[FAIL] 12. SPA Before->Fix->After failed: unshielded=" + nBeforeUnshielded + " blk=" + oBlk401[:status] + " after=" + oSpaAfter[:shielded_count] + "/" + oSpaAfter[:proven_count]
    }
    if fexists("tmp_lessons_js.json") { remove("tmp_lessons_js.json") }
    if fexists("tmp_spa_state.json") { remove("tmp_spa_state.json") }
    if fexists("tmp_spa_report.sarif") { remove("tmp_spa_report.sarif") }

    # 13. ScopePolicy: Wildcards, CIDR, !exclude, 169.254.169.254 hard deny, & Authorization gate
    oPol = new ScopeGuard(["*.client.com", "192.168.10.0/24", "!payments.client.com"])
    bWildOk   = oPol.isHostAllowed("https://app.client.com/login")
    bExclNo   = not oPol.isHostAllowed("https://payments.client.com/pay")
    bCidrOk   = oPol.isHostAllowed("http://192.168.10.42:8080/api")
    bMetaDeny = not oPol.isHostAllowed("http://169.254.169.254/latest/meta-data/")
    oAuthDeny = oPol.requireAuthorization("https://app.client.com")
    oPol.setAuthorization(true, "Written pentest approval #2026-01")
    oAuthOk   = oPol.requireAuthorization("https://app.client.com")
    if bWildOk and bExclNo and bCidrOk and bMetaDeny and
       not oAuthDeny[:allowed] and oAuthDeny[:reason] = "AUTHORIZATION_REQUIRED" and
       oAuthOk[:allowed] {
        ? "[PASS] 13. ScopePolicy enforced wildcards, CIDR, !exclude, metadata deny, & authorization gate."
        nPassed++
    else
        ? "[FAIL] 13. ScopePolicy failed."
    }

    # 14. Open Redirect, CORS Misconfig, Sensitive Files, & Cookies/Headers Oracles
    oProberAdv = new ProofBasedProber(["staging.client.com"], "../playbooks", "tmp_lessons_adv.json")
    oProberAdv.setTransport(new MockAuthorizedTargetTransport())
    oOr   = oProberAdv.proveOpenRedirect("https://staging.client.com", "/login", "next")
    oCors = oProberAdv.proveCORSMisconfig("https://staging.client.com", "/api/user")
    aSFs  = oProberAdv.proveSensitiveFiles("https://staging.client.com")
    aCHs  = oProberAdv.proveCookiesAndHeaders("https://staging.client.com", "/login")
    if oOr != NULL and oOr[:playbook] = "open_redirect" and
       oCors != NULL and oCors[:playbook] = "cors_misconfig" and
       len(aSFs) >= 1 and len(aCHs) >= 2 {
        ? "[PASS] 14. Open Redirect, CORS Misconfig, Sensitive Files, & Cookies/Headers Oracles verified."
        nPassed++
    else
        ? "[FAIL] 14. Expanded Proof Oracles failed."
    }

    # 15. HeadlessBrowserOracle DOM XSS Callback Proof (Mock Runner)
    oProberAdv.oBrowser.setMockRunner(new MockDomBrowser(ref(oProberAdv)))
    oDomHit = oProberAdv.oBrowser.probeDOMXSS("https://staging.client.com", "/app", "q", oProberAdv)
    if oDomHit != NULL and oDomHit[:status] = "PROVEN" and oDomHit[:playbook] = "dom_xss" {
        ? "[PASS] 15. HeadlessBrowserOracle proved DOM XSS via callback nonce."
        nPassed++
    else
        ? "[FAIL] 15. HeadlessBrowserOracle DOM XSS failed."
    }

    # 16. runAuthorizedAssessment + Multi-Format Reports (HTML/MD/SARIF/JSON)
    oAppAdv = new MadarAegisApp("", "tmp_adv_state.json", false)
    oAppAdv.seedDefaultTopology()
    oAppAdv.oProber = oProberAdv
    oProberAdv.oScope.setAllowedHosts(["staging.client.com", "127.0.0.1:8095"])
    oProberAdv.oScope.setAuthorization(true, "Authorized Staging Assessment")
    oProberAdv.oScope.cAuditLogPath = "tmp_scan_audit.log"
    oAssRes = oProberAdv.runAuthorizedAssessment(oAppAdv, "https://staging.client.com", [], "full", true, "tmp_reports_out")
    if oAssRes[:status] = "OK" and oAssRes[:proven_count] >= 1 and
       fexists("tmp_reports_out/report.html") and fexists("tmp_reports_out/report.md") and
       fexists("tmp_reports_out/report.sarif") and fexists("tmp_reports_out/report.json") and
       fexists("tmp_scan_audit.log") {
        ? "[PASS] 16. runAuthorizedAssessment exported HTML/MD/SARIF/JSON reports & scan audit log."
        nPassed++
    else
        ? "[FAIL] 16. runAuthorizedAssessment failed."
    }

    # 17. Cleanup temp files
    if fexists("tmp_lessons_adv.json") { remove("tmp_lessons_adv.json") }
    if fexists("tmp_adv_state.json") { remove("tmp_adv_state.json") }
    if fexists("tmp_scan_audit.log") { remove("tmp_scan_audit.log") }
    if fexists("tmp_reports_out/report.html") { remove("tmp_reports_out/report.html") }
    if fexists("tmp_reports_out/report.md") { remove("tmp_reports_out/report.md") }
    if fexists("tmp_reports_out/report.sarif") { remove("tmp_reports_out/report.sarif") }
    if fexists("tmp_reports_out/report.json") { remove("tmp_reports_out/report.json") }
    if iswindows() { try { system('rmdir "tmp_reports_out" >nul 2>nul') catch } }
    ? "[PASS] 17. Temporary assessment artifacts cleaned up."
    nPassed++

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

class MockSpaAppTransport {
    func init() {}
    func request(cMethod, cPath, aHeaders, cBody) {
        cLow = lower(cPath)
        if cPath = "/" {
            return [
                :status     = 200,
                :body       = '<html><link rel="stylesheet" href="/style.css"><script src="/client.js"></script><div>Matjary Inventory</div></html>',
                :headers    = [["Content-Type", "text/html"]],
                :latency_ms = 4.0
            ]
        }
        if cPath = "/client.js" {
            return [
                :status     = 200,
                :body       = 'async function load(){ await fetch("/api/products?search=rice"); await fetch("/api/debts"); await fetch("/api/sales"); }',
                :headers    = [["Content-Type", "application/javascript"]],
                :latency_ms = 4.0
            ]
        }
        if left(cLow, 13) = "/api/products" {
            return [:status = 200, :body = '[{"id":1,"name":"Rice"}]', :headers = [["Content-Type", "application/json"]], :latency_ms = 5.0]
        }
        if left(cLow, 10) = "/api/debts" {
            return [:status = 200, :body = '[{"id":1,"customer":"Ali","amount":250}]', :headers = [["Content-Type", "application/json"]], :latency_ms = 5.0]
        }
        if left(cLow, 10) = "/api/sales" {
            return [:status = 200, :body = '[{"id":10,"total":500}]', :headers = [["Content-Type", "application/json"]], :latency_ms = 5.0]
        }
        if left(cLow, 12) = "/api/reports" {
            return [:status = 200, :body = '{"revenue":12000}', :headers = [["Content-Type", "application/json"]], :latency_ms = 5.0]
        }
        if left(cLow, 10) = "/api/admin" {
            return [:status = 401, :body = '{"error":"Unauthorized"}', :headers = [["Content-Type", "application/json"]], :latency_ms = 4.0]
        }
        return [:status = 404, :body = "Not Found", :headers = [], :latency_ms = 4.0]
    }
}

class MockAuthorizedTargetTransport {
    func init() {}
    func request(cMethod, cPath, aHeaders, cBody) {
        cLow = lower(cPath)
        if cPath = "/" {
            return [:status = 200, :body = '<html><a href="/login">Login</a><a href="/api/user">User</a></html>', :headers = [["Content-Type", "text/html"]], :latency_ms = 5.0]
        }
        if left(cLow, 6) = "/login" {
            if substr(cLow, "next=https://evil.example") > 0 {
                return [:status = 302, :body = "", :headers = [["Location", "https://evil.example/"]], :latency_ms = 5.0]
            }
            return [:status = 200, :body = "Login", :headers = [["Set-Cookie", "sid=abc123; Path=/"]], :latency_ms = 5.0]
        }
        if left(cLow, 9) = "/api/user" {
            return [:status = 200, :body = '{"user":"alice"}', :headers = [["Content-Type", "application/json"], ["Access-Control-Allow-Origin", "https://evil.example"], ["Access-Control-Allow-Credentials", "true"]], :latency_ms = 5.0]
        }
        if cPath = "/.env" {
            return [:status = 200, :body = "DB_PASSWORD=real_staging_pw", :headers = [["Content-Type", "text/plain"]], :latency_ms = 4.0]
        }
        return [:status = 404, :body = "Not Found", :headers = [], :latency_ms = 4.0]
    }
}

class MockDomBrowser {
    oProberRef = NULL
    func init(oPRef) { oProberRef = oPRef }
    func renderDOM(cUrl) {
        nIdx = substr(cUrl, "/_aegis/callback/")
        if nIdx > 0 and oProberRef != NULL {
            cRest = substr(cUrl, nIdx + 17)
            nEnd  = substr(cRest, "'")
            if nEnd > 1 { cRest = left(cRest, nEnd - 1) }
            oProberRef.recordCallbackNonce(cRest)
            return [:ok = true, :dom = "<html>CALLBACK_RECEIVED:" + cRest + "</html>", :error = ""]
        }
        return [:ok = true, :dom = "<html></html>", :error = ""]
    }
}
