# ====================================================================
# MadarCarrier AI - Tactical & Sysadmin Interactive Terminal (M4 + M6)
# Runs unified Qwen2.5-0.5B Carrier model with native <tool_call> loop
# ====================================================================
load "stdlibCore.ring"
load "madar_ai.ring"
load "chronos.ring"

func main {
	aCandidateNames = [
		"madar-carrier-v3-0.5b-q4_0.gguf",
		"madar-carrier-v3-0.5b-q8_0.gguf"
	]

	cModelPath = findModel(aCandidateNames)
	if cModelPath = "" {
		? nl + "[ERROR] madar-carrier-v3-0.5b model not found in models/!"
		bye
	}

	? nl + "===================================================================="
	? "  MadarCarrier AI - Aircraft Carrier War-Room (M4 + M6)"
	? "===================================================================="
	? f"  Loading model from: {cModelPath}"

	oTimer = new Chronos()
	oTimer.reset()

	oModel = new QwenModel(cModelPath)
	oModel.setThreads(4)
	oModel.setTemperature(0.0)
	oTimer.stop()

	? f"  Hardware: {oModel.nThreads} CPU Threads | Temp: 0.0 (Deterministic)"
	? f"  Model initialized in {oTimer.elapsed()}."
	? "  Commands: 'exit' | 'reset' | '/gpu on|off' | '/tokens <N>'"
	? "===================================================================="

	nMaxTokens = 320
	aHistory = []   # يخزن أزواج [cRole, cContent] للشات التفاعلي

	while true {
		? nl + "Admin > "
		give cInput
		cInput = trim(cInput)
		if cInput = "" { loop }

		cLower = lower(cInput)
		if cLower = "exit" or cLower = "quit" {
			? "  Exiting MadarCarrier War-Room."
			bye
		}
		if cLower = "reset" {
			aHistory = []
			oModel.reset()
			? "  [System] Conversation & KV cache reset."
			loop
		}
		if substr(cLower, "/gpu") = 1 {
			aParts = split(cInput, " ")
			if len(aParts) >= 2 and (lower(aParts[2]) = "off" or aParts[2] = "0") {
				oModel.setGPU(0)
				? "  [System] GPU OFF (CPU AVX2 active)."
			else
				oModel.setGPU(1)
				? "  [System] GPU ON (OpenCL active)."
			}
			loop
		}
		if substr(cLower, "/tokens") = 1 {
			aParts = split(cInput, " ")
			if len(aParts) >= 2 {
				nMaxTokens = 0 + aParts[2]
				? f"  [System] Max tokens = {nMaxTokens}"
			}
			loop
		}

		# كشف هل الطلب M4/WHAT_IF (بدون أدوات) أم M6_CHAT (مع الأدوات)
		bIsM4 = (substr(cInput, "[MODE: M4_") = 1 or substr(cInput, "[MODE: M6_WHAT_IF]") = 1)
		bUseTools = not bIsM4

		if bIsM4 or substr(cInput, "[MODE:") = 1 {
			cUserMsg = cInput
		else
			cUserMsg = "[MODE: M6_CHAT]" + nl + cInput
		}

		if bIsM4 {
			aTurnMsgs = [["user", cUserMsg]]
		else
			# الاحتفاظ بآخر 4 رسائل فقط للحفاظ على سرعة Prefill
			aTurnMsgs = tailMessages(aHistory, 4)
			aTurnMsgs + ["user", cUserMsg]
		}

		cPrompt = buildCarrierPrompt(aTurnMsgs, bUseTools)

		oModel.reset()
		see nl + "Carrier > "
		oTimer.reset()
		cReply = oModel.generateStream(cPrompt, nMaxTokens)
		nGenNs = oTimer.stop()
		? ""
		printStats(oModel, cReply, nGenNs)

		# فحص استدعاء أداة (<tool_call>...</tool_call> أو JSON أداة)
		if bUseTools {
			cToolJson = extractToolJson(cReply)
			if cToolJson != "" {
				cToolName = extractJsonField(cToolJson, "name")
				cToolRes = runSimulatedTool(cToolName, cToolJson)

				? nl + f"  [Tool Executed: {cToolName}]"
				? "  [Tool Result] -> " + cToolRes

				aTurnMsgs + ["assistant", trim(cReply)]
				aTurnMsgs + ["tool", cToolRes]
				cPrompt2 = buildCarrierPrompt(aTurnMsgs, true)

				oModel.reset()
				see nl + "Carrier > "
				oTimer.reset()
				cReply = oModel.generateStream(cPrompt2, nMaxTokens)
				nGenNs2 = oTimer.stop()
				? ""
				printStats(oModel, cReply, nGenNs2)
			}
		}

		if not bIsM4 {
			aHistory + ["user", cUserMsg]
			aHistory + ["assistant", trim(cReply)]
		}
	}
}

