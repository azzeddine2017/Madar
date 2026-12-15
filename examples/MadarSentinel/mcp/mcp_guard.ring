/*
* Module: mcp/mcp_guard.ring
* Description: MCP Security Proxy & Middleware (powered by Ring_MCP_SDK).
*              - Outbound Tool-Call Firewall: Protected Path Guard, SecurityExtractor
*                (Cmd/SSRF), and BehavioralAnalyzer (RingTensor) burst circuit breaker.
*              - Inbound Tool-Result Shield: HtmlSanitizer (indirect prompt injection)
*                + PrivacyVault (secret leakage prevention).
*              - Policy Profiles: smart-mask (default), strict-block, audit-only.
*/

load "mcp.ring"
load "../core/sanitizer.ring"
load "../core/security_extractor.ring"
load "../core/behavioral_dataframe.ring"
load "../core/privacy_vault.ring"
load "../core/html_sanitizer.ring"

class McpSecurityMiddleware {

    cPolicy        = "smart-mask"   # smart-mask | strict-block | audit-only
    aAllowedRoots  = []
    aProtectedPats = [
        "/.ssh/", "/.aws/", "/.gnupg/", "/.env", "id_rsa", "id_ed25519",
        "credentials", "appdata/local/google/chrome", "/etc/shadow", "/etc/passwd"
    ]

    oSanitizer     = NULL
    oExtractor     = NULL
    oBehavioral    = NULL
    oVault         = NULL
    oHtmlSanitizer = NULL

    nBlockedCalls  = 0
    nShieldedRes   = 0
    nSecretsMasked = 0

    func init(cPolicyProfile = "smart-mask", aRoots = NULL) {
        setPolicy(cPolicyProfile)
        if islist(aRoots) { aAllowedRoots = aRoots }
        oSanitizer     = new SentinelSanitizer()
        oExtractor     = new SecurityExtractor()
        oBehavioral    = new BehavioralAnalyzer()
        oVault         = new PrivacyVault()
        oHtmlSanitizer = new HtmlSanitizer(oExtractor, oSanitizer, NULL)
    }

    func setPolicy(cPol) {
        cLow = lower(trim(cPol))
        if cLow = "smart-mask" or cLow = "strict-block" or cLow = "audit-only" {
            cPolicy = cLow
        }
    }

    func addAllowedRoot(cRoot) {
        if isstring(cRoot) and len(trim(cRoot)) > 0 {
            aAllowedRoots + normalizePath(cRoot)
        }
    }

    /*
    * Function: run
    * Description: Ring_MCP_SDK Middleware entrypoint (oServer, aReq, oNext).
    */
    func run(oServer, aReq, oNext) {
        vId     = getMapVal(aReq, :id, null)
        cMethod = getMapVal(aReq, :method, "")
        aParams = getMapVal(aReq, :params, [])

        # --- 1. Outbound Tool-Call / Resource-Read Firewall ---
        if cMethod = "tools/call" or cMethod = "resources/read" {
            aCheck = inspectOutboundCall(cMethod, aParams)
            if aCheck[1] = true {
                if cPolicy != "audit-only" {
                    nBlockedCalls++
                    return [
                        :jsonrpc = "2.0",
                        :id = vId,
                        :error = [
                            :code = -32001,
                            :message = f"MadarSentinel MCP Guard Blocked ({aCheck[2]}): {aCheck[3]}"
                        ]
                    ]
                }
            }
        }

        # --- 2. Execute downstream MCP handler ---
        aResp = oNext.handle_message(oServer, aReq)

        # --- 3. Inbound Tool-Result Shield ---
        if (cMethod = "tools/call" or cMethod = "resources/read") and islist(aResp) {
            aShield = shieldInboundResponse(aResp)
            if aShield[1] = true and cPolicy = "strict-block" {
                nBlockedCalls++
                return [
                    :jsonrpc = "2.0",
                    :id = vId,
                    :error = [
                        :code = -32002,
                        :message = "MadarSentinel MCP Guard Blocked poisoned/sensitive tool output (strict-block)"
                    ]
                ]
            }
            aResp = aShield[2]
        }

        return aResp
    }

    /*
    * Function: inspectOutboundCall
    * Description: Checks Protected Path Guard, SecurityExtractor (Cmd/SSRF),
    *              and BehavioralAnalyzer burst circuit breaker.
    * Outputs: [bBlocked, cCategory, cReason]
    */
    func inspectOutboundCall(cMethod, aParams) {
        cTargetName = cMethod
        if islist(aParams) {
            cToolName = getMapVal(aParams, :name, "")
            if len(cToolName) > 0 { cTargetName = cToolName }
        }

        # A. Behavioral burst circuit breaker (RingTensor)
        aBeh = oBehavioral.recordIPAndSession("mcp_client", cTargetName, nanotime())
        if aBeh[1] = true {
            return [true, "RUNAWAY_BURST_CIRCUIT_BREAKER", aBeh[2]]
        }

        # B. Extract arguments / URI
        cFlatArgs = flattenParams(aParams)
        aPaths = extractCandidatePaths(aParams)
        for cP in aPaths {
            cNorm = normalizePath(cP)
            if isProtectedPath(cNorm) {
                return [true, "PROTECTED_PATH_VIOLATION", cP]
            }
            if len(aAllowedRoots) > 0 and not isUnderAllowedRoot(cNorm) {
                return [true, "OUTSIDE_ALLOWED_ROOT", cP]
            }
        }

        # C. SecurityExtractor (Command Injection, SSRF, Path Traversal)
        aExt = oExtractor.inspect("", "", cFlatArgs)
        if aExt[1] = true {
            return [true, aExt[2], aExt[4]]
        }

        return [false, "CLEAN", ""]
    }

