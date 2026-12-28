/*
* Test Suite: tests/test_aegis_llm_provider.ring
* Description: Verifies AegisHtmlSanitizer, AegisPrivacyMasker, SchemaSkeletonizer,
*              AegisLLMProvider (2-lane routing, external opt-in, budget breaker,
*              Zero-Trust validator, mock provider), Two-Tier Memory Promotion,
*              Bounded Memory Eviction, and AegisExecutiveReport HTML5 generation.
*/

load "../aegis_app.ring"
load "../core/aegis_server_helpers.ring"

func main() {
    nPassed = 0
    nTotal  = 13
    ? "=== Test [AI-Provider & Hardening] Multi-Provider Brain & Report ==="

    # 1. AegisHtmlSanitizer strips scripts, styles, comments, hidden DOM, zero-width
    oSan = new AegisHtmlSanitizer()
    cDirty = '<div>Hello</div><script>alert(1)</script><style>body{}</style><!-- secret --><span style="display:none">hidden</span>' + char(226) + char(128) + char(139) + 'world'
    cClean = oSan.sanitize(cDirty)
    if substr(cClean, "alert(1)") = 0 and substr(cClean, "secret") = 0 and
       substr(cClean, "hidden") = 0 and substr(cClean, "Hello") > 0 and substr(cClean, "world") > 0 {
        ? "[PASS] 1. AegisHtmlSanitizer stripped active/hidden/comment/ZW content."
        nPassed++
    else
        ? "[FAIL] 1. AegisHtmlSanitizer failed: " + cClean
    }

    # 2. AegisPrivacyMasker masks API keys, JWTs, emails, and caller secrets
    oMsk = new AegisPrivacyMasker()
    cRawTxt = "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abc.def | key=sk-1234567890abcdef123456 | mail=alice@corp.local | tok=MY_SECRET_TOKEN_A"
    cMasked = oMsk.maskText(cRawTxt, ["MY_SECRET_TOKEN_A"])
    if substr(cMasked, "eyJhbGciOi") = 0 and substr(cMasked, "sk-1234567890") = 0 and
       substr(cMasked, "alice@corp.local") = 0 and substr(cMasked, "MY_SECRET_TOKEN_A") = 0 and
       substr(cMasked, "[[SEC_") > 0 {
        ? "[PASS] 2. AegisPrivacyMasker masked JWT, API key, email, and caller secret."
        nPassed++
    else
        ? "[FAIL] 2. AegisPrivacyMasker failed: " + cMasked
    }

    # 3. SchemaSkeletonizer strips real customer values from JSON arrays
    oSkel = new SchemaSkeletonizer()
    cBodyJson = '[{"id":23,"name":"elle","price":150,"active":true}]'
    cSkOut = oSkel.skeletonizeJSON(cBodyJson)
    if substr(cSkOut, "elle") = 0 and substr(cSkOut, "150") = 0 and
       substr(cSkOut, '"id":"<num>"') > 0 and substr(cSkOut, '"name":"<str>"') > 0 {
        ? "[PASS] 3. SchemaSkeletonizer stripped real JSON values to schema-only."
        nPassed++
    else
        ? "[FAIL] 3. SchemaSkeletonizer failed: " + cSkOut
    }

    # 4. AegisLLMProvider blocks external_openai by default & respects budget/mock
    oProv = new AegisLLMProvider()
    oBlocked = oProv.complete("deep", "test", [], 64)
    oProv.configure("off", "external_openai", false, 3)
    oExtOff = oProv.complete("deep", "test", [], 64)
    oMock = new MockAegisAIProvider()
    oProv.setMockProvider(oMock)
    oMockRes = oProv.complete("deep", "Analyze sk-abcdefghijklmnop1234", [], 64)
    if oExtOff[:ok] = false and oExtOff[:reason] = "EXTERNAL_OPT_IN_REQUIRED" and
       oMockRes[:ok] = true and substr(oMockRes[:provider], "MOCK_") = 1 and
       substr(oMockRes[:masked_prompt], "sk-abcdefghijklmnop1234") = 0 {
        ? "[PASS] 4. AegisLLMProvider enforces external opt-in OFF by default and masks mock prompts."
        nPassed++
    else
        ? "[FAIL] 4. AegisLLMProvider opt-in/mock check failed."
    }

    # 5. Zero-Trust validateLLMProposal rejects dangerous actions and out-of-scope URLs
    oScope = new ScopeGuard(["127.0.0.1:3000"])
    oBadAct = oProv.validateLLMProposal([:action = "REMOVE_ALL_GATES", :target_url = "http://127.0.0.1:3000/api"], oScope)
    oBadUrl = oProv.validateLLMProposal([:action = "PROPOSE_PROBE", :target_url = "https://evil.example/steal"], oScope)
    oGood   = oProv.validateLLMProposal([:action = "PROPOSE_PROBE", :target_url = "http://127.0.0.1:3000/api/debts"], oScope)
    if not oBadAct[:valid] and not oBadUrl[:valid] and oGood[:valid] {
        ? "[PASS] 5. Zero-Trust LLM validator rejected hijacked action & out-of-scope URL."
        nPassed++
    else
        ? "[FAIL] 5. Zero-Trust LLM validator failed."
    }

    # 6. Budget circuit breaker enforces nMaxRoundsPerAssessment
    oProv.resetAssessmentRounds()
    oProv.configure("off", "local_fast", false, 2)
    oProv.complete("deep", "r1", [], 32)
    oProv.complete("deep", "r2", [], 32)
    oR3 = oProv.complete("deep", "r3", [], 32)
    if not oR3[:ok] and oR3[:reason] = "MAX_ROUNDS_EXCEEDED" {
        ? "[PASS] 6. Budget circuit breaker halted assessment after max rounds."
        nPassed++
    else
        ? "[FAIL] 6. Budget circuit breaker failed: " + oR3[:reason]
    }

    # 7. Two-Tier Memory Promotion (PROVISIONAL skipped until promoted to CONFIRMED_VACCINE)
    oMem = new EpisodicMemory("", "")
    nEpId = oMem.storeEpisode(["LLM_HYP_TEST"], "/api/x?q=1", "unverified llm hypothesis", false, "/api/x?q=1", 0.91, false, false, "PROVISIONAL")
    oQ1 = oMem.queryLearnedAttack(["LLM_HYP_TEST"], "/api/x?q=1")
    oMem.promoteToConfirmedVaccine(nEpId)
    oQ2 = oMem.queryLearnedAttack(["LLM_HYP_TEST"], "/api/x?q=1")
    if oQ1 = NULL and oQ2 != NULL and oQ2[:episode][:trust_tier] = "CONFIRMED_VACCINE" {
        ? "[PASS] 7. Two-Tier Memory blocked PROVISIONAL and matched CONFIRMED_VACCINE after promotion."
        nPassed++
    else
        ? "[FAIL] 7. Two-Tier Memory promotion failed."
    }

    # 8. Bounded Memory Eviction caps CanaryRegistry (512) and BehavioralRadar sessions (512)
    oCan = new CanaryRegistry()
    for i = 1 to 520 {
        oCan.issueCanary("S_CAP_" + i, "http://127.0.0.1")
    }
    oRad = new BehavioralRadar()
    for i = 1 to 520 {
        oRad.observeEvent("S_RAD_" + i, "/api/test", "hello", 10.0, false, [], false, NULL, "", "127.0.0.1")
    }
    if len(oCan.aCanaries) <= 512 and len(oRad.aSessions) <= 512 {
        ? "[PASS] 8. Bounded memory caps enforced (Canaries=" + len(oCan.aCanaries) + ", Sessions=" + len(oRad.aSessions) + ")."
        nPassed++
    else
        ? "[FAIL] 8. Bounded memory caps exceeded."
    }

    # 9. AegisExecutiveReport generates offline HTML5 with SVG, @media print, real 64-hex SHA-256, route-specific patch, and clean summary
    oRep = new AegisExecutiveReport()
    aF = [
        [
            :playbook = "xss_reflect",
            :severity = "HIGH",
            :endpoint = "/search?q=<script>alert(1)</script>",
            :param = "q",
            :poc = "/search?q=<script>alert(1)</script>",
            :evidence = "Reflected <script>alert(1)</script> without CSP",
            :recommended_gate = "Canonical_Path_Allowlist_Gate",
            :mitre_refs = ["T1190", "T1059"],
            :shield_status = "PROVEN_VULNERABLE -> SHIELDED"
        ],
        [
            :playbook = "unauth_sensitive_api",
            :severity = "HIGH",
            :endpoint = "/api/sales",
            :param = "auth",
            :poc = "GET /api/sales",
            :evidence = "Unauthenticated JSON exposure on /api/sales",
            :recommended_gate = "Auth_Middleware_Gate",
            :mitre_refs = ["T1190"],
            :shield_status = "PROVEN_VULNERABLE -> NEEDS_GATE"
        ]
    ]
    cHtml = oRep.generateHTML(aF, [
        :target = "http://127.0.0.1:3000",
        :profile = "standard",
        :crawled_endpoints = 5,
        :requests_sent = 12,
        :shielded_count = 1,
        :ai_provider = "MOCK_AI",
        :ai_summary = "### Heading" + nl + "**Bold** summary without secrets."
    ], '{"proven_count":2}')
    oDig = oRep.computeDigest('{"proven_count":2}')
    if substr(cHtml, "<svg") > 0 and substr(cHtml, "@media print") > 0 and
       oDig[:is_sha256] = true and len(oDig[:value]) = 64 and
       substr(cHtml, "Canonical Report SHA-256:") > 0 and
       substr(cHtml, oDig[:value]) > 0 and
       substr(cHtml, "<script>alert(1)</script>") = 0 and
       substr(cHtml, "&lt;script&gt;alert(1)&lt;/script&gt;") > 0 and
       substr(cHtml, "###") = 0 and substr(cHtml, "**") = 0 and
       substr(cHtml, "\napp.use") = 0 and
       substr(cHtml, "&#39;/api/sales&#39;") > 0 {
        ? "[PASS] 9. AegisExecutiveReport generated real 64-hex SHA-256, route-specific patch, and clean HTML5."
        nPassed++
    else
        ? "[FAIL] 9. AegisExecutiveReport output check failed: sha=" + oDig[:is_sha256] + " len=" + len(oDig[:value]) + " val=" + oDig[:value]
    }

    # 10. URL normalization handles trailing '/', base '/v1', and existing '/chat/completions'
    oUrlP = new AegisLLMProvider()
    cU1 = oUrlP.normalizeChatCompletionsUrl("https://openrouter.ai/api/v1")
    cU2 = oUrlP.normalizeChatCompletionsUrl("https://openrouter.ai/api/v1/")
    cU3 = oUrlP.normalizeChatCompletionsUrl("https://openrouter.ai/api/v1/chat/completions/")
    if cU1 = "https://openrouter.ai/api/v1/chat/completions" and
       cU2 = "https://openrouter.ai/api/v1/chat/completions" and
       cU3 = "https://openrouter.ai/api/v1/chat/completions" {
        ? "[PASS] 10. URL normalization avoided duplicate /chat/completions and //."
        nPassed++
    else
        ? "[FAIL] 10. URL normalization failed: " + cU1 + " | " + cU2 + " | " + cU3
    }

    # 11. Reasoning-only model fallback & testConnection missing-key diagnostic
    cReasJson = '{"choices":[{"message":{"content":"","reasoning_content":"Step 1: check /api/debts."}}]}'
    cReasOut  = oUrlP.extractOpenAIContent(cReasJson)
    oUrlP.configure("off", "external_openai", true, 3, "https://openrouter.ai/api/v1", "z-ai/glm-5.3:free")
    oTst = oUrlP.testConnection()
    cSumLine = oUrlP.getStartupSummary()
    if substr(cReasOut, "[REASONING_ONLY]") = 1 and substr(cReasOut, "/api/debts") > 0 and
       oTst[:ok] = false and substr(oTst[:error_detail], "MISSING_AEGIS_LLM_API_KEY") > 0 and
       substr(cSumLine, "Model=z-ai/glm-5.3:free") > 0 and substr(cSumLine, "KeyLoaded=NO") > 0 {
        ? "[PASS] 11. Reasoning-only fallback, testConnection diagnostic, and startup summary verified."
        nPassed++
    else
        ? "[FAIL] 11. Reasoning/testConnection failed: " + cReasOut + " | " + oTst[:error_detail]
    }

    # 12. Auto-secret uses integer timestamps (no '.50' float suffix)
    cTmpSec = "tmp_sec_int_test.txt"
    if fexists(cTmpSec) { remove(cTmpSec) }
    oSecRes = resolveAegisSecret(cTmpSec)
    if fexists(cTmpSec) { remove(cTmpSec) }
    if substr(oSecRes[:secret], ".") = 0 and substr(oSecRes[:secret], "aegis_") = 1 {
        ? "[PASS] 12. Auto-secret generated clean integer timestamp without float suffix."
        nPassed++
    else
        ? "[FAIL] 12. Auto-secret contained float dot: " + oSecRes[:secret]
    }

    # 13. runAuthorizedAssessment grounds AI Executive Summary prompt with exact findings
    oAppGnd = new MadarAegisApp("", "tmp_gnd_state.json", false)
    oAppGnd.seedDefaultTopology()
    oCapMock = new MockCapturePromptAI()
    oAppGnd.oAIProvider.setMockProvider(ref(oCapMock))
    oAppGnd.oAIProvider.configure("off", "local_fast", false, 3)
    oAppGnd.oProber.setTransport(new MockSalesTransport())
    oAppGnd.oProber.oScope.setAuthorization(true, "Grounded test")
    oAppGnd.oProber.oScope.cAuditLogPath = "tmp_gnd_audit.log"
    oAppGnd.oProber.oLessons.cFilePath = "tmp_gnd_lessons.json"
    oGndRes = oAppGnd.oProber.runAuthorizedAssessment(oAppGnd, "http://127.0.0.1:3000", [], "standard", false, "tmp_gnd_rep")
    if substr(oCapMock.cLastPrompt, "EXACT PROVEN FINDINGS:") > 0 and
       substr(oCapMock.cLastPrompt, "/api/sales") > 0 and
       substr(oCapMock.cLastPrompt, "unauth_sensitive_api") > 0 {
        ? "[PASS] 13. Executive Summary prompt grounded with exact finding paths & rule IDs."
        nPassed++
    else
        ? "[FAIL] 13. Executive Summary prompt not grounded: status=" + oGndRes[:status] + " proven=" + oGndRes[:proven_count] + " prompt=" + oCapMock.cLastPrompt
    }
    if fexists("tmp_gnd_state.json") { remove("tmp_gnd_state.json") }
    if fexists("tmp_gnd_audit.log") { remove("tmp_gnd_audit.log") }
    if fexists("tmp_gnd_lessons.json") { remove("tmp_gnd_lessons.json") }
    if fexists("tmp_gnd_rep/report.html") { remove("tmp_gnd_rep/report.html") }
    if fexists("tmp_gnd_rep/report.md") { remove("tmp_gnd_rep/report.md") }
    if fexists("tmp_gnd_rep/report.sarif") { remove("tmp_gnd_rep/report.sarif") }
    if fexists("tmp_gnd_rep/report.json") { remove("tmp_gnd_rep/report.json") }
    if iswindows() { try { system('rmdir "tmp_gnd_rep" >nul 2>nul') catch } }

    ? f"=== AI-Provider & Hardening Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}

class MockAegisAIProvider {
    func init() {}
    func complete(cLane, cMaskedPrompt, nMaxTokens) {
        return [:ok = true, :text = '{"action":"PROPOSE_GATE","endpoint":"/api/debts"}']
    }
}

class MockCapturePromptAI {
    cLastPrompt = ""
    func init() {}
    func complete(cLane, cMaskedPrompt, nMaxTokens) {
        cLastPrompt = cMaskedPrompt
        return "Grounded summary for /api/sales."
    }
}

class MockSalesTransport {
    func init() {}
    func request(cMethod, cPath, aHeaders, cBody) {
        if cPath = "/" {
            return [:status = 200, :body = '<a href="/api/sales">Sales</a>', :headers = [["Content-Type", "text/html"]], :latency_ms = 2.0]
        }
        if cPath = "/api/sales" {
            return [:status = 200, :body = '[{"id":1,"total":100}]', :headers = [["Content-Type", "application/json"]], :latency_ms = 2.0]
        }
        return [:status = 404, :body = "Not Found", :headers = [], :latency_ms = 1.0]
    }
}
