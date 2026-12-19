/*
* Sensor: aegis_host_sensor.ring
* Description: Lightweight Host/Environment Sensor for MadarAegis.
*              Periodically checks sensitive file presence (names only, never
*              reading contents) and reports host telemetry to /_aegis/ingest.
*              Usage: ring aegis_host_sensor.ring [--target http://127.0.0.1:8095/_aegis/ingest] [--once]
*/

load "stdlibcore.ring"
load "libcurl.ring"
load "core/aegis_server_helpers.ring"

func main() {
    cIngestUrl = "http://127.0.0.1:8095/_aegis/ingest"
    bOnce      = false

    if islist(sysargv) {
        for i = 2 to len(sysargv) {
            cArg = lower(trim(sysargv[i]))
            if cArg = "--target" and i < len(sysargv) {
                cIngestUrl = trim(sysargv[i + 1])
            }
            if cArg = "--once" {
                bOnce = true
            }
        }
    }

    oSec = resolveAegisSecret("data/.aegis_secret")
    cSecret = oSec[:secret]

    ? "===================================================="
    ? "  MadarAegis Host Environment Sensor"
    ? f"  Target: {cIngestUrl}"
    ? "===================================================="

    aWatch = [".env", ".ssh", "config/secrets.json", "aegis_topology.json"]
    while true {
        for cPath in aWatch {
            if fexists(cPath) {
                cJson = '{"session_id":"S_HOST_SENSOR","source_node":"host_sensor","endpoint":"' + escSJson("/host/" + cPath) + '","payload":"HOST_PATH_PRESENT:' + escSJson(cPath) + '","latency_ms":5,"is_error":0}'
                cOut  = sendSensorPost(cIngestUrl, cSecret, cJson)
                ? f"[HOST->AEGIS] {cPath} => {cOut}"
            }
        }
        if bOnce { exit }
        sleep(5)
    }
}

func sendSensorPost(cUrl, cSecret, cJson) {
    pCurl = curl_easy_init()
    if isnull(pCurl) { return '{"status":"error"}' }
    pHdrs = curl_slist_append(NULL, "Content-Type: application/json")
    pHdrs = curl_slist_append(pHdrs, "X-Aegis-Secret: " + cSecret)
    curl_easy_setopt(pCurl, CURLOPT_URL, cUrl)
    curl_easy_setopt(pCurl, CURLOPT_HTTPHEADER, pHdrs)
    curl_easy_setopt(pCurl, CURLOPT_POSTFIELDS, cJson)
    curl_easy_setopt(pCurl, CURLOPT_TIMEOUT, 5)
    cOut = curl_easy_perform_silent(pCurl)
    curl_slist_free_all(pHdrs)
    curl_easy_cleanup(pCurl)
    return cOut
}
