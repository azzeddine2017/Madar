/*
* Module: core/sanitizer.ring
* Description: ChatML & delimiter injection sanitizer for MadarSentinel.
*              Uses case-insensitive PCRE2 (ringregex) to neutralize control
*              tokens, encapsulates untrusted payloads, and strips control
*              bytes (0..31) in safeToJSON.
*/

load "ringregex.ring"

class SentinelSanitizer {

    aControlRegexes = []

    func init() {
        aPatterns = [
            "(?i)<\|im_start\|>",
            "(?i)<\|im_end\|>",
            "(?i)<\|endoftext\|>",
            "(?i)<\|system\|>",
            "(?i)<\|user\|>",
            "(?i)<\|assistant\|>",
            "(?i)<tool_response>",
            "(?i)</tool_response>",
            "(?i)<tool_call>",
            "(?i)</tool_call>",
            "(?i)<UNTRUSTED_PAYLOAD>",
            "(?i)</UNTRUSTED_PAYLOAD>"
        ]
        for cPat in aPatterns {
            aControlRegexes + new RegEx(cPat, 0)
        }
    }

    /*
    * Function: sanitizeText
    * Description: Case-insensitively neutralizes model control tokens from
    *              untrusted input prior to prompt assembly.
    */
    func sanitizeText(cInput) {
        if not isstring(cInput) or len(cInput) = 0 {
            return ""
        }
        cClean = cInput
        for oRx in aControlRegexes {
            if oRx.match(cClean) {
                aMatches = oRx.findAll(cClean)
                for m in aMatches {
                    cTok = m
                    if islist(m) { cTok = m[1] }
                    if len(cTok) > 0 {
                        cClean = substr(cClean, cTok, "[NEUTRALIZED_TOKEN]")
                    }
                }
            }
        }
        return cClean
    }

    /*
    * Function: wrapUntrusted
    * Description: Encapsulates sanitized input strictly inside
    *              <UNTRUSTED_PAYLOAD>...</UNTRUSTED_PAYLOAD> delimiters.
    */
    func wrapUntrusted(cInput) {
        cSafe = sanitizeText(cInput)
        return f"<UNTRUSTED_PAYLOAD>\n{cSafe}\n</UNTRUSTED_PAYLOAD>"
    }

    /*
    * Function: safeToJSON
    * Description: Deterministic JSON string escaping, stripping/escaping all
    *              ASCII control characters (0..31) including NULL bytes.
    */
    func safeToJSON(cInput) {
        if not isstring(cInput) {
            return ""
        }
        cOut = ""
        nLen = len(cInput)
        for i = 1 to nLen {
            ch = cInput[i]
            nCode = ascii(ch)
            if ch = "\" {
                cOut += "\\"
            elseif ch = '"'
                cOut += '\"'
            elseif nCode = 10
                cOut += "\n"
            elseif nCode = 13
                cOut += "\r"
            elseif nCode = 9
                cOut += "\t"
            elseif nCode < 32 or nCode = 127
                # Strip unsafe control characters (e.g., NULL byte)
                cOut += " "
            else
                cOut += ch
            }
        }
        return cOut
    }
}
