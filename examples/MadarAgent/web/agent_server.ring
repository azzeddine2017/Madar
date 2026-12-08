# ====================================================================
#   MadarAgent Web Server (HTTPLib + HTMLLib + Real GGUF LLM + MadarOpt)
#   Usage:
#     cd g:\RingProject\Madar\examples\MadarAgent
#     ring web/agent_server.ring [qwen|coder|0.5b|deepseek|bitnet] [--port 8088] [--no-llm]
# ====================================================================

load "httplib.ring"
load "jsonlib.ring"
load "app.ring"
load "web/agent_ui.ring"

oServer      = NULL
oAgentApp    = NULL
oWebRegistry = NULL
nPort     = 8088
cMode     = "LLM + DIOS"
cModelStr = "Auto-Detecting..."
bUseLLM   = true

func main()
    decimals(2)
    aArgs = sysargv
    cModelFilter = "qwen2.5-1.5b"

    nArgCount = len(aArgs)
    for nI = 1 to nArgCount {
        cArg = lower(trim(aArgs[nI]))
        if cArg = "--port" and nI < nArgCount {
            nPort = 0 + aArgs[nI + 1]
            if nPort <= 0 { nPort = 8088 }
        elseif cArg = "--no-llm"
            bUseLLM = false
        elseif nI >= 3 and substr(cArg, "-") != 1 and aArgs[nI - 1] != "--port"
            cModelFilter = cArg
        }
    }

    if bUseLLM {
        try {
            oAgentApp = new AgentApp(["ring", "app.ring", cModelFilter])
            if oAgentApp.bRunning and oAgentApp.oModel != NULL {
                oAgentApp.nMaxGenTokens = 384
                oWebRegistry = oAgentApp.oRegistry
                cMode     = "LLM + DIOS"
                cModelStr = oAgentApp.oConfig.cModelPath
            else
                bUseLLM = false
            }
        catch
            ? "[MadarAgent Web] LLM init fallback (" + cCatchError + ") -> DIOS Tool-Bridge Mode"
            bUseLLM = false
        }
    }

    if !bUseLLM {
        cMode     = "DIOS Tool-Bridge"
        cModelStr = "No GGUF Loaded (Tool-Only Mode)"
        setupFallbackTools()
    }

    oServer = new Server
    oServer.route(:Get,  "/",           :handleHome)
    oServer.route(:Get,  "/api/status", :handleStatus)
    oServer.route(:Post, "/api/chat",   :handleChat)

    ? "===================================================================="
    ? "  MadarAgent Web Studio (HTTPLib + HTMLLib + MadarOpt DIOS)"
    ? f"  Mode: {cMode} | Model: {cModelStr}"
    ? f"  Active Tools: {oWebRegistry.count()}"
    ? f"  Listening on: http://127.0.0.1:{nPort}/"
    ? "===================================================================="

    oServer.listen("0.0.0.0", nPort)

func setupFallbackTools()
    oWebRegistry = new ToolRegistry
    oWebRegistry.register(new TimeTool())
    oWebRegistry.register(new CalcTool())
    oWebRegistry.register(new OptCutting1DTool())
    oWebRegistry.register(new OptCutting2DTool())
    oWebRegistry.register(new OptTransportTool())
    oWebRegistry.register(new OptScheduleTool())

func handleHome()
    cHTML = renderAgentUI()
    oServer.response().setStatus(200)
    oServer.setContent(cHTML, "text/html; charset=utf-8")

func handleStatus()
    aToolNames = []
    for t in oWebRegistry.aTools {
        aToolNames + t.cName
    }
    sendAgentJSON([
        :status = "ok",
        :mode   = cMode,
        :model  = cModelStr,
        :tools  = aToolNames
    ], 200)

