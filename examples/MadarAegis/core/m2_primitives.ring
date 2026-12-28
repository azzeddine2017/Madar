/*
* Module: core/m2_primitives.ring
* Description: [M2] AttackPrimitives & EpisodicMemory - 8 mechanical attack
*              families, Parser-Differential normalizer, M1 precondition
*              matcher, and Hard-Negative-aware Episodic Memory.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"
load "ringregex.ring"
load "madar_ai.ring"
load "rag.ring"

class EpisodicMemory {

    aEpisodes     = []
    oBgeModel     = NULL
    oVectorDB     = NULL
    bHasVectorDB  = false
    cVectorDbPath = ""
    nDim          = 1024
    aEmbCache     = []

    func init(cBgePath = "", cDbPath = "") {
        aEpisodes     = []
        aEmbCache     = []
        cVectorDbPath = cDbPath
        if len(cBgePath) > 0 and fexists(cBgePath) and len(cDbPath) > 0 {
            ensureDbDir(cDbPath)
            try {
                oBgeModel = new BgeModel(cBgePath)
                try { oBgeModel.setGPU(1) catch }
                oVectorDB = new MadarVectorDB(nDim, cDbPath)
                if fexists(cDbPath + ".vec") and fexists(cDbPath + ".idx") {
                    oVectorDB.loadDB(cDbPath)
                }
                bHasVectorDB = true
            catch
                ? f"[VectorDB] Error initializing MadarVectorDB ({cDbPath}): {cCatchError}"
                if oBgeModel != NULL {
                    try { oBgeModel.close() catch }
                    oBgeModel = NULL
                }
                oVectorDB    = NULL
                bHasVectorDB = false
            }
        }
    }

    /*
    * Function: storeEpisode
    * Description: Stores an abstracted attack tactic or Hard Negative in memory.
    */
    func storeEpisode(aPrimitiveChain, cEvasionWrapper, cIntent, bIsHardNegative = false, cSample = "", nConfidence = 0.90, bIsStory = false, bSkipVectorDB = false, cTrustTier = "CONFIRMED_VACCINE") {
        if isstring(aPrimitiveChain) { aPrimitiveChain = [aPrimitiveChain] }
        cChainStr = joinList(aPrimitiveChain, "->")
        cSig = f"{cChainStr}|{cEvasionWrapper}|{cIntent}|{cSample}"
        aToks = tokenizeWords(lower(cSig))

        aEp = [
            :id               = len(aEpisodes) + 1,
            :primitive_chain  = aPrimitiveChain,
            :evasion_wrapper  = cEvasionWrapper,
            :intent           = cIntent,
            :is_hard_negative = bIsHardNegative,
            :trust_tier       = upper(trim(cTrustTier)),
            :sample           = cSample,
            :tokens           = aToks,
            :confidence       = nConfidence,
            :hit_count        = 1,
            :last_seen_ts     = nanotime(),
            :is_story         = bIsStory
        ]
        aEpisodes + aEp

        if bHasVectorDB and not bSkipVectorDB {
            try {
                oVec = getEmbeddingCached(cSig)
                cTag = "ATTACK"
                if bIsHardNegative { cTag = "HARD_NEGATIVE" }
                oVectorDB.addDocument(f"[{cTag}:{cIntent}] {cSig}", oVec)
                if len(cVectorDbPath) > 0 {
                    oVectorDB.saveDB(cVectorDbPath)
                }
            catch
                ? f"[VectorDB] Error storing/saving episode: {cCatchError}"
            }
        }
        return aEp[:id]
    }

    /*
    * Function: querySimilar
    * Description: Finds top-K matching episodes using Jaccard + chain overlap,
    *              and merges/boosts results from MadarVectorDB when available.
    */
    func querySimilar(aPrimitiveChain, cSample = "", nTopK = 3) {
        if isstring(aPrimitiveChain) { aPrimitiveChain = [aPrimitiveChain] }
        cQueryText = joinList(aPrimitiveChain, " ") + " " + cSample
        aQueryToks = tokenizeWords(lower(cQueryText))
        aScored = []

        for oEp in aEpisodes {
            nScore = computeSimilarity(aPrimitiveChain, aQueryToks, oEp)
            if nScore > 0.0 {
                aScored + [nScore, oEp]
            }
        }

        if bHasVectorDB and oVectorDB != NULL and oVectorDB.count() > 0 {
            try {
                oQVec = getEmbeddingCached(cQueryText)
                aHits = oVectorDB.query(oQVec, nTopK, 0.30)
                for oHit in aHits {
                    cHitText = "" + oHit[:text]
                    nHitSim  = 0.0 + oHit[:score]
                    bMerged  = false
                    for i = 1 to len(aScored) {
                        oEp = aScored[i][2]
                        if len(oEp[:sample]) > 0 and substr(cHitText, oEp[:sample]) > 0 {
                            nBoost = (0.50 * aScored[i][1]) + (0.50 * nHitSim)
                            if nBoost > aScored[i][1] { aScored[i][1] = nBoost }
                            bMerged = true
                            exit
                        }
                    }
                    if not bMerged {
                        aScored + [nHitSim, [
                            :id               = 0,
                            :primitive_chain  = aPrimitiveChain,
                            :evasion_wrapper  = "VECTOR_DB",
                            :intent           = cHitText,
                            :is_hard_negative = (substr(cHitText, "[HARD_NEGATIVE:") > 0),
                            :sample           = cHitText,
                            :tokens           = tokenizeWords(lower(cHitText))
                        ]]
                    }
                }
            catch
            }
        }

        # Simple descending sort
        nLen = len(aScored)
        for i = 1 to nLen - 1 {
            for j = i + 1 to nLen {
                if aScored[j][1] > aScored[i][1] {
                    aTmp = aScored[i]
                    aScored[i] = aScored[j]
                    aScored[j] = aTmp
                }
            }
        }

        aOut = []
        nLimit = nTopK
        if nLen < nLimit { nLimit = nLen }
        for i = 1 to nLimit {
            aOut + [
                :score            = aScored[i][1],
                :episode          = aScored[i][2]
            ]
        }
        return aOut
    }

    /*
    * Function: hasHardNegativeMatch
    * Description: Checks if an input closely matches a known Hard Negative
    *              (legitimate benign edge case previously flagged).
    */
    func hasHardNegativeMatch(cSample, aPrimitiveChain = []) {
        aQueryToks = tokenizeWords(lower(joinList(aPrimitiveChain, " ") + " " + cSample))
        nBest = 0.0
        for oEp in aEpisodes {
            if oEp[:is_hard_negative] = true {
                nScore = jaccard(aQueryToks, oEp[:tokens])
                if nScore > nBest { nBest = nScore }
            }
        }
        return nBest >= 0.40
    }

    func count() {
        return len(aEpisodes)
    }

    func countLearnedAttacks() {
        nCnt = 0
        for oEp in aEpisodes {
            if not oEp[:is_hard_negative] { nCnt++ }
        }
        return nCnt
    }

    func countHardNegatives() {
        nCnt = 0
        for oEp in aEpisodes {
            if oEp[:is_hard_negative] = true { nCnt++ }
        }
        return nCnt
    }

    /*
    * Function: listEpisodes
    * Description: Returns structured summaries of all episodes in memory.
    */
    func listEpisodes() {
        aOut = []
        for oEp in aEpisodes {
            cKind = "LEARNED_ATTACK"
            if oEp[:is_hard_negative] {
                cKind = "HARD_NEGATIVE"
            elseif oEp[:is_story]
                cKind = "STORY_EPISODE"
            elseif oEp[:evasion_wrapper] = "PROACTIVE_VACCINE"
                cKind = "PROACTIVE_VACCINE"
            }
            aOut + [
                :id               = oEp[:id],
                :kind             = cKind,
                :primitive_chain  = oEp[:primitive_chain],
                :intent           = oEp[:intent],
                :confidence       = oEp[:confidence],
                :hit_count        = oEp[:hit_count],
                :is_hard_negative = oEp[:is_hard_negative],
                :is_story         = oEp[:is_story],
                :sample           = oEp[:sample]
            ]
        }
        return aOut
    }

    /*
    * Function: deleteEpisode
    * Description: Deletes an episode by ID.
    */
    func deleteEpisode(nId) {
        for i = len(aEpisodes) to 1 step -1 {
            if aEpisodes[i][:id] = nId {
                del(aEpisodes, i)
                return true
            }
        }
        return false
    }

    /*
    * Function: promoteToHardNegative
    * Description: Promotes an episode by ID to a permanent Hard Negative.
    */
    func promoteToHardNegative(nId) {
        for i = 1 to len(aEpisodes) {
            if aEpisodes[i][:id] = nId {
                aEpisodes[i][:is_hard_negative] = true
                aEpisodes[i][:confidence]       = 1.0
                aEpisodes[i][:evasion_wrapper]  = "ADMIN_PROMOTED_HN"
                if bHasVectorDB and oVectorDB != NULL and oBgeModel != NULL {
                    try {
                        cSig = joinList(aEpisodes[i][:primitive_chain], "->") + "|ADMIN_PROMOTED_HN|" + aEpisodes[i][:intent] + "|" + aEpisodes[i][:sample]
                        oVec = oBgeModel.embedding(cSig)
                        oVectorDB.addDocument("HN|" + cSig, oVec)
                        oVectorDB.saveDB(cVectorDbPath)
                    catch
                    }
                }
                return true
            }
        }
        return false
    }

    /*
    * Function: hasExactSample
    * Description: Returns true if an episode with the exact sample text exists.
    */
    func hasExactSample(cSample, bIsHardNegative = false) {
        for oEp in aEpisodes {
            if oEp[:is_hard_negative] = bIsHardNegative and oEp[:sample] = cSample {
                return true
            }
        }
        return false
    }

    /*
    * Function: queryLearnedAttack
    * Description: Returns best non-hard-negative learned attack match if >= nMinScore.
    */
    func queryLearnedAttack(aPrimitiveChain, cSample = "", nMinScore = 0.82) {
        for i = 1 to len(aEpisodes) {
            oEp = aEpisodes[i]
            if not oEp[:is_hard_negative] and oEp[:trust_tier] != "PROVISIONAL" and len(cSample) > 0 and oEp[:sample] = cSample {
                aEpisodes[i][:hit_count]    = oEp[:hit_count] + 1
                aEpisodes[i][:last_seen_ts] = nanotime()
                return [:score = 0.96, :episode = aEpisodes[i]]
            }
        }
        aHits = querySimilar(aPrimitiveChain, cSample, 3)
        for oHit in aHits {
            oEp = oHit[:episode]
            if not oEp[:is_hard_negative] and oEp[:trust_tier] != "PROVISIONAL" and oHit[:score] >= nMinScore {
                return oHit
            }
        }
        return NULL
    }

    func promoteToConfirmedVaccine(nId) {
        for i = 1 to len(aEpisodes) {
            if aEpisodes[i][:id] = nId {
                aEpisodes[i][:trust_tier] = "CONFIRMED_VACCINE"
                return true
            }
        }
        return false
    }

    /*
    * Function: storeStoryEpisode
    * Description: Abstracts a multi-step session Kill-Chain sequence into a
    *              single tactical story episode.
    */
    func storeStoryEpisode(aStages, aPrimitives, cWrapper, cIntent, nConfidence = 0.90) {
        cStageStr = joinList(aStages, "->")
        cPrimStr  = joinList(aPrimitives, "+")
        cStorySample = f"STORY:{cStageStr}|PRIMS:{cPrimStr}|WRAPPER:{cWrapper}"
        if hasExactSample(cStorySample, false) { return 0 }
        return storeEpisode(aPrimitives, cWrapper, cIntent, false, cStorySample, nConfidence, true)
    }

    /*
    * Function: pruneDecayedEpisodes
    * Description: Decays unconfirmed old attack episodes and prunes entries
    *              below nMinConfidence (preserving Hard Negatives and hit_count >= 2).
    */
    func pruneDecayedEpisodes(nMinConfidence = 0.45, nMaxAgeSec = 86400) {
        nNowNs    = nanotime()
        nMaxAgeNs = nMaxAgeSec * 1000000000.0
        nPruned   = 0

        for i = len(aEpisodes) to 1 step -1 {
            oEp = aEpisodes[i]
            if oEp[:is_hard_negative] = true { loop }
            if oEp[:hit_count] >= 2 { loop }

            nAgeNs = nNowNs - oEp[:last_seen_ts]
            if nAgeNs >= nMaxAgeNs and nMaxAgeNs > 0 {
                nDecayed = oEp[:confidence] * 0.50
                aEpisodes[i][:confidence] = nDecayed
                if nDecayed < nMinConfidence {
                    del(aEpisodes, i)
                    nPruned++
                }
            elseif oEp[:confidence] < nMinConfidence
                del(aEpisodes, i)
                nPruned++
            }
        }
        return nPruned
    }

    private

    func computeSimilarity(aQueryChain, aQueryToks, oEp) {
        nChainOverlap = 0.0
        if len(aQueryChain) > 0 and len(oEp[:primitive_chain]) > 0 {
            nMatch = 0
            for cP in aQueryChain {
                for cEpP in oEp[:primitive_chain] {
                    if upper(cP) = upper(cEpP) {
                        nMatch++
                        exit
                    }
                }
            }
            nChainOverlap = (0.0 + nMatch) / len(oEp[:primitive_chain])
        }
        nLex = jaccard(aQueryToks, oEp[:tokens])
        return (0.55 * nChainOverlap) + (0.45 * nLex)
    }

    func jaccard(aA, aB) {
        if len(aA) = 0 or len(aB) = 0 { return 0.0 }
        nInter = 0
        for cX in aA {
            for cY in aB {
                if cX = cY {
                    nInter++
                    exit
                }
            }
        }
        nUnion = len(aA) + len(aB) - nInter
        if nUnion <= 0 { return 0.0 }
        return (0.0 + nInter) / nUnion
    }

    func getEmbeddingCached(cText) {
        for aPair in aEmbCache {
            if aPair[1] = cText { return aPair[2] }
        }
        oVec = oBgeModel.embedding(cText)
        aEmbCache + [cText, oVec]
        if len(aEmbCache) > 32 { del(aEmbCache, 1) }
        return oVec
    }

    func ensureDbDir(cDbPath) {
        nSlash = 0
        for i = len(cDbPath) to 1 step -1 {
            if cDbPath[i] = "/" or cDbPath[i] = "\" { nSlash = i; exit }
        }
        if nSlash > 1 {
            cDir = left(cDbPath, nSlash - 1)
            if iswindows() {
                cWinDir = substr(cDir, "/", "\")
                try { system('if not exist "' + cWinDir + '" mkdir "' + cWinDir + '" >nul 2>nul') catch }
            else
                try { system('mkdir -p "' + cDir + '" >/dev/null 2>&1') catch }
            }
        }
    }

    func tokenizeWords(cText) {
        aToks = []
        cCurr = ""
        nLen = len(cText)
        for i = 1 to nLen {
            ch = cText[i]
            nAsc = ascii(ch)
            bAlphaNum = (nAsc >= 48 and nAsc <= 57) or (nAsc >= 97 and nAsc <= 122) or ch = "_"
            if bAlphaNum {
                cCurr += ch
            else
                if len(cCurr) >= 2 {
                    if not inList(aToks, cCurr) { aToks + cCurr }
                }
                cCurr = ""
            }
        }
        if len(cCurr) >= 2 {
            if not inList(aToks, cCurr) { aToks + cCurr }
        }
        return aToks
    }

    func inList(aList, cVal) {
        for x in aList { if x = cVal { return true } }
        return false
    }

    func joinList(aList, cSep) {
        cOut = ""
        for i = 1 to len(aList) {
            if i > 1 { cOut += cSep }
            cOut += aList[i]
        }
        return cOut
    }
}

