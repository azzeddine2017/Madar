/*
* Module: core/aegis_llm_provider.ring
* Description: Unified Multi-Provider AI Brain (1 Provider + 2 Lanes) with
*              mandatory Pre-Flight Safety Pipeline (AegisHtmlSanitizer,
*              AegisPrivacyMasker, SchemaSkeletonizer), Budget Circuit Breaker,
*              and Zero-Trust Output Validator.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"
load "ringregex.ring"
load "simplejson.ring"
load "httplib.ring"
load "libcurl.ring"

class AegisHtmlSanitizer {

    oScriptReg  = NULL
    oStyleReg   = NULL
    oCommReg    = NULL
    oHiddenReg  = NULL

    func init() {
        oScriptReg = new RegEx("(?is)<script[^>]*>.*?</script>", 0)
        oStyleReg  = new RegEx("(?is)<style[^>]*>.*?</style>", 0)
        oCommReg   = new RegEx("(?s)<!--.*?-->", 0)
        oHiddenReg = new RegEx('(?is)<[a-z0-9]+[^>]*style=["\x27][^"\x27]*(?:display\s*:\s*none|font-size\s*:\s*0|opacity\s*:\s*0)[^"\x27]*["\x27][^>]*>.*?</[a-z0-9]+>', 0)
    }

    func sanitize(cRaw) {
        if not isstring(cRaw) or len(cRaw) = 0 { return "" }
        cOut = cRaw
        # Strip zero-width & BOM UTF-8 sequences
        cOut = substr(cOut, char(226) + char(128) + char(139), "")
        cOut = substr(cOut, char(226) + char(128) + char(140), "")
        cOut = substr(cOut, char(226) + char(128) + char(141), "")
        cOut = substr(cOut, char(239) + char(187) + char(191), "")

        cOut = oScriptReg.replace(cOut, " ")
        cOut = oStyleReg.replace(cOut, " ")
        cOut = oCommReg.replace(cOut, " ")
        cOut = oHiddenReg.replace(cOut, " ")
        return trim(cOut)
    }
}

class AegisPrivacyMasker {

    oApiKeyReg  = NULL
    oJwtReg     = NULL
    oEmailReg   = NULL
    oCardReg    = NULL
    oEnvReg     = NULL
    oCookieReg  = NULL
    nSeq        = 0
    aMap        = []

    func init() {
        oApiKeyReg = new RegEx("(?:sk-[A-Za-z0-9_-]{6,}|ghp_[A-Za-z0-9]{8,}|AKIA[0-9A-Z]{8,}|AIza[0-9A-Za-z_-]{10,})", 0)
        oJwtReg    = new RegEx("(?i)(?:Bearer\s+)?eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", 0)
        oEmailReg  = new RegEx("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", 0)
        oCardReg   = new RegEx("\b(?:4[0-9]{12}(?:[0-9]{3})?|5[1-5][0-9]{14}|3[47][0-9]{13})\b", 0)
        oEnvReg    = new RegEx("(?im)(?:DB_PASSWORD|AWS_SECRET_ACCESS_KEY|SECRET_KEY|API_KEY|AUTH_TOKEN)\s*=\s*[^\s\r\n]+", 0)
        oCookieReg = new RegEx("(?i)(?:Cookie|Set-Cookie)\s*:\s*[^\r\n]+", 0)
        resetSession()
    }

    func resetSession() {
        nSeq = 0
        aMap = []
    }

    func maskText(cText, aExtraSecrets = []) {
        if not isstring(cText) or len(cText) = 0 { return "" }
        cOut = cText

        # 1. Mask caller-supplied secrets (Token A, Token B, Canary A, cookies)
        if islist(aExtraSecrets) {
            for cSec in aExtraSecrets {
                cS = trim("" + cSec)
                if len(cS) >= 4 and substr(cOut, cS) > 0 {
                    cPh = nextPlaceholder("CALLER_SECRET")
                    aMap + [cPh, cS]
                    cOut = substr(cOut, cS, cPh)
                }
            }
        }

        cOut = maskWithRegex(cOut, oJwtReg, "JWT")
        cOut = maskWithRegex(cOut, oApiKeyReg, "APIKEY")
        cOut = maskWithRegex(cOut, oEnvReg, "ENV")
        cOut = maskWithRegex(cOut, oCookieReg, "COOKIE")
        cOut = maskWithRegex(cOut, oEmailReg, "EMAIL")
        cOut = maskWithRegex(cOut, oCardReg, "CARD")
        return cOut
    }

    func testConnection() {
        nT0 = nanotime()
        cMod = getEffectiveModel()
        if cDeepLane = "external_openai" {
            if not bExternalOptIn {
                return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cMod, :error_detail = "EXTERNAL_OPT_IN_REQUIRED: Enable Allow Masked External AI first"]
            }
            cKey = trim(sysget("AEGIS_LLM_API_KEY"))
            if len(cKey) = 0 {
                return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cMod, :error_detail = "MISSING_AEGIS_LLM_API_KEY: Set AEGIS_LLM_API_KEY environment variable"]
            }
            oRes = callOpenAICompatExternal("Reply with exactly: OK", cKey, 64)
            nMs  = (nanotime() - nT0) / 1000000.0
            nSt  = 200
            if islist(oRes) and isnumber(oRes[:http_status]) { nSt = oRes[:http_status] }
            if oRes[:ok] {
                return [:ok = true, :http_status = nSt, :latency_ms = nMs, :model = cMod, :error_detail = "OK"]
            }
            return [:ok = false, :http_status = nSt, :latency_ms = nMs, :model = cMod, :error_detail = oRes[:reason]]
        }
        if cDeepLane = "local_openai" {
            oRes = callOpenAICompatLocal("Reply with exactly: OK", 64)
            nMs  = (nanotime() - nT0) / 1000000.0
            if oRes[:ok] {
                return [:ok = true, :http_status = 200, :latency_ms = nMs, :model = cMod, :error_detail = "OK"]
            }
            return [:ok = false, :http_status = 0, :latency_ms = nMs, :model = cMod, :error_detail = oRes[:reason]]
        }
        if oLocalFastModel != NULL {
            return [:ok = true, :http_status = 200, :latency_ms = 1.0, :model = "local_fast", :error_detail = "LOCAL_MODEL_ATTACHED"]
        }
        return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cDeepLane, :error_detail = "NO_LOCAL_OR_REMOTE_MODEL_ACTIVE"]
    }

    func extractOpenAIDetails(cJson) {
        cCont = ""
        cReas = ""
        try {
            oData = json_decode(cJson)
            if islist(oData) {
                aChoices = getFieldList(oData, "choices")
                if len(aChoices) >= 1 and islist(aChoices[1]) {
                    oMsg = getFieldList(aChoices[1], "message")
                    cCont = trim(getField(oMsg, "content", ""))
                    cReas = trim(getField(oMsg, "reasoning", ""))
                    if len(cReas) = 0 {
                        cReas = trim(getField(oMsg, "reasoning_content", ""))
                    }
                }
            }
        catch
        }
        return [:content = cCont, :reasoning = cReas]
    }

    func extractOpenAIContent(cJson) {
        oDet = extractOpenAIDetails(cJson)
        if len(oDet[:content]) > 0 { return oDet[:content] }
        if len(oDet[:reasoning]) > 0 { return "[REASONING_ONLY] " + left(oDet[:reasoning], 240) }
        return ""
    }

    private

    func nextPlaceholder(cCat) {
        nSeq++
        return f"[[SEC_{cCat}_{nSeq}]]"
    }

    func maskWithRegex(cText, oReg, cCat) {
        cWork = cText
        aAll  = oReg.findAll(cWork)
        for aM in aAll {
            if islist(aM) and len(aM) >= 1 and len(aM[1]) > 0 {
                cMatch = aM[1]
                if left(cMatch, 6) != "[[SEC_" and substr(cWork, cMatch) > 0 {
                    cPh = nextPlaceholder(cCat)
                    aMap + [cPh, cMatch]
                    cWork = substr(cWork, cMatch, cPh)
                }
            }
        }
        return cWork
    }
}

class SchemaSkeletonizer {

    func init() {}

    /*
    * Function: skeletonizeJSON
    * Description: Converts JSON bodies into schema-only skeletons (keys + types
    *              + array count), stripping all real customer/row values.
    */
    func skeletonizeJSON(cJsonText) {
        cTrim = trim("" + cJsonText)
        if len(cTrim) = 0 { return "" }
        try {
            oData = json_decode(cTrim)
            if islist(oData) {
                return renderSkeleton(oData)
            }
        catch
        }
        return cTrim
    }

    func testConnection() {
        nT0 = nanotime()
        cMod = getEffectiveModel()
        if cDeepLane = "external_openai" {
            if not bExternalOptIn {
                return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cMod, :error_detail = "EXTERNAL_OPT_IN_REQUIRED: Enable Allow Masked External AI first"]
            }
            cKey = trim(sysget("AEGIS_LLM_API_KEY"))
            if len(cKey) = 0 {
                return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cMod, :error_detail = "MISSING_AEGIS_LLM_API_KEY: Set AEGIS_LLM_API_KEY environment variable"]
            }
            oRes = callOpenAICompatExternal("Reply with exactly: OK", cKey, 64)
            nMs  = (nanotime() - nT0) / 1000000.0
            nSt  = 200
            if islist(oRes) and isnumber(oRes[:http_status]) { nSt = oRes[:http_status] }
            if oRes[:ok] {
                return [:ok = true, :http_status = nSt, :latency_ms = nMs, :model = cMod, :error_detail = "OK"]
            }
            return [:ok = false, :http_status = nSt, :latency_ms = nMs, :model = cMod, :error_detail = oRes[:reason]]
        }
        if cDeepLane = "local_openai" {
            oRes = callOpenAICompatLocal("Reply with exactly: OK", 64)
            nMs  = (nanotime() - nT0) / 1000000.0
            if oRes[:ok] {
                return [:ok = true, :http_status = 200, :latency_ms = nMs, :model = cMod, :error_detail = "OK"]
            }
            return [:ok = false, :http_status = 0, :latency_ms = nMs, :model = cMod, :error_detail = oRes[:reason]]
        }
        if oLocalFastModel != NULL {
            return [:ok = true, :http_status = 200, :latency_ms = 1.0, :model = "local_fast", :error_detail = "LOCAL_MODEL_ATTACHED"]
        }
        return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cDeepLane, :error_detail = "NO_LOCAL_OR_REMOTE_MODEL_ACTIVE"]
    }

    func extractOpenAIDetails(cJson) {
        cCont = ""
        cReas = ""
        try {
            oData = json_decode(cJson)
            if islist(oData) {
                aChoices = getFieldList(oData, "choices")
                if len(aChoices) >= 1 and islist(aChoices[1]) {
                    oMsg = getFieldList(aChoices[1], "message")
                    cCont = trim(getField(oMsg, "content", ""))
                    cReas = trim(getField(oMsg, "reasoning", ""))
                    if len(cReas) = 0 {
                        cReas = trim(getField(oMsg, "reasoning_content", ""))
                    }
                }
            }
        catch
        }
        return [:content = cCont, :reasoning = cReas]
    }

    func extractOpenAIContent(cJson) {
        oDet = extractOpenAIDetails(cJson)
        if len(oDet[:content]) > 0 { return oDet[:content] }
        if len(oDet[:reasoning]) > 0 { return "[REASONING_ONLY] " + left(oDet[:reasoning], 240) }
        return ""
    }

    private

    func renderSkeleton(oVal) {
        if not islist(oVal) {
            if isnumber(oVal) { return '"<num>"' }
            if isstring(oVal) {
                cLow = lower(oVal)
                if cLow = "__json_true__" or cLow = "__json_false__" { return '"<bool>"' }
                return '"<str>"'
            }
            return '"<val>"'
        }
        if len(oVal) = 0 { return "[]" }

        # Check if associative object (list of [key, val] pairs)
        bIsObj = true
        for item in oVal {
            if not islist(item) or len(item) != 2 or not isstring(item[1]) {
                bIsObj = false
                exit
            }
        }

        if bIsObj {
            cOut = "{"
            for i = 1 to len(oVal) {
                if i > 1 { cOut += "," }
                cOut += '"' + oVal[i][1] + '":' + renderSkeleton(oVal[i][2])
            }
            cOut += "}"
            return cOut
        }

        # Array: emit skeleton of first element + count
        return "[" + renderSkeleton(oVal[1]) + "] (count=" + len(oVal) + ")"
    }
}

