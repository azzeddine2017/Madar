/*
* Module: edge/bolt_gateway.ring
* Description: Standalone Bolt async edge gateway for MadarSentinel.
*              Enforces IP filtering, body limits, live SSE alerts, and
*              forwards inspection to MadarSentinel Daemon (127.0.0.1:8090/api/inspect)
*              over HTTP so GPU/VectorDB inference remains isolated in the daemon.
*/

load "bolt.ring"
load "httplib.ring"
load "core/sanitizer.ring"

oSanitizer      = new SentinelSanitizer()
cSentinelTarget = "127.0.0.1:8090"
cSentinelSecret = "madar-sentinel-dev-secret"

new Bolt() {
    port = 8088

    # Network Hardening (Bolt Native)
    ipWhitelist("127.0.0.1")
    ipWhitelist("192.168.0.0/16")
    ipWhitelist("10.0.0.0/8")

    setTimeout(30000)
    setBodyLimit(2 * 1024 * 1024)

    # Live SSE Alert Stream
    @sse("/api/alerts/stream")
    sseMaxSubscribers(100)

    # Global @before Inspection Hook -> Calls 127.0.0.1:8090/api/inspect
    @before(func {
        cPath = $bolt.path()
        if cPath = "/api/alerts/stream" or cPath = "/health" {
            return
        }

        cIP      = $bolt.clientIp()
        cMethod  = $bolt.method()
        cUri     = $bolt.uri()
        cPayload = ""
        if cMethod = "POST" or cMethod = "PUT" or cMethod = "PATCH" {
            cPayload = $bolt.body()
        }

        cReqJSON = '{"ip":"' + oSanitizer.safeToJSON(cIP) +
            '","session_id":"' + oSanitizer.safeToJSON(cIP) +
            '","method":"' + oSanitizer.safeToJSON(cMethod) +
            '","path":"' + oSanitizer.safeToJSON(cUri) +
            '","payload":"' + oSanitizer.safeToJSON(cPayload) + '"}'

        try
            oCli = new Client(cSentinelTarget)
            oCli.set_bearer_token_auth(cSentinelSecret)
            oRes = oCli.post_2("/api/inspect", cReqJSON, len(cReqJSON), "application/json")
            cVerdictJSON = oRes.body()

            if substr(cVerdictJSON, '"verdict":"BLOCK"') > 0 {
                $bolt.sseBroadcast("/api/alerts/stream", cVerdictJSON)
                $bolt.jsonWithStatus(403, [:error = "Blocked by MadarSentinel", :verdict = "BLOCK"])
                return false
            }

            if substr(cVerdictJSON, '"verdict":"TARPIT"') > 0 {
                $bolt.sseBroadcast("/api/alerts/stream", cVerdictJSON)
                $bolt.jsonWithStatus(200, [:status = "ok", :note = "Request queued for audit"])
                return false
            }
        catch
            ? "[Bolt -> Sentinel Error] " + cCatchError
        done
    })

    @get("/health", func {
        $bolt.json([:status = "ok", :gateway = "MadarSentinel-Bolt"])
    })

    @get("/api/v2/products", func {
        $bolt.json([:products = [[:id = 1, :name = "Widget Pro"]], :status = "ok"])
    })

    @get("/api/read", func {
        $bolt.json([:file = $bolt.query("f"), :status = "ok"])
    })

    @post("/api/v1/echo", func {
        $bolt.json([:received = $bolt.body(), :status = "ok"])
    })
}
