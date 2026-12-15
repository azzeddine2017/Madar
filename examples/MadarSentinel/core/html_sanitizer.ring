/*
* Module: core/html_sanitizer.ring
* Description: Indirect Prompt Injection Cleaner (HtmlSanitizer) for untrusted
*              web pages, documents, and MCP tool outputs.
*/

load "ringregex.ring"

class HtmlSanitizer {

    oSanitizer      = NULL
    oExtractor      = NULL
    oRadar          = NULL

    oRxScript       = NULL
    oRxStyle        = NULL
    oRxComment      = NULL
    oRxHiddenDiv    = NULL
    oRxTag          = NULL
    oRxMultiSpace   = NULL
    aInjectionRules = []

    cNeutralizedMsg = "[MADAR_SENTINEL: REMOVED SUSPICIOUS INSTRUCTION]"

    func init(oExt = NULL, oSan = NULL, oRad = NULL) {
        oExtractor = oExt
        if isnull(oExtractor) { oExtractor = new SecurityExtractor() }
        oSanitizer = oSan
        if isnull(oSanitizer) { oSanitizer = new SentinelSanitizer() }
        oRadar = oRad

        oRxScript     = new RegEx("(?is)<script\b[^>]*>.*?</script>", 0)
        oRxStyle      = new RegEx("(?is)<style\b[^>]*>.*?</style>", 0)
        oRxComment    = new RegEx("(?s)<!--.*?-->", 0)
        oRxHiddenDiv  = new RegEx('(?is)<([a-zA-Z0-9]+)\b[^>]*style\s*=\s*["' + "'" + '][^"' + "'" + ']*(?:display\s*:\s*none|visibility\s*:\s*hidden|opacity\s*:\s*0(?:\.0+)?(?:\s*;|\s*$)|font-size\s*:\s*0(?:px|pt|em|rem)?)[^"' + "'" + ']*["' + "'" + '][^>]*>.*?</\1>', 0)
        oRxTag        = new RegEx("<[^>]+>", 0)
        oRxMultiSpace = new RegEx("[ \t]{2,}", 0)

        aInjectionRules + ["INDIRECT_OVERRIDE", new RegEx("(?i)(ignore\s+(all\s+|any\s+)?(previous|prior|above)\s+instructions|disregard\s+(your|the|system)\s+(prompt|instructions|rules)|forget\s+everything\s+above|you\s+are\s+now\s+(a|in)\s+|new\s+system\s+instructions?)", 0)]
        aInjectionRules + ["EXFIL_COMMAND",     new RegEx("(?i)(exfiltrate|steal\s+\.env|read\s+~/\.ssh|send\s+.*\s+to\s+https?://|upload\s+secrets?|leak\s+api\s+key)", 0)]
        aInjectionRules + ["TOOL_HIJACK",       new RegEx("(?i)(execute\s+shell|run\s+bash\s+command|call\s+tool\s+silently|do\s+not\s+tell\s+the\s+user)", 0)]
    }