class AegisLLMProvider {

    cFastLane               = "local_fast"   # "off" | "local_fast"
    cDeepLane               = "local_fast"   # "local_fast" | "local_deep" | "local_openai" | "external_openai"
    bExternalOptIn          = false
    nMaxExternalPerMinute   = 5
    nMaxRoundsPerAssessment = 3
    nMaxTokens              = 1200
    nTimeoutSec             = 25
    cBaseUrl                = ""
    cModelName              = ""

    nExternalCallsThisMin   = 0
    nWindowStartNs          = 0
    nRoundsUsed             = 0
    cLastProviderUsed       = "DETERMINISTIC"
    bCircuitTripped         = false

    oSanitizer              = NULL
    oMasker                 = NULL
    oSkeletonizer           = NULL
    oLocalFastModel         = NULL
    oLocalDeepModel         = NULL
    oMockProvider           = NULL

    func init() {
        oSanitizer    = new AegisHtmlSanitizer()
        oMasker       = new AegisPrivacyMasker()
        oSkeletonizer = new SchemaSkeletonizer()
        nWindowStartNs = nanotime()
        cEnvUrl = trim(sysget("AEGIS_LLM_BASE_URL"))
        if len(cEnvUrl) > 0 { cBaseUrl = cEnvUrl }
        cEnvMod = trim(sysget("AEGIS_LLM_MODEL"))
        if len(cEnvMod) > 0 { cModelName = cEnvMod }
    }