# --------------------------------------------------------------------
# بناء قالب ChatML المطابق تماماً لتدريب Qwen2.5 + MadarCarrier
# --------------------------------------------------------------------
func buildCarrierPrompt(aMsgs, bWithTools) {
	cSys = "You are MadarCarrier AI, a unified tactical security brain (M4) " +
	       "and interactive sysadmin copilot (M6). Think briefly inside <think> tags, " +
	       "call tools when live telemetry is needed, and follow [MODE] rules strictly."

	if bWithTools {
		cSys += nl + nl + "# Tools" + nl + nl +
		"You may call one or more functions to assist with the user query." + nl + nl +
		"You are provided with function signatures within <tools></tools> XML tags:" + nl +
		"<tools>" + nl +
		`{"type": "function", "function": {"name": "query_m1_paths", "description": "Query System Self-Model [M1] for trust zones, gates, and blast radius of a node or endpoint.", "parameters": {"type": "object", "properties": {"target": {"type": "string"}}, "required": ["target"]}}}` + nl +
		`{"type": "function", "function": {"name": "get_m3_timeline", "description": "Fetch live session timeline and anomaly score from Behavioral Radar [M3].", "parameters": {"type": "object", "properties": {"session_id": {"type": "string"}}, "required": ["session_id"]}}}` + nl +
		`{"type": "function", "function": {"name": "search_m2_tactics", "description": "Search MadarVectorDB [M2] for matching attack tactics and innocent hard-negative twins.", "parameters": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]}}}` + nl +
		`{"type": "function", "function": {"name": "execute_m5_action", "description": "Apply a safe real-time containment or deception action in [M5] (SHADOW_TRAP, TARPIT, PREEMPTIVE_GATE, TERMINATE).", "parameters": {"type": "object", "properties": {"session_id": {"type": "string"}, "action": {"type": "string", "enum": ["SHADOW_TRAP", "TARPIT", "PREEMPTIVE_GATE", "TERMINATE"]}, "reason": {"type": "string"}}, "required": ["session_id", "action", "reason"]}}}` + nl +
		"</tools>" + nl + nl +
		"For each function call, return a json object with function name and arguments within <tool_call></tool_call> XML tags:" + nl +
		"<tool_call>" + nl +
		`{"name": <function-name>, "arguments": <args-json-object>}` + nl +
		"</tool_call>"
	}

	cOut = "<|im_start|>system" + nl + cSys + "<|im_end|>" + nl

	for m in aMsgs {
		cRole = m[1]
		cBody = m[2]
		if cRole = "tool" {
			cOut += "<|im_start|>user" + nl + "<tool_response>" + nl + cBody + nl + "</tool_response><|im_end|>" + nl
		else
			cOut += "<|im_start|>" + cRole + nl + cBody + "<|im_end|>" + nl
		}
	}
	cOut += "<|im_start|>assistant" + nl
	return cOut
}

# --------------------------------------------------------------------
# استخراج وتنفيذ الأدوات (محاكاة M1/M2/M3/M5 حتى نربطها بالحقيقية)
# --------------------------------------------------------------------
func extractToolJson(cText) {
	nStart = substr(cText, "<tool_call>")
	if nStart > 0 {
		nEnd = substr(cText, "</tool_call>")
		if nEnd > nStart {
			return trim(substr(cText, nStart + 11, nEnd - nStart - 11))
		}
		return trim(substr(cText, nStart + 11))
	}
	# خطة احتياط إذا أخفى المحرك وسوم <tool_call> الخاصة أثناء فك التشفير
	nName = substr(cText, `"name":`)
	if nName > 0 {
		nBrace = substr(cText, "{")
		if nBrace > 0 {
			return trim(substr(cText, nBrace))
		}
	}
	return ""
}

func extractJsonField(cJson, cKey) {
	cPat = `"` + cKey + `"`
	nK = substr(cJson, cPat)
	if nK = 0 { return "" }
	cSub = substr(cJson, nK + len(cPat))
	nQ1 = substr(cSub, `"`)
	if nQ1 = 0 { return "" }
	cSub2 = substr(cSub, nQ1 + 1)
	nQ2 = substr(cSub2, `"`)
	if nQ2 = 0 { return "" }
	return substr(cSub2, 1, nQ2 - 1)
}

func runSimulatedTool(cName, cToolJson) {
	if cName = "get_m3_timeline" {
		cSid = extractJsonField(cToolJson, "session_id")
		if cSid = "" { cSid = "S-401" }
		return `{"session_id":"` + cSid + `","anomaly_score":0.93,"status":"SHADOW_TRAP","events":["4x %2e%2e%2f on /api/read","canary CANARY_DB_88 sent to 45.88.12.9"],"real_secrets_touched":false}`
	}
	if cName = "query_m1_paths" {
		cTarget = extractJsonField(cToolJson, "target")
		if cTarget = "" { cTarget = "/api/xml/import" }
		return `{"node":"` + cTarget + `","flow":"Z0_User -> Z2_XML_Parser -> FS_READ","gates":["Regex_NoEntity"],"blast_radius":"CRITICAL (.env, /etc/passwd)","risk":"XXE bypass via UTF-16 or external DTD"}`
	}
	if cName = "search_m2_tactics" {
		return `{"matches":[{"id":"TAC-22","family":"PARSER_DIFFERENTIAL","similarity":0.94,"mitigation":"Disable external DTDs and normalize encoding before check"}]}`
	}
	if cName = "execute_m5_action" {
		cSid = extractJsonField(cToolJson, "session_id")
		cAct = extractJsonField(cToolJson, "action")
		return `{"ok":true,"session_id":"` + cSid + `","applied":"` + cAct + `"}`
	}
	return `{"error":"unknown tool"}`
}

func tailMessages(aList, nKeep) {
	nLen = len(aList)
	if nLen <= nKeep { return aList }
	aOut = []
	for i = (nLen - nKeep + 1) to nLen {
		aOut + aList[i]
	}
	return aOut
}

func printStats(oModel, cReply, nNs) {
	aToks = oModel.tokenize(cReply)
	nSec = nNs / 1000000000.0
	if nSec > 0 {
		fSpd = len(aToks) / nSec
		? nl + f"  [Stats: {len(aToks)} tokens in {round(nSec, 2)}s (~{round(fSpd, 1)} tok/s)]"
	}
}

func findModel(aCandidates) {
	aSearchDirs = ["models/", "../../models/", "../models/", "../../../models/"]
	for cName in aCandidates {
		for cDir in aSearchDirs {
			cFullPath = cDir + cName
			if fexists(cFullPath) { return cFullPath }
		}
	}
	return ""
}