    /*
    * Function: shieldInboundResponse
    * Description: Cleans indirect prompt injections & redacts local secrets
    *              from tool/resource text outputs.
    * Outputs: [bWasModifiedOrFlagged, aShieldedResp]
    */
    func shieldInboundResponse(aResp) {
        bFlagged = false
        vRes = getMapVal(aResp, :result, null)
        if not islist(vRes) { return [false, aResp] }

        # tools/call -> result.content = [ [ :type="text", :text="..." ], ... ]
        vContent = getMapVal(vRes, :content, null)
        if islist(vContent) {
            for i = 1 to len(vContent) {
                aItem = vContent[i]
                if islist(aItem) {
                    cTxt = getMapVal(aItem, :text, "")
                    if len(cTxt) > 0 {
                        aClean = shieldText(cTxt)
                        if aClean[1] { bFlagged = true }
                        if cPolicy != "audit-only" {
                            setMapVal(aItem, :text, aClean[2])
                            vContent[i] = aItem
                        }
                    }
                }
            }
            setMapVal(vRes, :content, vContent)
            setMapVal(aResp, :result, vRes)
        }

        # resources/read -> result.contents = [ [ :uri="...", :text="..." ], ... ]
        vContents = getMapVal(vRes, :contents, null)
        if islist(vContents) {
            for i = 1 to len(vContents) {
                aItem = vContents[i]
                if islist(aItem) {
                    cTxt = getMapVal(aItem, :text, "")
                    if len(cTxt) > 0 {
                        aClean = shieldText(cTxt)
                        if aClean[1] { bFlagged = true }
                        if cPolicy != "audit-only" {
                            setMapVal(aItem, :text, aClean[2])
                            vContents[i] = aItem
                        }
                    }
                }
            }
            setMapVal(vRes, :contents, vContents)
            setMapVal(aResp, :result, vRes)
        }

        return [bFlagged, aResp]
    }

    private

    func shieldText(cText) {
        bFlagged = false
        cOut = cText

        # 1. Indirect prompt injection & hidden HTML sanitization
        aHtml = oHtmlSanitizer.clean(cOut)
        if aHtml[2] = true {
            bFlagged = true
            nShieldedRes++
        }
        cOut = aHtml[1]

        # 2. Local secret leakage redaction
        aRed = oVault.redact(cOut, "mcp_outbound")
        if aRed[2] > 0 {
            bFlagged = true
            nSecretsMasked += aRed[2]
        }
        cOut = aRed[1]

        return [bFlagged, cOut]
    }

    func normalizePath(cPath) {
        cOut = lower(trim(cPath))
        cOut = substr(cOut, "\", "/")
        return cOut
    }

    func isProtectedPath(cNormPath) {
        if substr(cNormPath, "..") > 0 { return true }
        for cPat in aProtectedPats {
            if substr(cNormPath, cPat) > 0 { return true }
        }
        # Handle bare ".env" filename at end of path
        if right(cNormPath, 4) = ".env" { return true }
        return false
    }

    func isUnderAllowedRoot(cNormPath) {
        for cRoot in aAllowedRoots {
            if left(cNormPath, len(cRoot)) = cRoot {
                return true
            }
        }
        return false
    }

    func extractCandidatePaths(aParams) {
        aOut = []
        if not islist(aParams) { return aOut }
        cUri = getMapVal(aParams, :uri, "")
        if len(cUri) > 0 { aOut + cUri }
        aArgs = getMapVal(aParams, :arguments, [])
        if islist(aArgs) {
            for cKey in ["path", "file", "file_path", "filepath", "target", "dir", "directory"] {
                cVal = getMapVal(aArgs, cKey, "")
                if len(cVal) > 0 { aOut + cVal }
            }
        }
        return aOut
    }

    func flattenParams(vVal) {
        if isstring(vVal) { return vVal }
        if isnumber(vVal) { return "" + vVal }
        if not islist(vVal) { return "" }
        cOut = ""
        for item in vVal {
            cPart = flattenParams(item)
            if len(cPart) > 0 {
                if len(cOut) > 0 { cOut += " " }
                cOut += cPart
            }
        }
        return cOut
    }

    func getMapVal(aMap, cKey, vDefault) {
        if not islist(aMap) { return vDefault }
        for aPair in aMap {
            if islist(aPair) and len(aPair) >= 2 and lower("" + aPair[1]) = lower("" + cKey) {
                return aPair[2]
            }
        }
        return vDefault
    }

    func setMapVal(aMap, cKey, vNewVal) {
        if not islist(aMap) { return }
        for i = 1 to len(aMap) {
            if islist(aMap[i]) and len(aMap[i]) >= 2 and lower("" + aMap[i][1]) = lower("" + cKey) {
                aMap[i][2] = vNewVal
                return
            }
        }
    }
}