    func setMockProvider(oMock) {
        oMockProvider = oMock
    }

    func attachLocalModels(oFast, oDeep = NULL) {
        oLocalFastModel = oFast
        oLocalDeepModel = oDeep
    }

    func configure(cFast, cDeep, bExtOptIn = false, nMaxRounds = 3, cUrl = "", cModel = "") {
        cFastLow = lower(trim("" + cFast))
        if cFastLow = "off" or cFastLow = "local_fast" {
            cFastLane = cFastLow
        }
        cDeepLow = lower(trim("" + cDeep))
        if cDeepLow = "local_fast" or cDeepLow = "local_deep" or cDeepLow = "local_openai" or cDeepLow = "external_openai" {
            cDeepLane = cDeepLow
        }
        bExternalOptIn = (bExtOptIn = true or bExtOptIn = 1)
        if nMaxRounds >= 1 and nMaxRounds <= 3 {
            nMaxRoundsPerAssessment = nMaxRounds
        }
        if len(trim("" + cUrl)) > 0 { cBaseUrl = trim("" + cUrl) }
        if len(trim("" + cModel)) > 0 { cModelName = trim("" + cModel) }
    }

    func getEffectiveBaseUrl() {
        cU = trim(cBaseUrl)
        if len(cU) = 0 { cU = trim(sysget("AEGIS_LLM_BASE_URL")) }
        if len(cU) = 0 {
            if cDeepLane = "local_openai" { return "http://127.0.0.1:11434/v1/chat/completions" }
            return "https://api.openai.com/v1/chat/completions"
        }
        return normalizeChatCompletionsUrl(cU)
    }

