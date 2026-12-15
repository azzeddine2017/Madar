/*
* Test: tests/test_outbound_proxy.ring
* Description: Mock Cloud AI server (port 3001) + live client test against
*              MadarSentinel Outbound AI Proxy (port 8090 /v1/chat/completions).
*              Run `--mock-ai` to start the mock AI server on 127.0.0.1:3001.
*/

load "httplib.ring"
load "libcurl.ring"
load "jsonlib.ring"

nMockPort   = 3001
nProxyPort  = 8090
oMockSrv    = NULL
cLastSeenByCloud = ""
nPassed     = 0
nFailed     = 0

func main() {
    bMockMode = false
    for cArg in sysargv {
        if cArg = "--mock-ai" { bMockMode = true }
    }
    if bMockMode {
        runMockAiServer()
        return
    }
    runProxyClientTest()
}

func runMockAiServer() {
    oMockSrv = new Server()
    oMockSrv.route(:Post, "/v1/chat/completions", func {
        cBody = oMockSrv.request().body()
        cLastSeenByCloud = cBody
        # Echo back the exact prompt content so we can verify both:
        # 1) Cloud saw ONLY [[SEC_...]] placeholders
        # 2) Proxy re-hydrated placeholders back to real values for client
        cAuthHdr = ""
        if oMockSrv.request().has_header("Authorization") {
            cAuthHdr = oMockSrv.request().get_header_value("Authorization")
        }
        bSawRaw  = (substr(cBody, "sk-live-secret") > 0) or (substr(cBody, "user@company.com") > 0)
        bSawMask = (substr(cBody, "[[SEC_APIKEY_") > 0) and (substr(cBody, "[[SEC_EMAIL_") > 0)
        cSafeEcho = substr(cBody, '"', "'")
        aResp = [
            ["id", "chatcmpl-mock-1"],
            ["auth_received", cAuthHdr],
            ["cloud_saw_raw_secret", bSawRaw],
            ["cloud_saw_placeholder", bSawMask],
            ["choices", [[["message", [["role", "assistant"], ["content", "Echo: " + cSafeEcho]]]]]]
        ]
        oMockSrv.response().setStatus(200)
        oMockSrv.setContent(list2json(aResp), "application/json")
    })
    oMockSrv.route(:Get, "/health", func {
        oMockSrv.response().setStatus(200)
        oMockSrv.setContent('{"ok":true}', "application/json")
    })
    ? f"Mock Cloud AI listening on http://127.0.0.1:{nMockPort}"
    oMockSrv.listen("127.0.0.1", nMockPort)
}

func runProxyClientTest() {
    ? "=== MadarSentinel Outbound AI Proxy Live Test ==="
    cSecretKey = "sk-live-secret1234567890abcdef"
    cEmail     = "user@company.com"
    cPayload   = '{"model":"gpt-4o-mini","messages":[{"role":"user","content":"My key is ' + cSecretKey + ' and email is ' + cEmail + '"}]}'

    oCli = new Client(f"127.0.0.1:{nProxyPort}")
    oCli.set_bearer_token_auth("mock-test-token")
    oRes = oCli.post_response("/v1/chat/completions", cPayload, "application/json")

    assertTrue("Proxy returned valid response", oRes.is_valid())
    assertTrue("Proxy returned HTTP 200", oRes.status() = 200)
    cBody = oRes.body()

    aJson = json2list(cBody)
    nSawRaw  = getField(aJson, "cloud_saw_raw_secret", 1)
    nSawMask = getField(aJson, "cloud_saw_placeholder", 0)
    cAuthRec = getField(aJson, "auth_received", "")
    assertTrue("HTTP Bearer token forwarded to AI target", cAuthRec = "Bearer mock-test-token")
    assertTrue("Mock cloud NEVER saw raw secret", nSawRaw = 0)
    assertTrue("Mock cloud saw [[SEC_...]] placeholder", nSawMask = 1)

    # Client receives re-hydrated secrets locally
    assertTrue("Client received re-hydrated API key", substr(cBody, cSecretKey) > 0)
    assertTrue("Client received re-hydrated email", substr(cBody, cEmail) > 0)

    # Fix 5: stream:true compatibility (wrapped cleanly in SSE frame with "delta")
    cStreamPayload = '{"model":"gpt-4o-mini","stream":true,"messages":[{"role":"user","content":"Key ' + cSecretKey + '"}]}'
    oResStream = oCli.post_response("/v1/chat/completions", cStreamPayload, "application/json")
    assertTrue("Stream proxy returned HTTP 200", oResStream.status() = 200)
    assertTrue("Stream Content-Type is text/event-stream", substr(lower(oResStream.get_header_value("Content-Type")), "text/event-stream") > 0)
    assertTrue("Stream body has SSE data: and [DONE]", substr(oResStream.body(), "data: ") > 0 and substr(oResStream.body(), "data: [DONE]") > 0)
    assertTrue("Stream chunk uses delta instead of message", substr(oResStream.body(), '"delta":') > 0 and substr(oResStream.body(), '"message":') = 0)
    assertTrue("Stream body re-hydrated API key", substr(oResStream.body(), cSecretKey) > 0)

    # Interactive SOC + Custom Secret + Policy Switcher APIs
    oResSoc = oCli.get_response("/_sentinel/soc?secret=madar-sentinel-dev-secret")
    assertTrue("SOC dashboard returns 200", oResSoc.status() = 200)
    assertTrue("SOC dashboard has no meta refresh", substr(oResSoc.body(), "http-equiv=" + '"' + "refresh") = 0)
    assertTrue("SOC dashboard has fetch refreshSOC and OPENAI_BASE_URL", substr(oResSoc.body(), "refreshSOC") > 0 and substr(oResSoc.body(), "OPENAI_BASE_URL") > 0)

    oResCS = oCli.post_response("/api/custom-secret?secret=madar-sentinel-dev-secret", '{"term":"AcmeSecretProject"}', "application/json")
    assertTrue("Custom secret API returns 200", oResCS.status() = 200)
    assertTrue("Custom secret count incremented", substr(oResCS.body(), '"custom_secrets_count":1') > 0)

    oResPol = oCli.post_response("/api/policy?secret=madar-sentinel-dev-secret", '{"policy":"strict-block"}', "application/json")
    assertTrue("Policy switch to strict-block returns 200", oResPol.status() = 200)
    oResBlocked = oCli.post_response("/v1/chat/completions", cPayload, "application/json")
    assertTrue("strict-block blocks outbound secret with 403", oResBlocked.status() = 403)
    oCli.post_response("/api/policy?secret=madar-sentinel-dev-secret", '{"policy":"smart-mask"}', "application/json")

    ? f"Summary: {nPassed} passed, {nFailed} failed"
    if nFailed > 0 { shutdown(1) }
}

func getField(aMap, cKey, vDefault) {
    if islist(aMap) {
        for aPair in aMap {
            if islist(aPair) and len(aPair) >= 2 and aPair[1] = cKey {
                return aPair[2]
            }
        }
    }
    return vDefault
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