func handleChat()
    try
        cBody = trim(oServer.request().body())
        aReq = json2list(cBody)
        cMsg = "" + optToolJsonGet(aReq, "message", "")
        cMsg = trim(cMsg)

        if len(cMsg) = 0 {
            sendAgentJSON([:status = "error", :reply = "الرسالة فارغة."], 400)
            return
        }

        ? f"[Web Chat] >> {cMsg}"
        nStart = nanotime()

        # 1. Slash commands
        cCmdLow = lower(cMsg)
        if cCmdLow = "/tools" {
            cList = "الأدوات المسجلة حالياً (" + oWebRegistry.count() + "):" + nl
            for t in oWebRegistry.aTools {
                cList += "- " + t.cName + ": " + t.cDescription + nl
            }
            sendAgentJSON([:status = "ok", :reply = cList, :latency_ms = elapsedMs(nStart)], 200)
            return
        }
        if cCmdLow = "/skills" {
            cSkillsOut = "المهارات المعرفية المحملة:" + nl
            if oAgentApp != NULL and oAgentApp.oSkillManager != NULL {
                for sk in oAgentApp.oSkillManager.aSkills {
                    cSkillsOut += "- " + sk.cName + ": " + sk.cDescription + nl
                }
            else
                cSkillsOut += "- ring_coder (loaded in LLM mode)" + nl
            }
            sendAgentJSON([:status = "ok", :reply = cSkillsOut, :latency_ms = elapsedMs(nStart)], 200)
            return
        }
        if cCmdLow = "/status" or cCmdLow = "/stats" {
            cStat = "الحالة: " + cMode + nl + "النموذج: " + cModelStr + nl + "الأدوات: " + oWebRegistry.count()
            sendAgentJSON([:status = "ok", :reply = cStat, :latency_ms = elapsedMs(nStart)], 200)
            return
        }
        if cCmdLow = "/memory" {
            cMemInfo = "إحصائيات الذاكرة الدلالية (Two-Tier RAG):" + nl
            if oAgentApp != NULL and oAgentApp.oMemory != NULL {
                cMemInfo += "- Tier 1 (Base KB): " + oAgentApp.oMemory.oBaseKB.count() + " chunks" + nl
                cMemInfo += "- Tier 2 (Working Memory): " + oAgentApp.oMemory.oWorkingKB.count() + " memories" + nl
            else
                cMemInfo += "- متاحة عند تشغيل النموذج والذاكرة (LLM Mode)" + nl
            }
            sendAgentJSON([:status = "ok", :reply = cMemInfo, :latency_ms = elapsedMs(nStart)], 200)
            return
        }
        if cCmdLow = "/help" {
            cHelp = "الأوامر المتاحة:" + nl +
                    "- أي سؤال أو محادثة طبيعية مع النموذج (" + cModelStr + ")" + nl +
                    "- /tools : عرض جميع الأدوات" + nl +
                    "- /skills : عرض المهارات المعرفية" + nl +
                    "- /status : حالة النموذج والنظام" + nl +
                    "- /clear : مسح المحادثة" + nl +
                    "- @opt_cutting_2d(...) / @opt_schedule(...) / @opt_transport(...) / @opt_cutting_1d(...)"
            sendAgentJSON([:status = "ok", :reply = cHelp, :latency_ms = elapsedMs(nStart)], 200)
            return
        }

        # 2. Direct @tool(...) invocation (instant deterministic execution)
        if substr(cMsg, "@") = 1 {
            aParsed = parseAtToolCall(cMsg)
            cToolName = aParsed[1]
            aToolArgs = aParsed[2]
            if len(cToolName) > 0 {
                cOut = oWebRegistry.execute(cToolName, aToolArgs)
                aToolObj = [:raw = cOut]
                if left(trim(cOut), 1) = "{" or left(trim(cOut), 1) = "[" {
                    try {
                        aParsedTool = json2list(cOut)
                        if isList(aParsedTool) { aToolObj = aParsedTool }
                    catch
                        aToolObj = [:raw = cOut]
                    }
                }
                sendAgentJSON([
                    :status      = "ok",
                    :reply       = f"تم تنفيذ الأداة **{cToolName}** بنجاح عبر محرك MadarOpt DIOS.",
                    :tool_used   = cToolName,
                    :tool_result = aToolObj,
                    :latency_ms  = elapsedMs(nStart)
                ], 200)
                return
            }
        }

        # 3. Real LLM Cognitive Turn (AgentApp + BGE-M3 + ToolCallingEngine)
        if bUseLLM and oAgentApp != NULL {
            aTurnRes = oAgentApp.askWebTurn(cMsg)
            sendAgentJSON([
                :status      = "ok",
                :reply       = aTurnRes[:reply],
                :tool_used   = aTurnRes[:tool_used],
                :tool_result = aTurnRes[:tool_result],
                :latency_ms  = elapsedMs(nStart)
            ], 200)
            return
        }

        # 4. Fallback if --no-llm was used
        cDefault = "الخادم يعمل حالياً في وضع الأدوات فقط (--no-llm). شغّله بدون --no-llm لتفعيل النموذج اللغوي."
        sendAgentJSON([:status = "ok", :reply = cDefault, :latency_ms = elapsedMs(nStart)], 200)
    catch
        ? "[MadarAgent Web Error] " + cCatchError
        sendAgentJSON([:status = "error", :reply = "خطأ في المعالجة: " + cCatchError], 500)
    end

