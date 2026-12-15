/*
* Test: tests/test_outbound_proxy.ring
* Description: Mock Cloud AI server (port 3001) + live client test against
*              MadarSentinel Outbound AI Proxy (port 8090 /v1/chat/completions).
*              Run `--mock-ai` to start the mock AI server on 127.0.0.1:3001.
*/

load "httplib.ring"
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
        bSawRaw  = (substr(cBody, "sk-live-secret") > 0) or (substr(cBody, "user@company.com") > 0)
        bSawMask = (substr(cBody, "[[SEC_APIKEY_") > 0) and (substr(cBody, "[[SEC_EMAIL_") > 0)
        cSafeEcho = substr(cBody, '"', "'")
        aResp = [
            ["id", "chatcmpl-mock-1"],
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
    oRes = oCli.post_response("/v1/chat/completions", cPayload, "application/json")

    assertTrue("Proxy returned valid response", oRes.is_valid())
    assertTrue("Proxy returned HTTP 200", oRes.status() = 200)
    cBody = oRes.body()

    aJson = json2list(cBody)
    nSawRaw  = getField(aJson, "cloud_saw_raw_secret", 1)
    nSawMask = getField(aJson, "cloud_saw_placeholder", 0)
    assertTrue("Mock cloud NEVER saw raw secret", nSawRaw = 0)
    assertTrue("Mock cloud saw [[SEC_...]] placeholder", nSawMask = 1)

    # Client receives re-hydrated secrets locally
    assertTrue("Client received re-hydrated API key", substr(cBody, cSecretKey) > 0)
    assertTrue("Client received re-hydrated email", substr(cBody, cEmail) > 0)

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