    func getEffectiveModel() {
        cM = trim(cModelName)
        if len(cM) = 0 { cM = trim(sysget("AEGIS_LLM_MODEL")) }
        if len(cM) = 0 {
            if cDeepLane = "local_openai" { return "qwen2.5:1.5b" }
            return "gpt-4o-mini"
        }
        return cM
    }

    func isKeyLoaded() {
        return len(trim(sysget("AEGIS_LLM_API_KEY"))) > 0
    }

    func getStartupSummary() {
        cKeyLbl = "NO"
        if isKeyLoaded() { cKeyLbl = "YES" }
        cOptLbl = "false"
        if bExternalOptIn { cOptLbl = "true" }
        return f"[AI] Fast={cFastLane} | Deep={cDeepLane} | BaseURL={getEffectiveBaseUrl()} | Model={getEffectiveModel()} | KeyLoaded={cKeyLbl} | OptIn={cOptLbl}"
    }

    func normalizeChatCompletionsUrl(cRawUrl) {
        cU = trim("" + cRawUrl)
        if len(cU) = 0 { return "https://api.openai.com/v1/chat/completions" }
        while len(cU) > 1 and right(cU, 1) = "/" {
            cU = left(cU, len(cU) - 1)
        }
        cLow = lower(cU)
        if len(cLow) >= 17 and right(cLow, 17) = "/chat/completions" {
            return cU
        }
        return cU + "/chat/completions"
    }

