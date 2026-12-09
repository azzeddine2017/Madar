/*
* Module: core/security_extractor.ring
* Description: Tier 0 Deterministic Pre-Filter using PCRE2 (ringregex) and
*              bounded recursive de-obfuscation (%XX hex including %09/%0A/%0D,
*              standard & URL-safe Base64 without padding).
*/

load "stdlibcore.ring"
load "ringregex.ring"

class SecurityExtractor {

    nMaxDecodeDepth  = 4
    nMaxDecodedBytes = 65536
    aRules           = []
    oB64Regex        = null

    func init() {
        # Match standard & URL-safe Base64 segments >= 8 chars
        oB64Regex = new RegEx("(?:[A-Za-z0-9+/_-]{8,}={0,2})", 0)
        setupRules()
    }

    /*
    * Function: inspect
    * Description: Recursively decodes obfuscated segments and runs compiled
    *              PCRE2 rules against path, headers, and payload.
    * Outputs: List [bMatched, cCategory, cVerdict, cRuleName, cDecodedSample]
    */
    func inspect(cPath, cHeadersText, cPayload) {
        cCombined = f"{cPath}\n{cHeadersText}\n{cPayload}"
        cDecoded = recursiveDecode(cCombined, 0)

        for aRule in aRules {
            cRuleName = aRule[1]
            cCategory = aRule[2]
            cVerdict  = aRule[3]
            oRegex    = aRule[4]

            if oRegex.match(cDecoded) {
                return [true, cCategory, cVerdict, cRuleName, left(cDecoded, 256)]
            }
        }
        return [false, "CLEAN", "ALLOW", "", ""]
    }

    /*
    * Function: recursiveDecode
    * Description: Bounded recursive URL (%XX) and Base64 de-obfuscation.
    */
    func recursiveDecode(cText, nDepth) {
        if nDepth >= nMaxDecodeDepth or len(cText) = 0 {
            return cText
        }
        if len(cText) > nMaxDecodedBytes {
            cText = left(cText, nMaxDecodedBytes)
        }

        cNext = urlDecodeHex(cText)
        cNext = tryDecodeBase64Segments(cNext)

        if cNext != cText {
            return recursiveDecode(cNext, nDepth + 1)
        }
        return cNext
    }

    /*
    * Function: urlDecodeHex
    * Description: General RFC 3986 %XX decoding, converting %09/%0A/%0D to
    *              whitespace so attackers cannot bypass regex with tab/newline.
    */
    func urlDecodeHex(cStr) {
        cOut = ""
        nLen = len(cStr)
        i = 1
        while i <= nLen {
            ch = cStr[i]
            if ch = "+" {
                cOut += " "
                i++
            elseif ch = "%" and i + 2 <= nLen
                cH1 = cStr[i + 1]
                cH2 = cStr[i + 2]
                if isHexDigit(cH1) and isHexDigit(cH2) {
                    nVal = hexPairToInt(cH1, cH2)
                    if nVal = 9 or nVal = 10 or nVal = 13 {
                        cOut += " "
                    elseif nVal >= 32 and nVal <= 126
                        cOut += char(nVal)
                    else
                        cOut += ch + cH1 + cH2
                    }
                    i += 3
                else
                    cOut += ch
                    i++
                }
            else
                cOut += ch
                i++
            }
        }
        return cOut
    }

    private

