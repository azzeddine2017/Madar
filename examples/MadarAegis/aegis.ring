/*
* Entrypoint: aegis.ring
* Description: Unified 1-Command Launcher for MadarAegis.
*              - Default: Standalone Guardian Cockpit + Ingest Server + Background Sensors
*              - --no-sensors: Disable auto-launching background host/log sensors
*              - --cli:   Interactive Terminal War-Room (aegis_cli.ring)
*              - --protect <host:port> / --upstream <host:port>: Reverse Proxy mode
*              - --llm:   Attach local madar-carrier-v3-0.5b GGUF (CPU, temp=0.0)
*              - --open:  Auto-open War-Room Cockpit in default browser
*/

load "core/aegis_server_helpers.ring"

func main() {
    bUseCLI     = false
    bUseSensors = true
    nPort       = 8095
    aForward    = []

    if islist(sysargv) {
        nLen = len(sysargv)
        for i = 2 to nLen {
            cArg = trim(sysargv[i])
            cLow = lower(cArg)
            if cLow = "--cli" {
                bUseCLI = true
            elseif cLow = "--no-sensors"
                bUseSensors = false
            elseif cLow = "--sensors"
                bUseSensors = true
            else
                if cLow = "--port" and i < nLen {
                    nPort = 0 + sysargv[i + 1]
                    if nPort <= 0 { nPort = 8095 }
                }
                aForward + cArg
            }
        }
    }

    cRingBin = "ring"
    if iswindows() {
        if fexists("..\..\bin\ring.exe") { cRingBin = "..\..\bin\ring.exe" }
    else
        if fexists("../../bin/ring") { cRingBin = "../../bin/ring" }
    }

    if not bUseCLI and bUseSensors {
        resolveAegisSecret("data/.aegis_secret")
        ensureWatchLog("data/aegis_watch.log")
        cWatchLog = "data/aegis_watch.log"
        if fexists("sample_access.log") { cWatchLog = "sample_access.log" }
        cIngestUrl = f"http://127.0.0.1:{nPort}/_aegis/ingest"
        launchBackgroundSensor(cRingBin, f"aegis_host_sensor.ring --target {cIngestUrl}")
        launchBackgroundSensor(cRingBin, f"aegis_log_bridge.ring --file {cWatchLog} --target {cIngestUrl}")
        ? f"[SENSORS] Background Host Sensor & Log Bridge started (watching {cWatchLog})."
    }

    cTarget = "aegis_server.ring"
    if bUseCLI { cTarget = "aegis_cli.ring" }

    cCmd = cRingBin + " " + cTarget
    for cArg in aForward {
        cCmd += ' "' + cArg + '"'
    }
    nExit = system(cCmd)
    if nExit != 0 { shutdown(1) }
}

func ensureWatchLog(cPath) {
    ensureSecretDir(cPath)
    if not fexists(cPath) { write(cPath, "") }
}

func launchBackgroundSensor(cRingBin, cArgs) {
    if iswindows() {
        try { system('start /B "" "' + cRingBin + '" ' + cArgs + ' >nul 2>nul') catch }
    else
        try { system('"' + cRingBin + '" ' + cArgs + ' >/dev/null 2>&1 &') catch }
    }
}