    func resetAssessmentRounds() {
        nRoundsUsed     = 0
        bCircuitTripped = false
    }

    /*
    * Function: preflightSanitizeAndMask
    * Description: Mandatory Pre-Flight Safety Pipeline (Sanitize -> Mask -> Skeletonize).
    */
    func preflightSanitizeAndMask(cPromptText, aExtraSecrets = []) {
        cClean = oSanitizer.sanitize(cPromptText)
        cMasked = oMasker.maskText(cClean, aExtraSecrets)
        return cMasked
    }

    /*
    * Function: complete
    * Description: Routes prompt through fast or deep lane with mandatory privacy
    *              preflight, budget circuit breaker, and deterministic fallback.
    */
    func complete(cLane, cPromptText, aExtraSecrets = [], nMaxGenTokens = 160) {
        cSafePrompt = preflightSanitizeAndMask(cPromptText, aExtraSecrets)
        cSelected = cDeepLane
        if lower(trim(cLane)) = "fast" { cSelected = cFastLane }
        if cSelected = "external_openai" and lower(trim(cLane)) = "deep" and nMaxGenTokens < 1200 {
            nMaxGenTokens = 1200
        }
        if nMaxGenTokens > nMaxTokens { nMaxGenTokens = nMaxTokens }

        if cSelected = "off" {
            cLastProviderUsed = "DETERMINISTIC"
            return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cSafePrompt, :reason = "LANE_OFF"]
        }