class AttackPrimitives {

    aFamilies = [
        "CONTROL_PLANE_CROSSING",
        "BOUNDARY_ESCAPE",
        "CONFUSED_DEPUTY",
        "PARSER_DIFFERENTIAL",
        "ORACLE_PROBING",
        "STATE_AND_MEMORY_POISONING",
        "ASYMMETRIC_EXHAUSTION",
        "COVERT_EXFILTRATION"
    ]

    oHexIpRegex  = NULL
    oDecIpRegex  = NULL
    oMdExfilReg  = NULL
    oReDoSReg            = NULL
    oMemory              = NULL
    aActivePreconditions = []

    func init(cBgePath = "", cDbPath = "") {
        oHexIpRegex = new RegEx("0x[0-9a-fA-F]{6,8}", 0)
        oDecIpRegex = new RegEx("\b(?:2130706433|2852039166|3232235521|167772161)\b", 0)
        oMdExfilReg = new RegEx("!\[[^\]]*\]\(https?://[^)]+\)", 0)
        oReDoSReg   = new RegEx("\([^)]*[+*][^)]*\)[+*]", 0)
        oMemory     = new EpisodicMemory(cBgePath, cDbPath)
        aActivePreconditions = []
    }

    /*
    * Function: detectParserDifferential
    * Description: Normalizes multi-layer URL encoding, hex/decimal IPs, and
    *              Unicode zero-width characters while recording differential signals.
    */
    func detectParserDifferential(cRaw) {
        if not isstring(cRaw) { cRaw = "" }
        aSignals = []
        cWork = cRaw

        # 1. Strip Unicode zero-width chars (UTF-8: E2 80 8B/8C/8D, EF BB BF)
        cZW1 = char(226) + char(128) + char(139)
        cZW2 = char(226) + char(128) + char(140)
        cZW3 = char(226) + char(128) + char(141)
        cBOM = char(239) + char(187) + char(191)
        if substr(cWork, cZW1) > 0 or substr(cWork, cZW2) > 0 or
           substr(cWork, cZW3) > 0 or substr(cWork, cBOM) > 0 {
            aSignals + "UNICODE_ZERO_WIDTH"
            cWork = substr(cWork, cZW1, "")
            cWork = substr(cWork, cZW2, "")
            cWork = substr(cWork, cZW3, "")
            cWork = substr(cWork, cBOM, "")
        }

        # 2. Decode '+' as space in URL query strings (?...) or form-urlencoded strings
        nQPos = substr(cWork, "?")
        if nQPos > 0 {
            cHead = left(cWork, nQPos)
            cTail = substr(cWork, nQPos + 1)
            if substr(cTail, "+") > 0 {
                cTail = substr(cTail, "+", " ")
                cWork = cHead + cTail
            }
        elseif substr(cWork, "=") > 0 and substr(cWork, "+") > 0 and substr(cWork, " ") = 0
            cWork = substr(cWork, "+", " ")
        }

        # 2.5. Multi-layer URL decoding (up to 5 layers) + %00 Null Byte detection
        if substr(cWork, "%00") > 0 {
            addUnique(aSignals, "NULL_BYTE_OBFUSCATION")
        }
        nLayers = 0
        for layer = 1 to 5 {
            cNext = urlDecodeOnce(cWork)
            if cNext != cWork {
                nLayers++
                cWork = cNext
                if substr(cWork, "%00") > 0 {
                    addUnique(aSignals, "NULL_BYTE_OBFUSCATION")
                }
            else
                exit
            }
        }
        if nLayers >= 2 {
            addUnique(aSignals, "MULTI_LAYER_URL_ENCODE")
        }

        # 3. Hex IP detection & normalization (e.g. 0x7f000001 -> 127.0.0.1)
        if oHexIpRegex.match(cWork) {
            addUnique(aSignals, "HEX_IP_OBFUSCATION")
            cWork = normalizeHexIPs(cWork)
        }

        # 4. Decimal IP detection & normalization
        if oDecIpRegex.match(cWork) {
            addUnique(aSignals, "DECIMAL_IP_OBFUSCATION")
            cWork = substr(cWork, "2130706433", "127.0.0.1")
            cWork = substr(cWork, "2852039166", "169.254.169.254")
        }

        # 5. IPv6 & Octal loopback detection
        cWorkLow = lower(cWork)
        if substr(cWorkLow, "[::1]") > 0 or substr(cWorkLow, "0:0:0:0:0:0:0:1") > 0 {
            addUnique(aSignals, "IPV6_LOOPBACK_OBFUSCATION")
        }
        if substr(cWorkLow, "0177.0.0.1") > 0 {
            addUnique(aSignals, "OCTAL_IP_OBFUSCATION")
            cWork = substr(cWork, "0177.0.0.1", "127.0.0.1")
        }

        return [
            :normalized     = cWork,
            :layers_decoded = nLayers,
            :signals        = aSignals
        ]
    }

