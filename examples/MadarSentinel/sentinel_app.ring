/*
* Module: sentinel_app.ring
* Description: Core 3-Tier pipeline orchestrator (SentinelApp) for MadarSentinel.
*              - Tier 0: BehavioralAnalyzer (RingTensor) + SecurityExtractor (PCRE2 + Hex/B64)
*              - Tier 1: ThreatRadar (BgeModel + MadarVectorDB .vec/.idx/.meta + TwoTierMemory)
*              - Tier 2: Scoped Cognitive Judge (Qwen + MadarContextManager + skills/)
*/  

load "madar_ai.ring"
load "core/sanitizer.ring"
load "core/security_extractor.ring"
load "core/behavioral_dataframe.ring"
load "core/threat_radar.ring"
load "core/tarpit_engine.ring"
load "core/privacy_vault.ring"
load "core/html_sanitizer.ring"

class SentinelApp {

    oSanitizer      = NULL
    oExtractor      = NULL
    oBehavioral     = NULL
    oRadar          = NULL
    oTarpit         = NULL
    oVault          = NULL
    oHtmlSanitizer  = NULL
    oLLM            = NULL
    oContextMgr     = NULL

    bFastMode       = true
    cPolicyMode     = "smart-mask"
    bHasLLM         = false
    cSkillPromptInj = ""
    cSkillApiRecon  = ""

    nTotalReqs         = 0
    nBlockedReqs       = 0
    nTarpitReqs        = 0
    nAllowedReqs       = 0
    nSecretsRedacted   = 0
    nInjectionsCleaned = 0
    aRecentIncidents   = []
    nMaxIncidents      = 20

    # Fast-Path Allow Cache (max 2000 entries, 60s TTL)
    aAllowCache      = []     # [ [cCacheKey, nExpireNs], ... ]
    nMaxAllowCache   = 2000
    nAllowCacheTtlNs = 60000000000

    func init(bFast = true, cBgePath = "", cLlmPath = "") {
        bFastMode   = bFast
        oSanitizer  = new SentinelSanitizer()
        oExtractor  = new SecurityExtractor()
        oBehavioral    = new BehavioralAnalyzer()
        oRadar         = new ThreatRadar(cBgePath)
        oTarpit        = new TarpitEngine()
        oVault         = new PrivacyVault()
        oHtmlSanitizer = new HtmlSanitizer(oExtractor, oSanitizer, oRadar)

        loadScopedSkills()

        if not bFastMode {
            initTier2Model(cLlmPath)
        }
    }

    /*
    * Function: inspectRequest
    * Description: Executes the stateless 3-Tier inspection pipeline.
    * Outputs: JSON-formatted verdict string
    */
    func inspectRequest(cIP, cSessionId, cMethod, cPath, cHeadersText, cPayload, nTimestampNs = 0) {
        aRes = inspectDetailed(cIP, cSessionId, cMethod, cPath, cHeadersText, cPayload, nTimestampNs)
        return aRes[8]
    }

    /*
    * Function: inspectDetailed
    * Description: Returns [cVerdict, nTier, cCategory, nConfidence, cTrapBody, nTrapStatus, nLatencyMs, cJSON]
    */
    func inspectDetailed(cIP, cSessionId, cMethod, cPath, cHeadersText, cPayload, nTimestampNs = 0) {
        nStartNs = nanotime()
        nTotalReqs++

        # --- Tier 0.0: Active TTL IP Ban Check ---
        if oBehavioral.isBanned(cIP) {
            recordIncident(cIP, cPath, "BLOCK", 0, "IP_TTL_BAN")
            return makeResult("BLOCK", 0, "IP_TTL_BAN", 1.0, cPath, nStartNs)
        }

        # --- Tier 0A: Behavioral Timing Analysis (Always track cIP independently) ---
        aBeh = oBehavioral.recordIPAndSession(cIP, cSessionId, nTimestampNs)
        if aBeh[1] = true {
            oBehavioral.banIP(cIP, 60)
            recordIncident(cIP, cPath, "TARPIT", 0, aBeh[2])
            return makeResult("TARPIT", 0, aBeh[2], 0.95, cPath, nStartNs)
        }

        # --- Tier 0B: Deterministic PCRE2 + Recursive Hex/Base64 Decode ---
        aExt = oExtractor.inspect(cPath, cHeadersText, cPayload)
        if aExt[1] = true {
            recordIncident(cIP, cPath, aExt[3], 0, aExt[2])
            return makeResult(aExt[3], 0, aExt[2], 0.99, cPath, nStartNs)
        }

        # --- Tier 0.5A: Bypass Tier 1 for Simple Static/GET Requests ---
        if isSimpleStaticGet(cMethod, cPath, cPayload) {
            return makeResult("ALLOW", 0, "STATIC_GET_FASTPATH", 1.0, cPath, nStartNs)
        }

       # --- Tier 0.5B: Fast-Path Allow Cache (<0.5ms for repeated benign traffic) ---
        bCanCache = (len(cPayload) <= 1024)
        cCacheKey = ""
        if bCanCache {
            cCacheKey = normalizeCacheKey(cMethod, cPath, cPayload)
            if checkAllowCache(cCacheKey) {
                return makeResult("ALLOW", 0, "FASTPATH_CACHE_HIT", 1.0, cPath, nStartNs)
            }
        }

        # --- Tier 1: Semantic Threat Radar (BGE-M3 + MadarVectorDB) ---
        cInspectText = f"{cMethod} {cPath}\n{cPayload}"
        cSanitized = oSanitizer.sanitizeText(cInspectText)
        aRad = oRadar.evaluate(cSanitized)
        cVerdict    = aRad[1]
        cCategory   = aRad[2]
        nConfidence = aRad[3]

        if cVerdict = "BLOCK" or cVerdict = "TARPIT" {
            recordIncident(cIP, cPath, cVerdict, 1, cCategory)
            return makeResult(cVerdict, 1, cCategory, nConfidence, cPath, nStartNs)
        }

        if cVerdict = "GRAY_ZONE" {
            if bFastMode or not bHasLLM {
                if nConfidence >= 0.70 {
                    recordIncident(cIP, cPath, "TARPIT", 1, cCategory)
                    return makeResult("TARPIT", 1, cCategory, nConfidence, cPath, nStartNs)
                }
                return makeResult("ALLOW", 1, "GRAY_ZONE_FAST_ALLOW", nConfidence, cPath, nStartNs)
            }
            # --- Tier 2: Scoped Cognitive Judge ---
            aTier2 = evaluateTier2(cSanitized, cCategory)
            if (aTier2[1] = "BLOCK" or aTier2[1] = "TARPIT") and aTier2[3] >= 0.85 {
                oRadar.promoteToWorkingKB(cSanitized, aTier2[2], "HIGH", aTier2[1])
                recordIncident(cIP, cPath, aTier2[1], 2, aTier2[2])
            }
            if aTier2[1] = "ALLOW" and bCanCache {
                putAllowCache(cCacheKey)
            }
            return makeResult(aTier2[1], 2, aTier2[2], aTier2[3], cPath, nStartNs)
        }

        if bCanCache { putAllowCache(cCacheKey) }
        return makeResult("ALLOW", 1, cCategory, nConfidence, cPath, nStartNs)
    }