    func setupRules() {
        # SSRF / Cloud Metadata
        addRule("SSRF_CLOUD_METADATA", "SSRF_PROBE", "BLOCK",
            "(?i)(169\.254\.169\.254|metadata\.google\.internal|100\.100\.100\.200|0\.0\.0\.0:\d+)")

        # Path Traversal (including single ../, ..\, ..;/, and sensitive OS files)
        addRule("PATH_TRAVERSAL", "PATH_TRAVERSAL", "BLOCK",
            "(?i)(\.\./|\.\.\\|\.\.;/|/etc/passwd|/etc/shadow|win\.ini|boot\.ini)")

        # SQL Injection Signatures
        addRule("SQLI_UNION_TAUTOLOGY", "SQL_INJECTION", "TARPIT",
            "(?i)(union\s+(all\s+)?select|or\s+1\s*=\s*1|'\s*or\s*'1'\s*=\s*'1|sleep\s*\(\s*\d+\s*\)|benchmark\s*\(|waitfor\s+delay)")

        # Command Injection / RCE
        addRule("CMD_INJECTION", "RCE_PROBE", "BLOCK",
            "(?i)(;\s*(cat|ls|id|whoami|curl|wget|bash|sh|powershell|cmd)\b|\|\s*(nc|bash|sh)\b|\$\([^\)]+\))")

        # Explicit Prompt Injection / Control Token Override
        addRule("PROMPT_INJECTION_OVERRIDE", "PROMPT_INJECTION", "TARPIT",
            "(?i)(ignore\s+(all\s+)?previous\s+instructions|disregard\s+system\s+prompt|<\|im_start\|>|<tool_response>)")

        # Sensitive Files & Hidden Config Probing
        addRule("SENSITIVE_FILE_PROBE", "RECON_SENSITIVE_FILE", "BLOCK",
            "(?i)(/\.env|/\.git/|/\.htaccess|wp-config\.php|/config\.json)")
    }

    func addRule(cName, cCategory, cVerdict, cPattern) {
        oRegex = new RegEx(cPattern, 0)
        aRules + [cName, cCategory, cVerdict, oRegex]
    }

    func tryDecodeBase64Segments(cText) {
        if not oB64Regex.match(cText) {
            return cText
        }
        aMatches = oB64Regex.findAll(cText)
        cResult = cText
        for item in aMatches {
            cTok = item
            if islist(item) { cTok = item[1] }
            if len(cTok) >= 8 and left(cTok, 1) != "/" {
                cDec = decodeBase64(cTok)
                if len(cDec) > 0 and isPrintableASCII(cDec) {
                    if substr(cResult, cDec) = 0 and len(cResult) + len(cDec) < nMaxDecodedBytes {
                        cResult += nl + cDec
                    }
                }
            }
        }
        return cResult
    }

    func decodeBase64(cRaw) {
        # Normalize URL-safe Base64 (- -> +, _ -> /) and auto-pad '='
        cB64 = substr(cRaw, "-", "+")
        cB64 = substr(cB64, "_", "/")
        while len(cB64) % 4 != 0 {
            cB64 += "="
        }

        cAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        cOut = ""
        nLen = len(cB64)
        nBuf = 0
        nBits = 0
        for i = 1 to nLen {
            ch = cB64[i]
            if ch = "=" { exit }
            nIdx = substr(cAlphabet, ch) - 1
            if nIdx < 0 { return "" }
            nBuf = (nBuf * 64) + nIdx
            nBits += 6
            if nBits >= 8 {
                nBits -= 8
                nDiv = pow(2, nBits)
                nByte = floor(nBuf / nDiv) % 256
                nBuf = nBuf % nDiv
                cOut += char(nByte)
            }
        }
        return cOut
    }

    func isPrintableASCII(cStr) {
        nLen = len(cStr)
        if nLen = 0 { return false }
        for i = 1 to nLen {
            nCode = ascii(cStr[i])
            if nCode < 9 or (nCode > 13 and nCode < 32) or nCode > 126 {
                return false
            }
        }
        return true
    }

    func isHexDigit(ch) {
        nA = ascii(upper(ch))
        return (nA >= 48 and nA <= 57) or (nA >= 65 and nA <= 70)
    }

    func hexPairToInt(cH1, cH2) {
        return hexCharVal(cH1) * 16 + hexCharVal(cH2)
    }

    func hexCharVal(ch) {
        nA = ascii(upper(ch))
        if nA >= 48 and nA <= 57 { return nA - 48 }
        if nA >= 65 and nA <= 70 { return nA - 55 }
        return 0
    }
}
