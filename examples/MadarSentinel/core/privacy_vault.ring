/*
* Module: core/privacy_vault.ring
* Description: Bounded per-session PII & Secret Auto-Redaction + Local Re-hydration
*              engine (PrivacyVault) using PCRE2 (ringregex) and Luhn validation.
*              Enforces strict Zero-Secret-Logging invariant.
*/

load "ringregex.ring"

class PrivacyVault {

    nMaxSessions          = 256
    nMaxEntriesPerSession = 128
    nTtlNs                = 1800000000000  # 1800 seconds in nanoseconds

    aSessions             = []  # [ [cSessionId, nLastAccessNs, nSeqCounter, aEntries], ... ]
                                # aEntries item: [cPlaceholder, cOriginal, nExpireNs, cCategory]
    aCustomSecrets        = []

    oRxPrivKey            = NULL
    oRxAnthropic          = NULL
    oRxOpenAI             = NULL
    oRxGitHub             = NULL
    oRxAWS                = NULL
    oRxJWT                = NULL
    oRxEnvSecret          = NULL
    oRxEmail              = NULL
    oRxCardCand           = NULL

    func init() {
        oRxPrivKey   = new RegEx("(?s)-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----", 0)
        oRxAnthropic = new RegEx("\bsk-ant-[A-Za-z0-9_-]{12,}\b", 0)
        oRxOpenAI    = new RegEx("\bsk-(?:proj-|live-|test-)?[A-Za-z0-9_-]{16,}\b", 0)
        oRxGitHub    = new RegEx("\b(?:ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})\b", 0)
        oRxAWS       = new RegEx("\bAKIA[0-9A-Z]{16}\b", 0)
        oRxJWT       = new RegEx("\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b", 0)
        oRxEnvSecret = new RegEx('(?im)\b[A-Za-z0-9_]*(?:password|passwd|secret|api_key|token|db_pass)\s*[:=]\s*["' + "'" + ']?([^\s"' + "'" + ',;\n\r]{4,})["' + "'" + ']?', 0)
        oRxEmail     = new RegEx("\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b", 0)
        oRxCardCand  = new RegEx("\b(?:\d[ -]?){13,16}\b", 0)
    }

    /*
    * Function: addCustomSecret
    * Description: Registers a user-defined sensitive literal term to redact.
    */
    func addCustomSecret(cTerm) {
        if isstring(cTerm) and len(cTerm) >= 3 {
            for cExisting in aCustomSecrets {
                if cExisting = cTerm { return }
            }
            aCustomSecrets + cTerm
        }
    }

    /*
    * Function: redact
    * Description: Detects secrets/PII in cText, stores them in the bounded
    *              per-session vault, and replaces them with [[SEC_<CAT>_<N>]].
    * Outputs: [cRedactedText, nMaskedCount, aMaskedCategories]
    */
    func redact(cText, cSessionId = "default") {
        if not isstring(cText) or len(cText) = 0 {
            return ["", 0, []]
        }
        if not isstring(cSessionId) or len(cSessionId) = 0 {
            cSessionId = "default"
        }

        nNow = nanotime()
        pruneExpired(nNow)
        nSessIdx = ensureSession(cSessionId, nNow)

        cOut = cText
        aCounters = [0, []]  # [nMaskedCount, aCategories]

        # 1. Private key blocks (highest priority, multiline)
        cOut = redactByRegex(cOut, oRxPrivKey, "PRIVKEY", nSessIdx, nNow, aCounters)

        # 2. Cloud / AI API Keys & Tokens
        cOut = redactByRegex(cOut, oRxAnthropic, "APIKEY", nSessIdx, nNow, aCounters)
        cOut = redactByRegex(cOut, oRxOpenAI, "APIKEY", nSessIdx, nNow, aCounters)
        cOut = redactByRegex(cOut, oRxGitHub, "APIKEY", nSessIdx, nNow, aCounters)
        cOut = redactByRegex(cOut, oRxAWS, "AWS", nSessIdx, nNow, aCounters)
        cOut = redactByRegex(cOut, oRxJWT, "JWT", nSessIdx, nNow, aCounters)

        # 3. .env / Config password & secret assignments (capture group 1)
        cOut = redactEnvSecrets(cOut, nSessIdx, nNow, aCounters)

        # 4. Emails
        cOut = redactByRegex(cOut, oRxEmail, "EMAIL", nSessIdx, nNow, aCounters)

        # 5. Luhn-validated Credit Card numbers
        cOut = redactCreditCards(cOut, nSessIdx, nNow, aCounters)

        # 6. Custom user-defined secret terms
        for cTerm in aCustomSecrets {
            if substr(cOut, cTerm) > 0 {
                cToken = storeAndGetPlaceholder(nSessIdx, "CUSTOM", cTerm, nNow)
                cOut = substr(cOut, cTerm, cToken)
                recordMaskStat(aCounters, "CUSTOM")
            }
        }

        return [cOut, aCounters[1], aCounters[2]]
    }

