# ====================================================================
#   MadarAgent - Production-Grade Autonomous AI Agent Application
#   تطبيق الوكيل الذكي المتكامل: هيكلية شيئية نقية (OOP Architecture)
#   توجيه دلالي هجين (Semantic Routing) + استجابات Zero-LLM فورية
# ====================================================================

load "stdlibcore.ring"
load "ringregex.ring"
load "madar_ai.ring"
load "rag.ring"
load "config.ring"
load "tools/base_tool.ring"
load "tools/system_tools.ring"
load "tools/dev_tools.ring"
load "tools/opt_tools.ring"
load "skills/base_skill.ring"
load "core/memory_tier.ring"
load "core/tool_caller.ring"
load "core/command_router.ring"
load "core/intent_registry.ring"
load "core/semantic_router.ring"
load "core/entity_extractor.ring"
load "ui_style.ring"

class AgentApp
	oConfig          = NULL
	oModel           = NULL
	oEmbeddingModel  = NULL
	oMemory          = NULL
	oRegistry        = NULL
	oSkillManager    = NULL
	oToolCaller      = NULL
	oRouter          = NULL
	oIntentRegistry  = NULL
	oSemanticRouter  = NULL
	oEntityExtractor = NULL
	oContextManager  = NULL

	aHistory         = []
	bGPU             = true
	bDebug           = true
	nRagTopK         = 1
	nRagMaxChars     = 800
	bUseSlidingWindow = true
	nHistoryWindow    = 2
	nTemperature     = 0.30
	nMaxContext      = 8192
	nMaxGenTokens    = 1500
	bRunning         = true

	func init(aArgs = []){
		uiBanner("MadarAgent - Autonomous Multi-Modal AI Agent", "High-Precision Ring 1.27 Cognitive Architecture")

		# 1. Configuration & Discovery
		oConfig = new AgentConfig(aArgs)
		bGPU = oConfig.bGPU
		bDebug = oConfig.bDebug
		nRagTopK = oConfig.nRagTopK
		nRagMaxChars = oConfig.nRagMaxChars
		bUseSlidingWindow = oConfig.bUseSlidingWindow
		nHistoryWindow = oConfig.nHistoryWindow
		nTemperature = oConfig.nTemperature
		nMaxContext = oConfig.nMaxContext
		nMaxGenTokens = oConfig.nMaxGenTokens

		if oConfig.cModelPath = "" {
			? uiError("  [Error] No suitable LLM model (.gguf) found. Please place a model in models/ folder.")
			bRunning = false
			return self
		}

		? uiInfo(f"  [LLM Model]       {oConfig.cModelPath}")
		if oConfig.cEmbeddingPath != "" {
			? uiInfo(f"  [Embedding Model] {oConfig.cEmbeddingPath}")
		}

		# 2. Setup Cognitive Skill Manager
		setupSkills()

		# 3. Initialize Models
		initModels()

		# 4. Initialize Two-Tier Memory
		setupMemory()
		oContextManager = new MadarContextManager(nMaxContext, nMaxGenTokens)

		# 5. Setup Tool Registry
		setupTools()

		# 6. Initialize Tool Caller & Command Router
		oToolCaller = new ToolCallingEngine(oRegistry)
		oRouter = new CommandRouter(self)

		# 7. Initialize Semantic Router & Entity Extractor (Rasa / PCRE2 Pattern)
		setupIntents()

		? uiSuccess("  [Agent State]     Ready for interaction.")
		uiDivider()
		return self
	}

	func setupTools(){
		oRegistry = new ToolRegistry
		oRegistry.register(new TimeTool())
		oRegistry.register(new ListFilesTool())
		oRegistry.register(new ReadFileTool())
		oRegistry.register(new WriteFileTool())
		oRegistry.register(new CalcTool())
		oRegistry.register(new RingRunTool())
		oRegistry.register(new RememberTool(oMemory))
		oRegistry.register(new CreateSkillTool(oSkillManager))
		oRegistry.register(new OptCutting1DTool())
		oRegistry.register(new OptCutting2DTool())
		oRegistry.register(new OptTransportTool())
		oRegistry.register(new OptScheduleTool())
		? uiInfo(f"  [Tools]           Loaded {oRegistry.count()} active tools.")
	}

	func setupSkills(){
		oSkillManager = new SkillManager(oConfig.cSkillsDir)
		nCount = oSkillManager.loadSkillsFromFolder()
		? uiInfo(f"  [Skills]          Loaded {nCount} specialized cognitive skills from '{oConfig.cSkillsDir}'.")
	}

	func initModels(){
		? uiInfo("  [Loading Models]...")
		# Load Primary LLM using library factory
		oModel = model_open(oConfig.cModelPath)
		oModel.setTemperature(nTemperature)
		if bGPU {
			oModel.setGPU(1)
		}

		# Load Dedicated Embedding Model if available
		if oConfig.cEmbeddingPath != "" {
			try {
				oEmbeddingModel = new BgeModel(oConfig.cEmbeddingPath)
				if bGPU {
					oEmbeddingModel.setGPU(1)
				}
			catch
				? uiWarn("  [Embedding Warning] Could not load BGE-M3, falling back to LLM hidden states.")
				oEmbeddingModel = oModel
			}
		else
			oEmbeddingModel = oModel
		}
	}

	func setupMemory(){
		oMemory = new TwoTierMemory(oEmbeddingModel, oConfig.cBaseKbPath, oConfig.cWorkingKbPath)
	}
	
	func setupIntents(){
		oIntentRegistry = new IntentRegistry()
		oEntityExtractor = new EntityExtractor
		oSemanticRouter = new SemanticRouter(oEmbeddingModel, oIntentRegistry, oConfig.cIntentCachePath, oConfig.nIntentThreshold)
		? uiInfo(f"  [Intents Router]  Active with {len(oIntentRegistry.aIntents)} intent archetypes (BGE-M3 + PCRE2).")
	}

	func estimateTokenCount(){
		nChars = 0
		for m in aHistory {
			nChars += len(m["content"])
		}
		return ceil(nChars / 3.5)
	}

	# Build Scoped & Ephemeral Prompt based on Detected Intent
	async func buildScopedPrompt(cUserInput, oIntent = NULL) {
		# 1. Compact Base System Persona
		cSystemPrompt = "You are MadarAgent, a precise, intelligent, and autonomous AI assistant." + nl +
			"Always be helpful, concise, technically rigorous, and speak fluent Arabic and English as requested." + nl

		# 2. Target Specific Skill if intent activates one
		cTargetSkill = ""
		aAllowedTools = []
		bNeedsRag = false

		if oIntent != NULL {
			cTargetSkill = oIntent.cSkillName
			aAllowedTools = oIntent.aScopedTools
			bNeedsRag = oIntent.bNeedsRag
		}

		# Apply skill instructions
		if cTargetSkill != "" {
			oSkill = oSkillManager.getSkill(cTargetSkill)
			if oSkill != NULL {
				? uiSkillBadge(oSkill.cName)
				cSystemPrompt += nl + "# Active Skill: " + oSkill.cName + nl + oSkill.getPromptOverlay() + nl
				# If intent did not specify tools, inherit from skill
				if len(aAllowedTools) = 0 and len(oSkill.getTools()) > 0 {
					aAllowedTools = oSkill.getTools()
				}
			}
		}

		# 3. Inject only the scoped tools for this intent
		if len(aAllowedTools) > 0 {
			cToolSchema = oRegistry.buildSchemaPrompt("xml", aAllowedTools)
			if cToolSchema != "" {
				cSystemPrompt += nl + cToolSchema + nl
			}
		}

		# 4. Ephemeral RAG Retrieval (Targeted knowledge chunk)
		cRagContext = ""
		if bNeedsRag and nRagTopK > 0 {
			t_rag0 = clock()
			aRetrieved = await oMemory.searchAsync(cUserInput, nRagTopK)
			nRagDuration = (clock() - t_rag0) / clockspersecond()
			if len(aRetrieved) > 0 {
				? uiRagBadge(len(aRetrieved))
				if bDebug {
					? uiMuted(f"    (RAG Search took {round(nRagDuration, 3)}s)")
				}
				aDocTexts = []
				for item in aRetrieved {

					aDocTexts + item[2]
				}

				# Mitigate 'Lost in the Middle': place Rank 1 right adjacent to the user query
				aArranged = oContextManager.arrangeContext(aDocTexts)

				for i = 1 to len(aArranged) {
					cRagContext += f"--- [Knowledge Reference #{i}] ---" + nl + aArranged[i] + nl
				}


			}
		}

		# 5. Build ChatML formatted prompt
		cPrompt = "<|im_start|>system" + nl + cSystemPrompt + "<|im_end|>" + nl

		# Sliding Window Conversation History
		nStartHist = 1
		if bUseSlidingWindow and len(aHistory) > (nHistoryWindow * 2) {
			nStartHist = len(aHistory) - (nHistoryWindow * 2) + 1
		}
		for i = nStartHist to len(aHistory) {
			m = aHistory[i]
			cPrompt += f"<|im_start|>{m['role']}" + nl + m["content"] + "<|im_end|>" + nl
		}

		# Append Ephemeral RAG strictly into Current User Turn (Never saved in history)
		cUserContent = cUserInput
		if cRagContext != "" {
			cUserContent = "# Reference Guidance (Ground Truth):" + nl + cRagContext + nl +
				"User Question: " + cUserInput
		}

		cPrompt += "<|im_start|>user" + nl + cUserContent + "<|im_end|>" + nl
		cPrompt += "<|im_start|>assistant" + nl
		// ? uiSuccess(cPrompt) 
		return cPrompt
	}
	
	async func processTurn(cUserInput){
		cUserInput = trim(cUserInput)
		if cUserInput = "" return ok

		# 1. Fast Slash Commands
		if oRouter.isCommand(cUserInput) {
			oRouter.route(cUserInput)
			return
		}

		# 2. Semantic Intent Classification via BGE-M3 (< 40ms)
		t_intent0 = clock()
		aRoute = oSemanticRouter.route(cUserInput)
		nIntentSec = (clock() - t_intent0) / clockspersecond()

		oIntent = NULL
		if aRoute != NULL {
			oIntent = aRoute[1]
			fScore  = aRoute[2]
			cTrig   = aRoute[3]
			if bDebug {
				? uiInfo(f"  🎯 [Intent: {oIntent.cName} ({oIntent.cType}) | Match: '{cTrig}' | Score: {round(fScore, 2)} | {round(nIntentSec * 1000, 1)}ms]")
			}

			# -------------------------------------------------------------
			# Path 1: Instant Zero-LLM Direct Response
			# -------------------------------------------------------------
			if oIntent.cType = "direct_response" {
				see uiAgentPrompt("MadarAgent")
				? oIntent.cResponse
				aHistory + [:role = "user", :content = cUserInput]
				aHistory + [:role = "assistant", :content = oIntent.cResponse]
				return
			}

			# -------------------------------------------------------------
			# Path 2: Instant Zero-LLM Direct Tool Execution
			# -------------------------------------------------------------
			if oIntent.cType = "direct_tool" {
				if oIntent.cToolName = "calc" {
					cExpr = oEntityExtractor.extractMathExpression(cUserInput)
					if cExpr != "" {
						? uiToolCallBadge("calc", cExpr)
						cRes = await oRegistry.executeAsync("calc", [cExpr])
						? uiToolResultBlock("calc", cRes)
						cDirectResp = f"الناتج الحسابي لـ ({cExpr}) هو: {cRes}"
						see uiAgentPrompt("MadarAgent")
						? cDirectResp
						aHistory + [:role = "user", :content = cUserInput]
						aHistory + [:role = "assistant", :content = cDirectResp]
						return
					}
				}
			}
		}

		# -----------------------------------------------------------------
		# Path 3: Scoped LLM Execution (Lightweight Focused Prompt)
		# -----------------------------------------------------------------
		cPrompt = await buildScopedPrompt(cUserInput, oIntent)
		nPromptChars = len(cPrompt)
		nEstPromptTokens = ceil(nPromptChars / 3.5)

		if bDebug {
			? uiMuted(f"  [Evaluating Scoped Prompt: ~{nEstPromptTokens} tokens ({nPromptChars} chars)...]")
		}

		t_prefill0 = clock()
		nPromptTokens = oModel.prefill(cPrompt, nMaxGenTokens)
		nPrefillSec = (clock() - t_prefill0) / clockspersecond()

		if bDebug {
			? uiMuted(f"  [Prefill Finished in {round(nPrefillSec, 2)}s ({nPromptTokens} tokens | {round(nPromptTokens / (nPrefillSec + 0.001), 1)} tok/s)]")
		}

		see uiAgentPrompt("MadarAgent")
		t_gen0 = clock()
		cResponse = ""
		nGenTokens = 0
		bCancelled = false
		while oModel.hasMore()
			# Non-blocking cancellation check (Esc = 27, Ctrl+C = 3)
			if checkkey() {
				nKey = getkey()
				if nKey = 27 or nKey = 3 {
					bCancelled = true
					? nl + uiWarn("  ✋ [Generation Cancelled by User (Esc)]")
					exit
				}
			}
			cChunk = oModel.step()
			if cChunk != "" {
				see cChunk
				cResponse += cChunk
				nGenTokens++
			}
		end
		see nl
		nGenSec = (clock() - t_gen0) / clockspersecond()
		fTokPerSec = 0.0
		if nGenSec > 0 {fTokPerSec = nGenTokens / nGenSec} 

		if bDebug {
			uiDivider()
			? uiInfo("  ⏱ [Performance Profiler]")
			? "    ├─ " + uiMuted("Prompt Processing (Prefill): ") + f"{round(nPrefillSec, 2)}s ({nPromptTokens} tokens, {round(nPromptTokens / (nPrefillSec + 0.001), 1)} tok/s)"
			cStatusStr = ""
			if bCancelled {cStatusStr = " " + uiWarn("[Cancelled]")}
			? "    └─ " + uiMuted("Generation Stream:           ") + f"{round(nGenSec, 2)}s ({nGenTokens} tokens, {round(fTokPerSec, 1)} tok/s)" + cStatusStr
			uiDivider()
		}
        
		# On cancellation, safely preserve session history and skip accidental tool execution
		if bCancelled {
			if cResponse != "" {
				aHistory + [:role = "user", :content = cUserInput]
				aHistory + [:role = "assistant", :content = cResponse + " [Cancelled]"]
			}
			return
		}

		# Check for Tool Calls
		if oToolCaller.hasToolCall(cResponse) {
			aCalls = oToolCaller.extractToolCalls(cResponse)
			if len(aCalls) > 0 {
				? ""
				cToolOutput = ""
				for callItem in aCalls {
					cToolName = callItem[1]
					aArgs     = callItem[2]
					cArgsStr  = ""
					for a in aArgs { cArgsStr += "" + a + ", " }
					if len(cArgsStr) > 2 {cArgsStr = left(cArgsStr, len(cArgsStr) - 2) }

					? uiToolCallBadge(cToolName, cArgsStr)
					cRes = await oRegistry.executeAsync(cToolName, aArgs)
					? uiToolResultBlock(cToolName, cRes)
					cToolOutput += f"<tool_response name='{cToolName}'>" + nl + cRes + nl + "</tool_response>" + nl
				}

				# Feed tool results back into model for final synthesis
				cSynthesisPrompt = cPrompt + cResponse + "<|im_end|>" + nl +
					"<|im_start|>user" + nl +
					"Tool Results:" + nl + cToolOutput + nl +
					"Please provide the final synthesized response based on the tool results." +
					"<|im_end|>" + nl +
					"<|im_start|>assistant" + nl
				
				see uiAgentPrompt("MadarAgent (Synthesized)")
				cFinal = oModel.generateStream(cSynthesisPrompt, nMaxGenTokens)
				see nl
				cResponse = cResponse + nl + cToolOutput + nl + cFinal
			}
		}

		# Update Clean Conversation History (Without ephemeral RAG bloat)
		aHistory + [:role = "user", :content = cUserInput]
		aHistory + [:role = "assistant", :content = cResponse]
	}

	func askWebTurn(cUserInput) {
		cUserInput = trim(cUserInput)
		if cUserInput = "" {
			return [:reply = "", :tool_used = "", :tool_result = []]
		}

		# 0. Fast Arithmetic Guard (before SemanticRouter so "احسب 5*5*8" never misroutes)
		cExprPre = oEntityExtractor.extractMathExpression(cUserInput)
		if cExprPre != "" and (substr(cExprPre, "*") > 0 or substr(cExprPre, "+") > 0 or substr(cExprPre, "-") > 0 or substr(cExprPre, "/") > 0) {
			cRes = oRegistry.execute("calc", [cExprPre])
			cDirectResp = f"الناتج الحسابي لـ ({cExprPre}) هو: {cRes}"
			aHistory + [:role = "user", :content = cUserInput]
			aHistory + [:role = "assistant", :content = cDirectResp]
			return [:reply = cDirectResp, :tool_used = "calc", :tool_result = [:expr = cExprPre, :result = cRes]]
		}

		# 1. Semantic Intent Classification via BGE-M3
		aRoute = oSemanticRouter.route(cUserInput)
		oIntent = NULL
		bIsActionOrCode = (substr(cUserInput, "اكتب") > 0 or substr(cUserInput, "دالة") > 0 or substr(cUserInput, "كود") > 0 or substr(cUserInput, "مثال") > 0 or substr(cUserInput, "اشرح") > 0 or substr(lower(cUserInput), "write") > 0 or substr(lower(cUserInput), "function") > 0 or substr(lower(cUserInput), "code") > 0 or substr(lower(cUserInput), "example") > 0)
		if aRoute != NULL {
			oIntent = aRoute[1]
			fScore  = aRoute[2]
			if oIntent.cType = "direct_response" and fScore >= 0.72 and !bIsActionOrCode {
				aHistory + [:role = "user", :content = cUserInput]
				aHistory + [:role = "assistant", :content = oIntent.cResponse]
				return [:reply = oIntent.cResponse, :tool_used = "", :tool_result = []]
			}
			if oIntent.cType = "direct_tool" and oIntent.cToolName = "calc" and fScore >= 0.65 {
				cExpr = oEntityExtractor.extractMathExpression(cUserInput)
				if cExpr != "" {
					cRes = oRegistry.execute("calc", [cExpr])
					cDirectResp = f"الناتج الحسابي لـ ({cExpr}) هو: {cRes}"
					aHistory + [:role = "user", :content = cUserInput]
					aHistory + [:role = "assistant", :content = cDirectResp]
					return [:reply = cDirectResp, :tool_used = "calc", :tool_result = [:expr = cExpr, :result = cRes]]
				}
			}
		}

		# 2. Scoped Prompt & LLM Generation
		cPrompt = buildScopedPrompt(cUserInput, oIntent)
		oModel.prefill(cPrompt, nMaxGenTokens)
		cResponse = ""
		while oModel.hasMore()
			cChunk = oModel.step()
			if cChunk != "" {
				cResponse += cChunk
			}
		end

		cLastTool = ""
		aLastResult = []

		# 3. Tool Calling & Synthesis
		if oToolCaller.hasToolCall(cResponse) {
			aCalls = oToolCaller.extractToolCalls(cResponse)
			if len(aCalls) > 0 {
				cToolOutput = ""
				for callItem in aCalls {
					cToolName = callItem[1]
					aArgs     = callItem[2]
					cRes = oRegistry.execute(cToolName, aArgs)
					cLastTool = cToolName
					aLastResult = [:raw = cRes]
					if left(trim(cRes), 1) = "{" or left(trim(cRes), 1) = "[" {
						try {
							aParsed = json2list(cRes)
							if isList(aParsed) {
								aLastResult = aParsed
							}
						catch
							aLastResult = [:raw = cRes]
						}
					}
					cToolOutput += f"<tool_response name='{cToolName}'>" + nl + cRes + nl + "</tool_response>" + nl
				}

				cSynthesisPrompt = cPrompt + cResponse + "<|im_end|>" + nl +
					"<|im_start|>user" + nl +
					"Tool Results:" + nl + cToolOutput + nl +
					"Please provide the final synthesized response based on the tool results." +
					"<|im_end|>" + nl +
					"<|im_start|>assistant" + nl

				cFinal = oModel.generateStream(cSynthesisPrompt, nMaxGenTokens)
				cResponse = cFinal
			}
		}

		aHistory + [:role = "user", :content = cUserInput]
		aHistory + [:role = "assistant", :content = cResponse]

		return [
			:reply       = cResponse,
			:tool_used   = cLastTool,
			:tool_result = aLastResult
		]
	}

	func run(){
		if !bRunning {return}

		? uiHighlight("MadarAgent Terminal Interface. Type your prompt, /help for commands, 'exit' to quit. [Press Esc to cancel generation]") + nl

		while bRunning
			see uiUserPrompt()
			give cInput
			cInput = trim(cInput)

			if cInput = "" { loop }

			cLower = lower(cInput)
			if cLower = "exit" or cLower = "quit" or cLower = "bye" or cLower = "وداعا" or cLower = "خروج" {
				? nl + uiSuccess("Farewell from MadarAgent! Goodbye.")
				bRunning = false
				exit
			}

			await processTurn(cInput)
		end
	}