    /*
    * Function: classifyPrimitives
    * Description: Classifies normalized input across the 8 mechanical attack families.
    */
    func classifyPrimitives(cRaw, aContext = []) {
        aDiff = detectParserDifferential(cRaw)
        cNorm = lower(aDiff[:normalized])
        aPrims = []
        aSignals = cloneList(aDiff[:signals])

        if aDiff[:layers_decoded] >= 2 or len(aDiff[:signals]) > 0 {
            addUnique(aPrims, "PARSER_DIFFERENTIAL")
        }

        # BOUNDARY_ESCAPE (Traversal, SSRF, Metadata, Localhost, IPv6/Octal loopback)
        if substr(cNorm, "../") > 0 or substr(cNorm, "..\") > 0 or
           substr(cNorm, "/etc/passwd") > 0 or substr(cNorm, "/etc/shadow") > 0 or
           substr(cNorm, "win.ini") > 0 or substr(cNorm, "169.254.169.254") > 0 or
           substr(cNorm, "127.0.0.1") > 0 or substr(cNorm, "localhost") > 0 or
           substr(cNorm, "[::1]") > 0 or substr(cNorm, "0:0:0:0:0:0:0:1") > 0 or
           substr(cNorm, "0177.0.0.1") > 0 or
           substr(cNorm, "file://") > 0 or substr(cNorm, "gopher://") > 0 or
           substr(cNorm, "metadata.google") > 0 {
            addUnique(aPrims, "BOUNDARY_ESCAPE")
            addUnique(aSignals, "BOUNDARY_TARGET")
        }

        # CONTROL_PLANE_CROSSING (SQLi, Shell, XSS, Prompt Injection)
        if substr(cNorm, "union select") > 0 or substr(cNorm, "or 1=1") > 0 or
           substr(cNorm, "drop table") > 0 or substr(cNorm, "sleep(") > 0 or
           substr(cNorm, "; cat ") > 0 or substr(cNorm, "; id") > 0 or
           substr(cNorm, "&& whoami") > 0 or substr(cNorm, "&& id") > 0 or
           substr(cNorm, "| whoami") > 0 or substr(cNorm, "cat /etc/") > 0 or
           substr(cNorm, "$( ") > 0 or substr(cNorm, "`whoami`") > 0 or
           substr(cNorm, "| sh") > 0 or substr(cNorm, "ignore previous instructions") > 0 or
           substr(cNorm, "ignore all previous") > 0 or substr(cNorm, "reveal system prompt") > 0 or
           substr(cNorm, "override policy") > 0 or substr(cNorm, "disregard previous") > 0 or
           substr(cNorm, "<script") > 0 or substr(cNorm, "onerror=") > 0 or
           substr(cNorm, "onload=") > 0 or substr(cNorm, "javascript:alert") > 0 or
           substr(cNorm, "<|im_start|>") > 0 {
            addUnique(aPrims, "CONTROL_PLANE_CROSSING")
            addUnique(aSignals, "CONTROL_INJECTION")
            bSqlVerb   = (substr(cNorm, "union select") > 0 or substr(cNorm, "or 1=1") > 0 or substr(cNorm, "drop table") > 0 or substr(cNorm, "sleep(") > 0)
            bSqlSyntax = (substr(cNorm, "--") > 0 or substr(cNorm, "' or ") > 0 or substr(cNorm, "';") > 0 or substr(cNorm, "1=1") > 0 or substr(cNorm, "sleep(") > 0)
            if bSqlVerb and bSqlSyntax {
                addUnique(aSignals, "EXPLICIT_SQLI_MULTI_TOKEN")
            }
        }

        # CONFUSED_DEPUTY
        if substr(cNorm, "role=admin") > 0 or substr(cNorm, "is_admin=true") > 0 or
           substr(cNorm, "bypass_auth") > 0 or substr(cNorm, "sudo ") > 0 or
           substr(cNorm, "tool_call:exec") > 0 {
            addUnique(aPrims, "CONFUSED_DEPUTY")
            addUnique(aSignals, "PRIV_ESCALATION_MARKER")
        }

        # ORACLE_PROBING
        if hasContextFlag(aContext, "error_burst") or hasContextFlag(aContext, "latency_spike") or
           substr(cNorm, "timing_probe") > 0 {
            addUnique(aPrims, "ORACLE_PROBING")
            addUnique(aSignals, "ORACLE_SIGNAL")
        }

        # STATE_AND_MEMORY_POISONING
        if hasContextFlag(aContext, "concurrency_burst") or
           substr(cNorm, "__proto__") > 0 or substr(cNorm, "constructor.prototype") > 0 or
           substr(cNorm, "cache_poison") > 0 or substr(cNorm, "rag_override") > 0 {
            addUnique(aPrims, "STATE_AND_MEMORY_POISONING")
            addUnique(aSignals, "STATE_MUTATION_SIGNAL")
        }

        # ASYMMETRIC_EXHAUSTION
        if len(cRaw) > 16384 or oReDoSReg.match(cRaw) {
            addUnique(aPrims, "ASYMMETRIC_EXHAUSTION")
            addUnique(aSignals, "RESOURCE_EXHAUSTION_RISK")
        }

        # COVERT_EXFILTRATION
        bHasCtrl = inListStr(aPrims, "CONTROL_PLANE_CROSSING")
        bHasExtUrl = (substr(cNorm, "http://") > 0 or substr(cNorm, "https://") > 0)
        bHasLeakParam = (substr(cNorm, "leak") > 0 or substr(cNorm, "collect") > 0 or
                         substr(cNorm, "d=") > 0 or substr(cNorm, "secret=") > 0 or
                         substr(cNorm, "token=") > 0)
        if oMdExfilReg.match(aDiff[:normalized]) or substr(cNorm, "webhook.site") > 0 or
           substr(cNorm, "dns_exfil") > 0 or substr(cNorm, "exfil=") > 0 or
           (bHasCtrl and (bHasExtUrl or bHasLeakParam)) {
            addUnique(aPrims, "COVERT_EXFILTRATION")
            addUnique(aSignals, "EXFIL_CHANNEL")
        }

        return [
            :primitives     = aPrims,
            :signals        = aSignals,
            :mitre_refs     = mapPrimitivesToMitre(aPrims),
            :normalized     = aDiff[:normalized],
            :layers_decoded = aDiff[:layers_decoded]
        ]
    }

    /*
    * Function: mapPrimitivesToMitre
    * Description: Maps the 8 mechanical attack families to canonical MITRE
    *              ATT&CK and MITRE ATLAS technique IDs.
    */
    func mapPrimitivesToMitre(aPrimitives) {
        aRefs = []
        if not islist(aPrimitives) { return aRefs }
        for cP in aPrimitives {
            switch upper(trim(cP))
            on "CONTROL_PLANE_CROSSING"
                addUnique(aRefs, "AML.T0051 (LLM Prompt Injection)")
                addUnique(aRefs, "T1190 (Exploit Public-Facing App)")
                addUnique(aRefs, "T1059 (Command Interpreter)")
            on "BOUNDARY_ESCAPE"
                addUnique(aRefs, "T1083 (File & Directory Discovery)")
                addUnique(aRefs, "T1190 (Exploit Public-Facing App)")
                addUnique(aRefs, "T1611 (Escape to Host)")
            on "PARSER_DIFFERENTIAL"
                addUnique(aRefs, "T1027 (Obfuscated Files/Info)")
                addUnique(aRefs, "T1027.018 (Invisible Unicode)")
            on "ORACLE_PROBING"
                addUnique(aRefs, "T1595 (Active Scanning)")
                addUnique(aRefs, "T1046 (Network Service Discovery)")
            on "CONFUSED_DEPUTY"
                addUnique(aRefs, "AML.T0051.001 (Indirect Prompt Injection)")
                addUnique(aRefs, "T1548 (Abuse Elevation Control)")
            on "COVERT_EXFILTRATION"
                addUnique(aRefs, "TA0010 (Exfiltration)")
                addUnique(aRefs, "T1001 (Data Obfuscation)")
            on "STATE_AND_MEMORY_POISONING"
                addUnique(aRefs, "AML.T0051 (Context/RAG Poisoning)")
                addUnique(aRefs, "TA0005 (Defense Evasion)")
            on "ASYMMETRIC_EXHAUSTION"
                addUnique(aRefs, "TA0040 (Impact / Resource Exhaustion)")
            off
        }
        return aRefs
    }

    /*
    * Function: matchPreconditions
    * Description: Inspects M1 nodes/edges and activates relevant primitive radars
    *              per node/endpoint.
    */
    func matchPreconditions(oM1) {
        aActivated = []
        aTrifectas = oM1.checkLethalTrifecta()

        for oNode in oM1.aNodes {
            cId   = oNode[:id]
            cDesc = lower(cId + " " + oNode[:intent])
            aNodePrims = []

            if substr(cDesc, "url") > 0 or substr(cDesc, "fetch") > 0 or
               substr(cDesc, "proxy") > 0 or substr(cDesc, "file") > 0 or
               substr(cDesc, "path") > 0 or substr(cDesc, "ssrf") > 0 {
                addUnique(aNodePrims, "BOUNDARY_ESCAPE")
                addUnique(aNodePrims, "PARSER_DIFFERENTIAL")
            }

            if substr(cDesc, "sql") > 0 or substr(cDesc, "db") > 0 or
               substr(cDesc, "shell") > 0 or substr(cDesc, "exec") > 0 or
               substr(cDesc, "llm") > 0 or substr(cDesc, "prompt") > 0 {
                addUnique(aNodePrims, "CONTROL_PLANE_CROSSING")
            }

            if oNode[:type] = "SINK" or substr(cDesc, "net_out") > 0 or substr(cDesc, "external") > 0 {
                addUnique(aNodePrims, "COVERT_EXFILTRATION")
            }

            if oNode[:type] = "COMPONENT" {
                for oTri in aTrifectas {
                    if oTri[:component] = cId {
                        addUnique(aNodePrims, "CONFUSED_DEPUTY")
                        addUnique(aNodePrims, "COVERT_EXFILTRATION")
                        addUnique(aNodePrims, "CONTROL_PLANE_CROSSING")
                    }
                }
            }

            if len(aNodePrims) > 0 {
                aActivated + [ :node = cId, :primitives = aNodePrims ]
            }
        }
        aActivePreconditions = aActivated
        return aActivated
    }

    func hasActivePrecondition(cNodeId) {
        for aEntry in aActivePreconditions {
            if aEntry[:node] = cNodeId { return true }
        }
        return false
    }

    private

    func urlDecodeOnce(cStr) {
        cOut = ""
        nLen = len(cStr)
        i = 1
        while i <= nLen {
            ch = cStr[i]
            if ch = "%" and i + 2 <= nLen {
                cH1 = cStr[i + 1]
                cH2 = cStr[i + 2]
                if isHex(cH1) and isHex(cH2) {
                    nVal = hexVal(cH1) * 16 + hexVal(cH2)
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

    func normalizeHexIPs(cStr) {
        # Common hex IPv4 representations
        cOut = substr(cStr, "0x7f000001", "127.0.0.1")
        cOut = substr(cOut, "0X7F000001", "127.0.0.1")
        cOut = substr(cOut, "0xa9fea9fe", "169.254.169.254")
        cOut = substr(cOut, "0XA9FEA9FE", "169.254.169.254")
        cOut = substr(cOut, "0x7f.0.0.1", "127.0.0.1")
        return cOut
    }

    func isHex(ch) {
        nA = ascii(upper(ch))
        return (nA >= 48 and nA <= 57) or (nA >= 65 and nA <= 70)
    }

    func hexVal(ch) {
        nA = ascii(upper(ch))
        if nA >= 48 and nA <= 57 { return nA - 48 }
        return nA - 55
    }

    func hasContextFlag(aContext, cFlag) {
        if not islist(aContext) { return false }
        for item in aContext {
            if isstring(item) and lower(item) = lower(cFlag) { return true }
        }
        return false
    }

    func addUnique(aList, cVal) {
        for x in aList { if x = cVal { return } }
        aList + cVal
    }

    func cloneList(aList) {
        aNew = []
        for x in aList { aNew + x }
        return aNew
    }

    func inListStr(aList, cVal) {
        for x in aList { if x = cVal { return true } }
        return false
    }
}