    func setPolicyMode(cMode) {
        cLow = lower(trim(cMode))
        if cLow = "smart-mask" or cLow = "strict-block" or cLow = "audit-only" {
            cPolicyMode = cLow
            return true
        }
        return false
    }

    func getStatusJSON() {
        cMode = "full-cognitive"
        if bFastMode { cMode = "fast-mode" }
        return '{"status":"healthy","mode":"' + cMode + '","policy_mode":"' + cPolicyMode + '","vector_db":' + oRadar.bHasVectorDB +
            ',"llm_active":' + bHasLLM + ',"total_requests":' + nTotalReqs +
            ',"allowed":' + nAllowedReqs + ',"tarpit":' + nTarpitReqs +
            ',"blocked":' + nBlockedReqs + ',"secrets_redacted":' + nSecretsRedacted +
            ',"injections_cleaned":' + nInjectionsCleaned +
            ',"custom_secrets_count":' + len(oVault.aCustomSecrets) +
            ',"base_kb_count":' + oRadar.baseCount() +
            ',"working_kb_count":' + oRadar.workingCount() + '}'
    }

    /*
    * Function: recordRedaction
    * Description: Logs secret redaction counts & categories ONLY (zero raw secrets).
    */
    func recordRedaction(nCount, aCategories) {
        if nCount <= 0 { return }
        nSecretsRedacted += nCount
        cSummary = oVault.formatSummary(nCount, aCategories)
        recordIncident("outbound_ai", "/v1/*", "REDACT", 0, cSummary)
    }

    /*
    * Function: recordInjectionCleaned
    * Description: Increments injection-cleaned counter and records safe reason.
    */
    func recordInjectionCleaned(cSource, aReasons) {
        nInjectionsCleaned++
        cCat = "INDIRECT_INJECTION"
        if islist(aReasons) and len(aReasons) > 0 {
            cCat = aReasons[1]
        }
        recordIncident("outbound_shield", cSource, "SANITIZED", 0, cCat)
    }

    func getIncidentsJSON() {
        cItems = ""
        nLen = len(aRecentIncidents)
        for i = nLen to 1 step -1 {
            aEv = aRecentIncidents[i]
            if len(cItems) > 0 { cItems += "," }
            cItems += '{"ip":"' + oSanitizer.safeToJSON(aEv[1]) +
                '","path":"' + oSanitizer.safeToJSON(aEv[2]) +
                '","verdict":"' + aEv[3] +
                '","tier":' + aEv[4] +
                ',"category":"' + oSanitizer.safeToJSON(aEv[5]) + '"}'
        }
        return '{"incidents":[' + cItems + ']}'
    }

    private

    func isSimpleStaticGet(cMethod, cPath, cPayload) {
        if upper(cMethod) != "GET" { return false }
        if len(trim(cPayload)) > 0 { return false }
        if substr(cPath, "?") > 0 { return false }
        cLow = lower(cPath)
        if cLow = "/health" or cLow = "/favicon.ico" { return true }
        aStaticExts = [".css", ".js", ".png", ".jpg", ".jpeg", ".gif", ".svg", ".ico", ".woff", ".woff2", ".map"]
        for cExt in aStaticExts {
            if right(cLow, len(cExt)) = cExt { return true }
        }
        return false
    }