func parseAtToolCall(cText)
    nParen = substr(cText, "(")
    if nParen <= 2 { return ["", []] }
    cName = trim(substr(cText, 2, nParen - 2))
    cRest = trim(substr(cText, nParen + 1))
    if right(cRest, 1) = ")" {
        cRest = left(cRest, len(cRest) - 1)
    }

    aArgs = []
    cCur = ""
    nDepth = 0
    bInStr = false
    for nI = 1 to len(cRest) {
        ch = cRest[nI]
        if ch = '"' { bInStr = !bInStr }
        if !bInStr {
            if ch = '[' or ch = '{' { nDepth++ }
            if ch = ']' or ch = '}' { nDepth-- }
            if ch = ',' and nDepth = 0 {
                aArgs + trim(cCur)
                cCur = ""
                loop
            }
        }
        cCur += ch
    }
    if len(trim(cCur)) > 0 {
        aArgs + trim(cCur)
    }
    return [cName, aArgs]

func elapsedMs(nStartNs)
    return ((nanotime() - nStartNs) / 1000.0) / 1000.0

func sendAgentJSON(aData, nCode)
    oServer.response().setStatus(nCode)
    oServer.setContent(safeToJSON(aData), "application/json; charset=utf-8")

func safeJsonEscape(cStr)
    cOut = "" + cStr
    cOut = substr(cOut, '\', '\\')
    cOut = substr(cOut, char(34), '\"')
    cOut = substr(cOut, char(13), "")
    cOut = substr(cOut, char(10), '\n')
    cOut = substr(cOut, char(9), '\t')
    return cOut

func safeToJSON(xVal)
    cQ = char(34)
    if isNumber(xVal) {
        return "" + xVal
    }
    if isString(xVal) {
        return cQ + safeJsonEscape(xVal) + cQ
    }
    if isList(xVal) {
        if len(xVal) = 0 { return "[]" }
        # Check if associative map (list of [key, val] pairs with string keys)
        bIsMap = true
        for item in xVal {
            if !isList(item) or len(item) != 2 or !isString(item[1]) {
                bIsMap = false
                exit
            }
        }
        if bIsMap {
            cRes = "{"
            for nI = 1 to len(xVal) {
                if nI > 1 { cRes += "," }
                cRes += cQ + safeJsonEscape(xVal[nI][1]) + cQ + ":" + safeToJSON(xVal[nI][2])
            }
            return cRes + "}"
        else
            cRes = "["
            for nI = 1 to len(xVal) {
                if nI > 1 { cRes += "," }
                cRes += safeToJSON(xVal[nI])
            }
            return cRes + "]"
        }
    }
    return "null"