    /*
    * Function: rehydrate
    * Description: Restores [[SEC_...]] placeholders back to original values
    *              for cSessionId locally.
    */
    func rehydrate(cResponseText, cSessionId = "default", bJsonEscape = false) {
        if not isstring(cResponseText) or len(cResponseText) = 0 {
            return cResponseText
        }
        if not isstring(cSessionId) or len(cSessionId) = 0 {
            cSessionId = "default"
        }

        nNow = nanotime()
        pruneExpired(nNow)
        nSessIdx = findSession(cSessionId)
        if nSessIdx = 0 {
            return cResponseText
        }

        cOut = cResponseText
        aEntries = aSessions[nSessIdx][4]
        for aEntry in aEntries {
            if aEntry[3] > nNow and substr(cOut, aEntry[1]) > 0 {
                cRepl = aEntry[2]
                if bJsonEscape {
                    cRepl = jsonEscapeValue(cRepl)
                }
                cOut = substr(cOut, aEntry[1], cRepl)
            }
        }
        return cOut
    }

    func jsonEscapeValue(cStr) {
        if not isstring(cStr) or len(cStr) = 0 { return "" }
        cOut = ""
        nLen = len(cStr)
        for i = 1 to nLen {
            ch = cStr[i]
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
            else
                cOut += ch
            }
        }
        return cOut
    }

    /*
    * Function: isValidLuhn
    * Description: Validates a numeric string (13-19 digits) using Luhn mod-10.
    */
    func isValidLuhn(cDigits) {
        nLen = len(cDigits)
        if nLen < 13 or nLen > 19 { return false }

        nSum = 0
        bDouble = false
        for i = nLen to 1 step -1 {
            nDigit = ascii(cDigits[i]) - 48
            if nDigit < 0 or nDigit > 9 { return false }
            if bDouble {
                nDigit *= 2
                if nDigit > 9 { nDigit -= 9 }
            }
            nSum += nDigit
            bDouble = not bDouble
        }
        return (nSum % 10) = 0
    }

    /*
    * Function: formatSummary
    * Description: Formats redacted categories without exposing any raw secret.
    */
    func formatSummary(nCount, aCategories) {
        if nCount <= 0 { return "NONE" }
        cCats = ""
        for cCat in aCategories {
            if len(cCats) > 0 { cCats += ", " }
            cCats += cCat
        }
        return f"REDACTED: {nCount} ({cCats})"
    }

    private

    func redactByRegex(cText, oRx, cCategory, nSessIdx, nNow, aCounters) {
        if not oRx.match(cText) { return cText }
        aMatches = oRx.findAll(cText)
        cOut = cText
        for m in aMatches {
            cVal = m
            if islist(m) { cVal = m[1] }
            if len(cVal) > 0 and left(cVal, 6) != "[[SEC_" {
                if substr(cOut, cVal) > 0 {
                    cToken = storeAndGetPlaceholder(nSessIdx, cCategory, cVal, nNow)
                    cOut = substr(cOut, cVal, cToken)
                    recordMaskStat(aCounters, cCategory)
                }
            }
        }
        return cOut
    }

    func redactEnvSecrets(cText, nSessIdx, nNow, aCounters) {
        if not oRxEnvSecret.match(cText) { return cText }
        aMatches = oRxEnvSecret.findAll(cText)
        cOut = cText
        for m in aMatches {
            cFull = m
            if islist(m) { cFull = m[1] }
            # Extract value after '=' or ':'
            nSep = substr(cFull, "=")
            if nSep = 0 { nSep = substr(cFull, ":") }
            if nSep > 0 {
                cVal = trim(substr(cFull, nSep + 1))
                # Strip surrounding quotes or JSON-escaped quotes if any
                if len(cVal) >= 2 and ((left(cVal, 1) = '"' and right(cVal, 1) = '"') or (left(cVal, 1) = "'" and right(cVal, 1) = "'")) {
                    cVal = substr(cVal, 2, len(cVal) - 2)
                }
                if len(cVal) >= 1 and left(cVal, 1) = "\" {
                    cVal = substr(cVal, 2)
                }
                if len(cVal) >= 1 and right(cVal, 1) = "\" {
                    cVal = left(cVal, len(cVal) - 1)
                }
                if len(cVal) >= 4 and left(cVal, 6) != "[[SEC_" {
                    if substr(cFull, cVal) > 0 and substr(cOut, cFull) > 0 {
                        cToken = storeAndGetPlaceholder(nSessIdx, "PASS", cVal, nNow)
                        cMaskedPair = substr(cFull, cVal, cToken)
                        cOut = substr(cOut, cFull, cMaskedPair)
                        recordMaskStat(aCounters, "PASS")
                    }
                }
            }
        }
        return cOut
    }

    func redactCreditCards(cText, nSessIdx, nNow, aCounters) {
        if not oRxCardCand.match(cText) { return cText }
        aMatches = oRxCardCand.findAll(cText)
        cOut = cText
        for m in aMatches {
            cRaw = m
            if islist(m) { cRaw = m[1] }
            cDigits = extractDigits(cRaw)
            if isValidLuhn(cDigits) {
                if substr(cOut, cRaw) > 0 {
                    cToken = storeAndGetPlaceholder(nSessIdx, "CARD", cRaw, nNow)
                    cOut = substr(cOut, cRaw, cToken)
                    recordMaskStat(aCounters, "CARD")
                }
            }
        }
        return cOut
    }

    func extractDigits(cStr) {
        cOut = ""
        nLen = len(cStr)
        for i = 1 to nLen {
            if isdigit(cStr[i]) { cOut += cStr[i] }
        }
        return cOut
    }

    func recordMaskStat(aCounters, cCategory) {
        aCounters[1] = aCounters[1] + 1
        bFound = false
        for cExisting in aCounters[2] {
            if cExisting = cCategory { bFound = true; exit }
        }
        if not bFound { aCounters[2] + cCategory }
    }

    func findSession(cSessionId) {
        nLen = len(aSessions)
        for i = 1 to nLen {
            if aSessions[i][1] = cSessionId {
                return i
            }
        }
        return 0
    }

    func ensureSession(cSessionId, nNow) {
        nIdx = findSession(cSessionId)
        if nIdx > 0 {
            aSessions[nIdx][2] = nNow
            return nIdx
        }
        if len(aSessions) >= nMaxSessions {
            del(aSessions, 1)
        }
        aSessions + [cSessionId, nNow, 0, []]
        return len(aSessions)
    }

    func storeAndGetPlaceholder(nSessIdx, cCategory, cOriginal, nNow) {
        nLen = len(aSessions[nSessIdx][4])
        for i = 1 to nLen {
            if aSessions[nSessIdx][4][i][2] = cOriginal and aSessions[nSessIdx][4][i][4] = cCategory {
                aSessions[nSessIdx][4][i][3] = nNow + nTtlNs
                return aSessions[nSessIdx][4][i][1]
            }
        }
        if len(aSessions[nSessIdx][4]) >= nMaxEntriesPerSession {
            del(aSessions[nSessIdx][4], 1)
        }
        aSessions[nSessIdx][3] = aSessions[nSessIdx][3] + 1
        nSeq = aSessions[nSessIdx][3]
        cPlaceholder = f"[[SEC_{cCategory}_{nSeq}]]"
        aSessions[nSessIdx][4] + [cPlaceholder, cOriginal, nNow + nTtlNs, cCategory]
        return cPlaceholder
    }

    func pruneExpired(nNow) {
        for s = len(aSessions) to 1 step -1 {
            for e = len(aSessions[s][4]) to 1 step -1 {
                if aSessions[s][4][e][3] <= nNow {
                    del(aSessions[s][4], e)
                }
            }
            if aSessions[s][2] + nTtlNs <= nNow and len(aSessions[s][4]) = 0 {
                del(aSessions, s)
            }
        }
    }
}