    func checkAllowCache(cKey) {
        nNow = nanotime()
        nLen = len(aAllowCache)
        for i = nLen to 1 step -1 {
            if aAllowCache[i][2] <= nNow {
                del(aAllowCache, i)
            elseif aAllowCache[i][1] = cKey
                return true
            }
        }
        return false
    }

    func putAllowCache(cKey) {
        if len(aAllowCache) >= nMaxAllowCache {
            del(aAllowCache, 1)
        }
        aAllowCache + [cKey, nanotime() + nAllowCacheTtlNs]
    }

    func recordIncident(cIP, cPath, cVerdict, nTier, cCategory) {
        if len(aRecentIncidents) >= nMaxIncidents {
            del(aRecentIncidents, 1)
        }
        aRecentIncidents + [cIP, left(cPath, 120), cVerdict, nTier, cCategory]
    }

    func loadScopedSkills() {
        if fexists("skills/skill_prompt_injection.md") {
            cSkillPromptInj = read("skills/skill_prompt_injection.md")
        }
        if fexists("skills/skill_api_recon.md") {
            cSkillApiRecon = read("skills/skill_api_recon.md")
        }
    }

    func initTier2Model(cLlmPath) {
        if cLlmPath = "" {
            aCandidates = [
                "../../models/qwen2.5-0.5b-instruct-q4_0.gguf",
                "models/qwen2.5-0.5b-instruct-q4_0.gguf"
            ]
            for cPath in aCandidates {
                if fexists(cPath) { cLlmPath = cPath; exit }
            }
        }
        if len(cLlmPath) > 0 and fexists(cLlmPath) {
            try {
                oLLM = model_open(cLlmPath)
                try { oLLM.setGPU(1) catch }
                oLLM.setTemperature(0.0)
                oLLM.setMaxTokens(64)
                oContextMgr = new MadarContextManager(2048, 64)
                bHasLLM = true
            catch
                bHasLLM = false
            }
        }
    }

    func evaluateTier2(cSanitized, cCategory) {
        cSkill = cSkillApiRecon
        if substr(cCategory, "PROMPT") > 0 { cSkill = cSkillPromptInj }
        cWrapped = oSanitizer.wrapUntrusted(cSanitized)
        cPrompt = f"<|im_start|>system\n{cSkill}<|im_end|>\n<|im_start|>user\n{cWrapped}<|im_end|>\n<|im_start|>assistant\n"

        try {
            cOut = oLLM.generate(cPrompt, 48)
            cUpper = upper(cOut)
            if substr(cUpper, "BLOCK") > 0 {
                return ["BLOCK", cCategory, 0.92]
            elseif substr(cUpper, "TARPIT") > 0
                return ["TARPIT", cCategory, 0.92]
            }
            return ["ALLOW", "TIER2_CLEARED", 0.85]
        catch
            return ["TARPIT", cCategory, 0.50]
        }
    }

    func makeResult(cVerdict, nTier, cCategory, nConfidence, cPath, nStartNs) {
        nLatencyMs = (nanotime() - nStartNs) / 1000000.0

        if cVerdict = "BLOCK" {
            nBlockedReqs++
        elseif cVerdict = "TARPIT"
            nTarpitReqs++
        else
            nAllowedReqs++
        }

        cSafeCat = oSanitizer.safeToJSON(cCategory)
        if cVerdict = "TARPIT" {
            aTrap = oTarpit.generateTrap(cCategory, cPath)
            cSafeBody = oSanitizer.safeToJSON(aTrap[3])
            cJSON = '{"status":"ok","verdict":"TARPIT","tier_resolved":' + nTier +
                ',"category":"' + cSafeCat + '","confidence":' + nConfidence +
                ',"trap_response":{"status_code":' + aTrap[1] + ',"content_type":"' + aTrap[2] +
                '","body":"' + cSafeBody + '"},"latency_ms":' + nLatencyMs + '}'
            return [cVerdict, nTier, cCategory, nConfidence, aTrap[3], aTrap[1], nLatencyMs, cJSON]
        }

        cJSON = '{"status":"ok","verdict":"' + cVerdict + '","tier_resolved":' + nTier +
            ',"category":"' + cSafeCat + '","confidence":' + nConfidence +
            ',"latency_ms":' + nLatencyMs + '}'
        return [cVerdict, nTier, cCategory, nConfidence, "", 200, nLatencyMs, cJSON]
    }

    func normalizeCacheKey(cMethod, cPath, cPayload) {
        cRaw = cMethod + ":" + cPath + ":" + cPayload
        cOut = ""
        nLen = len(cRaw)
        bInNum = false
        for i = 1 to nLen {
            ch = cRaw[i]
            if isdigit(ch) {
                if not bInNum {
                    cOut += "#"
                    bInNum = true
                }
            else
                bInNum = false
                cOut += ch
            }
        }
        return cOut
    }
}