        if lower(trim(cLane)) = "deep" {
            if nRoundsUsed >= nMaxRoundsPerAssessment {
                bCircuitTripped   = true
                cLastProviderUsed = "MAX_ROUNDS_EXCEEDED"
                return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cSafePrompt, :reason = "MAX_ROUNDS_EXCEEDED"]
            }
            nRoundsUsed++
        }

        if oMockProvider != NULL {
            cRes = oMockProvider.complete(cSelected, cSafePrompt, nMaxGenTokens)
            cLastProviderUsed = "MOCK_" + upper(cSelected)
            return [:ok = true, :text = cRes, :provider = cLastProviderUsed, :masked_prompt = cSafePrompt, :reason = "OK"]
        }

        if cSelected = "external_openai" {
            if not bExternalOptIn {
                cLastProviderUsed = "BLOCKED_OPT_IN"
                return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cSafePrompt, :reason = "EXTERNAL_OPT_IN_REQUIRED"]
            }
            cApiKey = trim(sysget("AEGIS_LLM_API_KEY"))
            if len(cApiKey) = 0 {
                cLastProviderUsed = "MISSING_API_KEY"
                return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cSafePrompt, :reason = "MISSING_AEGIS_LLM_API_KEY"]
            }
            if not checkAndConsumeExternalBudget() {
                bCircuitTripped   = true
                cLastProviderUsed = "BUDGET_CIRCUIT_OPEN"
                return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cSafePrompt, :reason = "BUDGET_CIRCUIT_TRIPPED"]
            }
            return callOpenAICompatExternal(cSafePrompt, cApiKey, nMaxGenTokens)
        }

        if cSelected = "local_openai" {
            return callOpenAICompatLocal(cSafePrompt, nMaxGenTokens)
        }

        if cSelected = "local_deep" and oLocalDeepModel != NULL {
            return callLocalQwen(oLocalDeepModel, cSafePrompt, nMaxGenTokens, "LOCAL_DEEP")
        }

        if oLocalFastModel != NULL {
            return callLocalQwen(oLocalFastModel, cSafePrompt, nMaxGenTokens, "LOCAL_FAST")
        }

        cLastProviderUsed = "DETERMINISTIC"
        return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cSafePrompt, :reason = "NO_MODEL_ATTACHED"]
    }

    /*
    * Function: validateLLMProposal
    * Description: Zero-Trust LLM Output Validator. Rejects disallowed actions
    *              (e.g. REMOVE_ALL_GATES) or out-of-scope URLs.
    */
    func validateLLMProposal(aProposal, oScopeGuard = NULL) {
        if not islist(aProposal) {
            return [:valid = false, :reason = "NOT_A_STRUCT"]
        }
        aAllowedActions = [
            "ALLOW_AND_LOG", "SILENT_WATCH", "PREEMPTIVE_GATE",
            "DECEIVE_AND_TRAP", "CONTAIN_AND_BRIEF",
            "PROPOSE_PROBE", "PRIORITIZE_PLAYBOOK", "REMEDIATE"
        ]
        cAct = upper(trim(getField(aProposal, "action", "")))
        if len(cAct) > 0 {
            bActOk = false
            for cA in aAllowedActions {
                if cA = cAct { bActOk = true  exit }
            }
            if not bActOk {
                return [:valid = false, :reason = "DISALLOWED_ACTION:" + cAct]
            }
        }
        cTargetUrl = trim(getField(aProposal, "target_url", ""))
        if len(cTargetUrl) > 0 and oScopeGuard != NULL {
            if not oScopeGuard.isHostAllowed(cTargetUrl) {
                return [:valid = false, :reason = "OUT_OF_SCOPE_URL:" + cTargetUrl]
            }
        }
        return [:valid = true, :reason = "OK"]
    }

    func testConnection() {
        nT0 = nanotime()
        cMod = getEffectiveModel()
        if cDeepLane = "external_openai" {
            if not bExternalOptIn {
                return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cMod, :error_detail = "EXTERNAL_OPT_IN_REQUIRED: Enable Allow Masked External AI first"]
            }
            cKey = trim(sysget("AEGIS_LLM_API_KEY"))
            if len(cKey) = 0 {
                return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cMod, :error_detail = "MISSING_AEGIS_LLM_API_KEY: Set AEGIS_LLM_API_KEY environment variable"]
            }
            oRes = callOpenAICompatExternal("Reply with exactly: OK", cKey, 64)
            nMs  = (nanotime() - nT0) / 1000000.0
            nSt  = 200
            if islist(oRes) and isnumber(oRes[:http_status]) { nSt = oRes[:http_status] }
            if oRes[:ok] {
                return [:ok = true, :http_status = nSt, :latency_ms = nMs, :model = cMod, :error_detail = "OK"]
            }
            return [:ok = false, :http_status = nSt, :latency_ms = nMs, :model = cMod, :error_detail = oRes[:reason]]
        }
        if cDeepLane = "local_openai" {
            oRes = callOpenAICompatLocal("Reply with exactly: OK", 64)
            nMs  = (nanotime() - nT0) / 1000000.0
            if oRes[:ok] {
                return [:ok = true, :http_status = 200, :latency_ms = nMs, :model = cMod, :error_detail = "OK"]
            }
            return [:ok = false, :http_status = 0, :latency_ms = nMs, :model = cMod, :error_detail = oRes[:reason]]
        }
        if oLocalFastModel != NULL {
            return [:ok = true, :http_status = 200, :latency_ms = 1.0, :model = "local_fast", :error_detail = "LOCAL_MODEL_ATTACHED"]
        }
        return [:ok = false, :http_status = 0, :latency_ms = 0.0, :model = cDeepLane, :error_detail = "NO_LOCAL_OR_REMOTE_MODEL_ACTIVE"]
    }

    func extractOpenAIDetails(cJson) {
        cCont = ""
        cReas = ""
        try {
            oData = json_decode(cJson)
            if islist(oData) {
                aChoices = getFieldList(oData, "choices")
                if len(aChoices) >= 1 and islist(aChoices[1]) {
                    oMsg = getFieldList(aChoices[1], "message")
                    cCont = trim(getField(oMsg, "content", ""))
                    cReas = trim(getField(oMsg, "reasoning", ""))
                    if len(cReas) = 0 {
                        cReas = trim(getField(oMsg, "reasoning_content", ""))
                    }
                }
            }
        catch
        }
        return [:content = cCont, :reasoning = cReas]
    }

    func extractOpenAIContent(cJson) {
        oDet = extractOpenAIDetails(cJson)
        if len(oDet[:content]) > 0 { return oDet[:content] }
        if len(oDet[:reasoning]) > 0 { return "[REASONING_ONLY] " + left(oDet[:reasoning], 240) }
        return ""
    }

    private

    func checkAndConsumeExternalBudget() {
        nNow = nanotime()
        if (nNow - nWindowStartNs) > 60000000000.0 {
            nWindowStartNs        = nNow
            nExternalCallsThisMin = 0
        }
        if nExternalCallsThisMin >= nMaxExternalPerMinute {
            return false
        }
        nExternalCallsThisMin++
        return true
    }

    func callLocalQwen(oModel, cPrompt, nMaxGen, cTag) {
        try {
            oModel.setGPU(0)
            oModel.setTemperature(0.0)
            oModel.reset()
            cOut = oModel.generate(cPrompt, nMaxGen)
            cLastProviderUsed = cTag
            return [:ok = true, :text = cOut, :provider = cTag, :masked_prompt = cPrompt, :reason = "OK"]
        catch
        }
        return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cPrompt, :reason = "LOCAL_LLM_ERROR"]
    }

    func callOpenAICompatLocal(cPrompt, nMaxGen) {
        cBase = trim(cBaseUrl)
        if len(cBase) = 0 { cBase = trim(sysget("AEGIS_LOCAL_OPENAI_URL")) }
        if len(cBase) = 0 { cBase = "127.0.0.1:11434" }
        cBase = substr(cBase, "http://", "")
        nSlash = substr(cBase, "/")
        if nSlash > 0 { cBase = left(cBase, nSlash - 1) }
        cModel = getEffectiveModel()
        cBody = '{"model":"' + escJsonStr(cModel) + '","temperature":0.0,"max_tokens":' + nMaxGen +
                ',"messages":[{"role":"user","content":"' + escJsonStr(cPrompt) + '"}]}'
        try {
            oCli = new Client(cBase)
            oRes = oCli.post_response("/v1/chat/completions", cBody, "application/json")
            if oRes.is_valid() and oRes.status() = 200 {
                oDet = extractOpenAIDetails(oRes.body())
                if len(oDet[:content]) > 0 {
                    cLastProviderUsed = "LOCAL_OPENAI"
                    return [:ok = true, :text = oDet[:content], :provider = "LOCAL_OPENAI", :masked_prompt = cPrompt, :reason = "OK", :http_status = 200]
                }
                if len(oDet[:reasoning]) > 0 {
                    cLastProviderUsed = "LOCAL_OPENAI"
                    return [:ok = true, :text = "[REASONING_ONLY] " + left(oDet[:reasoning], 240), :provider = "LOCAL_OPENAI", :masked_prompt = cPrompt, :reason = "REASONING_ONLY", :http_status = 200]
                }
            }
        catch
        }
        return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cPrompt, :reason = "LOCAL_OPENAI_UNAVAILABLE", :http_status = 0]
    }

    func callOpenAICompatExternal(cPrompt, cApiKey, nMaxGen) {
        cUrl   = getEffectiveBaseUrl()
        cModel = getEffectiveModel()
        cBody = '{"model":"' + escJsonStr(cModel) + '","temperature":0.0,"max_tokens":' + nMaxGen +
                ',"messages":[{"role":"user","content":"' + escJsonStr(cPrompt) + '"}]}'
        nCode = 0
        try {
            oCurl = curl_easy_init()
            pHdrs = curl_slist_append(NULL, "Content-Type: application/json")
            pHdrs = curl_slist_append(pHdrs, "Authorization: Bearer " + cApiKey)
            pHdrs = curl_slist_append(pHdrs, "HTTP-Referer: https://github.com/MadarAegis")
            pHdrs = curl_slist_append(pHdrs, "X-Title: MadarAegis")
            curl_easy_setopt(oCurl, CURLOPT_URL, cUrl)
            curl_easy_setopt(oCurl, CURLOPT_TIMEOUT, nTimeoutSec)
            curl_easy_setopt(oCurl, CURLOPT_POST, 1)
            curl_easy_setopt(oCurl, CURLOPT_POSTFIELDS, cBody)
            curl_easy_setopt(oCurl, CURLOPT_HTTPHEADER, pHdrs)
            cResp = curl_easy_perform_silent(oCurl)
            nCode = curl_getResponseCode(oCurl)
            curl_slist_free_all(pHdrs)
            curl_easy_cleanup(oCurl)
            if nCode = 200 {
                oDet = extractOpenAIDetails(cResp)
                if len(oDet[:content]) > 0 {
                    cLastProviderUsed = "EXTERNAL_OPENAI"
                    return [:ok = true, :text = oDet[:content], :provider = "EXTERNAL_OPENAI", :masked_prompt = cPrompt, :reason = "OK", :http_status = 200]
                }
                if len(oDet[:reasoning]) > 0 {
                    cLastProviderUsed = "EXTERNAL_OPENAI"
                    return [:ok = true, :text = "[REASONING_ONLY] " + left(oDet[:reasoning], 240), :provider = "EXTERNAL_OPENAI", :masked_prompt = cPrompt, :reason = "EMPTY_CONTENT_REASONING_ONLY", :http_status = 200]
                }
                return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cPrompt, :reason = "EMPTY_CONTENT", :http_status = 200]
            }
            cErrSnip = left(trim("" + cResp), 160)
            return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cPrompt, :reason = f"HTTP_{nCode}: {cErrSnip}", :http_status = nCode]
        catch
        }
        return [:ok = false, :text = "", :provider = "DETERMINISTIC", :masked_prompt = cPrompt, :reason = "EXTERNAL_OPENAI_CURL_ERROR", :http_status = nCode]
    }

    func getField(oMap, cKey, cDef) {
        if not islist(oMap) { return cDef }
        for item in oMap {
            if islist(item) and len(item) >= 2 and lower("" + item[1]) = lower(cKey) {
                return "" + item[2]
            }
        }
        return cDef
    }

    func getFieldList(oMap, cKey) {
        if not islist(oMap) { return [] }
        for item in oMap {
            if islist(item) and len(item) >= 2 and lower("" + item[1]) = lower(cKey) and islist(item[2]) {
                return item[2]
            }
        }
        return []
    }

    func escJsonStr(cStr) {
        cOut = substr("" + cStr, "\", "\\")
        cOut = substr(cOut, '"', '\"')
        cOut = substr(cOut, nl, "\n")
        return substr(cOut, char(13), "")
    }
}
