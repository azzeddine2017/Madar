/*
* Entrypoint: aegis.ring
* Description: Unified 1-Command Launcher for MadarAegis.
*              - Default: Standalone Guardian Cockpit + Ingest Server (aegis_server.ring)
*              - --cli:   Interactive Terminal War-Room (aegis_cli.ring)
*              - --protect <host:port> / --upstream <host:port>: Reverse Proxy mode
*              - --llm:   Attach local madar-carrier-v3-0.5b GGUF (CPU, temp=0.0)
*              - --open:  Auto-open War-Room Cockpit in default browser
*/

func main() {
    bUseCLI = false
    aForward = []

    if islist(sysargv) {
        for i = 2 to len(sysargv) {
            cArg = trim(sysargv[i])
            if lower(cArg) = "--cli" {
                bUseCLI = true
            else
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

    cTarget = "aegis_server.ring"
    if bUseCLI { cTarget = "aegis_cli.ring" }

    cCmd = cRingBin + " " + cTarget
    for cArg in aForward {
        cCmd += ' "' + cArg + '"'
    }
    nExit = system(cCmd)
    if nExit != 0 { shutdown(1) }
}