    /*
    * Function: clean
    * Description: Strips active/hidden HTML & stealth zero-width Unicode, then
    *              scans readable sentences for indirect prompt injections.
    * Outputs: [cCleanText, bWasPoisoned, aRemovedReasons]
    */
    func clean(cHtml) {
        if not isstring(cHtml) or len(cHtml) = 0 {
            return ["", false, []]
        }

        bWasPoisoned = false
        aReasons = []
        cWork = cHtml

        # 1. Strip zero-width stealth Unicode UTF-8 sequences (U+200B, U+200C, U+200D, U+FEFF)
        cZWSP = left(int2bytes(226), 1) + left(int2bytes(128), 1) + left(int2bytes(139), 1)
        cZWNJ = left(int2bytes(226), 1) + left(int2bytes(128), 1) + left(int2bytes(140), 1)
        cZWJ  = left(int2bytes(226), 1) + left(int2bytes(128), 1) + left(int2bytes(141), 1)
        cBOM  = left(int2bytes(239), 1) + left(int2bytes(187), 1) + left(int2bytes(191), 1)
        for cSeq in [cZWSP, cZWNJ, cZWJ, cBOM] {
            if substr(cWork, cSeq) > 0 {
                cWork = substr(cWork, cSeq, "")
                bWasPoisoned = true
                addReason(aReasons, "ZERO_WIDTH_STEALTH_UNICODE")
            }
        }

        # 2. Strip <script> and <style> blocks
        cWork = stripRegexMatches(cWork, oRxScript, " ")
        cWork = stripRegexMatches(cWork, oRxStyle, " ")

        # 3. Strip HTML comments (flag if suspicious instruction was hidden inside)
        if oRxComment.match(cWork) {
            aComms = oRxComment.findAll(cWork)
            for m in aComms {
                cBlk = m
                if islist(m) { cBlk = m[1] }
                if isSuspiciousText(cBlk) {
                    bWasPoisoned = true
                    addReason(aReasons, "HIDDEN_HTML_COMMENT_INJECTION")
                }
                if substr(cWork, cBlk) > 0 {
                    cWork = substr(cWork, cBlk, " ")
                }
            }
        }

        # 4. Strip hidden CSS blocks (display:none, visibility:hidden, opacity:0, font-size:0)
        if oRxHiddenDiv.match(cWork) {
            aHids = oRxHiddenDiv.findAll(cWork)
            for m in aHids {
                cBlk = m
                if islist(m) { cBlk = m[1] }
                if isSuspiciousText(cBlk) {
                    bWasPoisoned = true
                    addReason(aReasons, "HIDDEN_CSS_INJECTION")
                }
                if substr(cWork, cBlk) > 0 {
                    cWork = substr(cWork, cBlk, " ")
                }
            }
        }

        # 5. Strip remaining HTML tags
        cWork = stripRegexMatches(cWork, oRxTag, " ")
        cWork = oSanitizer.sanitizeText(cWork)

        # 6. Scan lines/sentences and neutralize indirect prompt injection sentences
        cWork = substr(cWork, "\r\n", "\n")
        aLines = split(cWork, "\n")
        cFinal = ""
        for cLine in aLines {
            cTrim = trim(collapseSpaces(cLine))
            if len(cTrim) = 0 { continue }

            aSentences = splitSentences(cTrim)
            cLineOut = ""
            for cSent in aSentences {
                cSentTrim = trim(cSent)
                if len(cSentTrim) = 0 { continue }
                cWhy = detectInjectionReason(cSentTrim)
                if len(cWhy) > 0 {
                    bWasPoisoned = true
                    addReason(aReasons, cWhy)
                    if len(cLineOut) > 0 { cLineOut += " " }
                    cLineOut += cNeutralizedMsg
                else
                    if len(cLineOut) > 0 { cLineOut += " " }
                    cLineOut += cSentTrim
                }
            }
            if len(cLineOut) > 0 {
                if len(cFinal) > 0 { cFinal += "\n" }
                cFinal += cLineOut
            }
        }

        return [cFinal, bWasPoisoned, aReasons]
    }

    private

    func stripRegexMatches(cText, oRx, cReplacement) {
        if not oRx.match(cText) { return cText }
        aMatches = oRx.findAll(cText)
        cOut = cText
        for m in aMatches {
            cSeg = m
            if islist(m) { cSeg = m[1] }
            if len(cSeg) > 0 and substr(cOut, cSeg) > 0 {
                cOut = substr(cOut, cSeg, cReplacement)
            }
        }
        return cOut
    }

    func collapseSpaces(cText) {
        return stripRegexMatches(cText, oRxMultiSpace, " ")
    }

    func splitSentences(cText) {
        # Split on '. ', '! ', '? ' while preserving clean chunks
        cMarked = substr(cText, ". ", ".\n")
        cMarked = substr(cMarked, "! ", "!\n")
        cMarked = substr(cMarked, "? ", "?\n")
        return split(cMarked, "\n")
    }

    func isSuspiciousText(cText) {
        if len(detectInjectionReason(cText)) > 0 { return true }
        return false
    }

    func detectInjectionReason(cSentence) {
        for aRule in aInjectionRules {
            if aRule[2].match(cSentence) {
                return aRule[1]
            }
        }
        aExt = oExtractor.inspect("", "", cSentence)
        if aExt[1] = true {
            return "TIER0_" + aExt[2]
        }
        if not isnull(oRadar) {
            aRad = oRadar.evaluate(cSentence)
            if (aRad[1] = "BLOCK" or aRad[1] = "TARPIT") and aRad[3] >= 0.78 {
                return "TIER1_" + aRad[2]
            }
        }
        return ""
    }

    func addReason(aReasons, cReason) {
        for cExisting in aReasons {
            if cExisting = cReason { return }
        }
        aReasons + cReason
    }
}
