/*
* Bridge: aegis_log_bridge.ring
* Description: Lightweight Log Tailer Sensor for MadarAegis.
*              Watches an access/application log file, reads new lines only,
*              and forwards them to POST /_aegis/ingest.
*              Usage: ring aegis_log_bridge.ring --file access.log [--target http://127.0.0.1:8095/_aegis/ingest] [--once]
*/

load "stdlibcore.ring"
load "libcurl.ring"
load "core/aegis_server_helpers.ring"

func main() {
    cLogFile   = "access.log"
    cIngestUrl = "http://127.0.0.1:8095/_aegis/ingest"
    bOnce      = false

    if islist(sysargv) {
        for i = 2 to len(sysargv) {
            cArg = lower(trim(sysargv[i]))
            if cArg = "--file" and i < len(sysargv) {
                cLogFile = trim(sysargv[i + 1])
            }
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
    ? "  MadarAegis Log Tailer Bridge"
    ? f"  Watching : {cLogFile}"
    ? f"  Target   : {cIngestUrl}"
    ? "===================================================="

    nLastLines = 0
    while true {
        if fexists(cLogFile) {
            cContent = read(cLogFile)
            aLines = split(cContent, nl)
            if len(aLines) > nLastLines {
                for idx = nLastLines + 1 to len(aLines) {
                    cLine = trim(substr(aLines[idx], char(13), ""))
                    if len(cLine) = 0 { loop }
                    aParsed = parseLogLine(cLine)
                    cResp = postIngestEvent(cIngestUrl, cSecret, aParsed[:session_id], "log_bridge", aParsed[:endpoint], cLine, aParsed[:is_error])
                    ? f"[LOG->AEGIS] {aParsed[:endpoint]} => {cResp}"
                }
                nLastLines = len(aLines)
            }
        }
        if bOnce { exit }
        sleep(1)
    }
}

func parseLogLine(cLine) {
    aParts = split(cLine, " ")
    cSess = "S_LOG_HOST"
    cEp   = "/log"
    nErr  = 0
    if len(aParts) >= 1 and len(trim(aParts[1])) > 0 {
        cSess = "S_" + substr(trim(aParts[1]), ".", "_")
    }
    for cP in aParts {
        if len(cP) > 0 and cP[1] = "/" {
            cEp = cP
            exit
        }
    }
    if substr(cLine, " 404 ") > 0 or substr(cLine, " 500 ") > 0 or substr(cLine, " 403 ") > 0 {
        nErr = 1
    }
    return [:session_id = cSess, :endpoint = cEp, :is_error = nErr]
}

func postIngestEvent(cUrl, cSecret, cSess, cSrc, cEp, cPay, nErr) {
    cJson = '{"session_id":"' + escSJson(cSess) + '","source_node":"' + escSJson(cSrc) +
            '","endpoint":"' + escSJson(cEp) + '","payload":"' + escSJson(cPay) +
            '","latency_ms":10,"is_error":' + nErr + '}'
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
