/*
* Entrypoint: aegis_cli.ring
* Description: Interactive War-Room CLI & Live Simulation Console for MadarAegis.
*/

load "madar_ai.ring"
load "aegis_app.ring"

func main() {
    ? "===================================================="
    ? "  MadarAegis - Autonomous Cyber Guardian War-Room   "
    ? "===================================================="

    cLlmPath = ""
    if islist(sysargv) {
        for cArg in sysargv {
            if lower(cArg) = "--llm" {
                cLlmPath = discoverCarrierModel()
            }
        }
    }

    oApp = new MadarAegisApp(cLlmPath)
    oApp.seedDefaultTopology()

    if oApp.oM4.bHasLLM {
        ? f"[INIT] Local LLM attached (CPU mode, temp=0.0): {cLlmPath}"
    else
        ? "[INIT] Headless deterministic mode active (pass --llm or type '/llm on' to attach Qwen/Carrier)."
    }

    ? "[INIT] Trust-boundary graph seeded. Running startup self-audit..."
    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)
    ? f"[AUDIT] Proactive Red-Team found {len(aTickets)} ImmunityTicket(s)."
    for oT in aTickets {
        ? f"  - {oT[:ticket_id]} [{oT[:severity]}] target={oT[:target]} | missing_gate={oT[:missing_m1_gate]}"
    }

    ? ""
    ? "Type a War-Room command (or 'sim' for live demo, '/llm on', 'exit' to quit):"
    nEmptyStreak = 0
    while true {
        see "aegis> "
        give cLine
        cTrim = trim(substr(cLine, char(13), ""))
        if cTrim = "" {
            nEmptyStreak++
            if nEmptyStreak >= 3 { exit }
            loop
        }
        nEmptyStreak = 0
        if lower(cTrim) = "exit" or lower(cTrim) = "quit" {
            ? "Shutting down MadarAegis War-Room."
            exit
        }
        if lower(cTrim) = "/llm on" {
            cFound = discoverCarrierModel()
            if len(cFound) > 0 and fexists(cFound) {
                try {
                    oModel = new QwenModel(cFound)
                    oModel.setGPU(0)
                    oModel.setTemperature(0.0)
                    oModel.setMaxTokens(160)
                    oApp.oM4.attachModel(oModel)
                    ? f"[LLM] Attached: {cFound}"
                catch
                    ? f"[LLM] Failed to load model: {cCatchError}"
                }
            else
                ? "[LLM] No madar-carrier-v3-0.5b GGUF found in ../../models/"
            }
            loop
        }
        if lower(cTrim) = "sim" {
            runLiveSim(oApp)
            loop
        }
        oRes = oApp.oM6.handleCommand(cTrim)
        ? oRes[:message]
    }
}

func discoverCarrierModel() {
    aCandidates = [
        "../../models/madar-carrier-v3-0.5b-q8_0.gguf",
        "../../models/madar-carrier-v3-0.5b-q4_0.gguf"
    ]
    for cPath in aCandidates {
        if fexists(cPath) { return cPath }
    }
    return ""
}

func runLiveSim(oApp) {
    ? "--- [SIM] Running Hex SSRF Evasion Scenario ---"
    oApp.processEvent("S_DEMO", "/proxy", "GET /api/info", 12.0, false, "fetch_url")
    oApp.processEvent("S_DEMO", "/proxy", "GET /api/err", 95.0, true, "fetch_url", ["error_burst"])
    oRes = oApp.processEvent("S_DEMO", "/proxy", "http://0x7f000001/latest/meta-data/", 18.0, false, "fetch_url")
    cSrc = "NONE"
    if oRes[:brain] != NULL { cSrc = oRes[:brain][:source] }
    ? f"Zone={oRes[:zone]} | Action={oRes[:action]} | BrainSource={cSrc}"
    if len(oRes[:brief]) > 0 { ? oRes[:brief] }
}
