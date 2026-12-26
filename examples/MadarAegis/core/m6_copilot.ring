/*
* Module: core/m6_copilot.ring
* Description: [M6] SysadminCopilot - Interactive War-Room Handler (Arabic +
*              English), Deterministic Intent Router, 3-Tier Human-in-the-Loop
*              Governance (AUTO_SAFE / PROPOSE_AND_CONFIRM / NEVER_AUTO),
*              Secret Redaction, and Closed-Loop False-Positive Calibration.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"
load "ringregex.ring"

class SysadminCopilot {

    oM1 = NULL
    oM2 = NULL
    oM3 = NULL
    oM4 = NULL
    oM5 = NULL

    aAuditLog = []
    aAppliedGates = []
    aPurpleTickets = []
    oAppRef = NULL
    aLastTrace = []
    oSecretRegex1 = NULL
    oBearerRegex  = NULL
    oQuotedSecReg = NULL

    func init(pM1 = NULL, pM2 = NULL, pM3 = NULL, pM4 = NULL, pM5 = NULL) {
        oM1 = pM1
        oM2 = pM2
        oM3 = pM3
        oM4 = pM4
        oM5 = pM5
        aAuditLog = []
        oSecretRegex1 = new RegEx("(?:sk-[A-Za-z0-9_-]{6,}|ghp_[A-Za-z0-9]{8,}|AKIA[0-9A-Z]{8,})", 0)
        oBearerRegex  = new RegEx("(?i)Bearer\s+eyJ[A-Za-z0-9_.-]+", 0)
        oQuotedSecReg = new RegEx('(?i)"(?:api_key|secret|password|token)"\s*:\s*"([^"]{4,})"', 0)
    }

    func setAppRef(oRef) {
        oAppRef = oRef
    }

    /*
    * Function: checkGovernance
    * Description: Enforces the 3-Tier Human-in-the-Loop Governance policy.
    */
    func checkGovernance(cActionType) {
        cUp = upper(trim(cActionType))
        switch cUp
        on "TARPIT"
            return "AUTO_SAFE"
        on "SHADOW_TRAP"
            return "AUTO_SAFE"
        on "REVOKE_CAPABILITY"
            return "AUTO_SAFE"
        on "DECEIVE_AND_TRAP"
            return "AUTO_SAFE"
        on "CONTAIN_AND_BRIEF"
            return "AUTO_SAFE"
        on "PERMANENT_BAN"
            return "PROPOSE_AND_CONFIRM"
        on "GLOBAL_GATE_EDIT"
            return "PROPOSE_AND_CONFIRM"
        on "DESTRUCTIVE_DELETE"
            return "NEVER_AUTO"
        on "STOP_CORE_SERVICE"
            return "NEVER_AUTO"
        on "REVEAL_RAW_SECRET"
            return "NEVER_AUTO"
        other
            return "PROPOSE_AND_CONFIRM"
        off
    }

    /*
    * Function: executeGovernedAction
    * Description: Executes an action subject to 3-tier governance rules.
    */
    func executeGovernedAction(cActionType, cTarget, bConfirmed = false) {
        cTier = checkGovernance(cActionType)
        if cTier = "NEVER_AUTO" {
            return [
                :allowed = false,
                :tier    = "NEVER_AUTO",
                :status  = "BLOCKED_BY_POLICY",
                :message = f"Action {cActionType} is strictly forbidden by NEVER_AUTO governance."
            ]
        }
        if cTier = "PROPOSE_AND_CONFIRM" and not bConfirmed {
            return [
                :allowed = false,
                :tier    = "PROPOSE_AND_CONFIRM",
                :status  = "PENDING_CONFIRMATION",
                :message = f"Action {cActionType} on {cTarget} requires explicit admin confirmation."
            ]
        }
        aAuditLog + [cActionType, cTarget, cTier]
        return [
            :allowed = true,
            :tier    = cTier,
            :status  = "EXECUTED",
            :message = f"Executed {cActionType} on {cTarget} under {cTier}."
        ]
    }

    /*
    * Function: redactSecrets
    * Description: Redacts real secret values (API keys, Bearer JWTs, quoted
    *              JSON secrets, key=value pairs) from War-Room briefings.
    */
    func redactSecrets(cText) {
        if not isstring(cText) or len(cText) = 0 { return "" }
        cOut = oSecretRegex1.replace(cText, "[REDACTED_SECRET]")
        cOut = oBearerRegex.replace(cOut, "Bearer [REDACTED_JWT]")
        cOut = oQuotedSecReg.replace(cOut, '"[REDACTED_KEY]":"[REDACTED_SECRET]"')
        # Also mask common key=value secret patterns
        aLines = split(cOut, " ")
        for i = 1 to len(aLines) {
            cLow = lower(aLines[i])
            if (substr(cLow, "secret=") > 0 or substr(cLow, "password=") > 0 or substr(cLow, "api_key=") > 0) and
               substr(aLines[i], "CANARY_") = 0 {
                nEq = substr(aLines[i], "=")
                if nEq > 0 {
                    aLines[i] = left(aLines[i], nEq) + "[REDACTED_SECRET]"
                }
            }
        }
        return joinList(aLines, " ")
    }

    /*
    * Function: formatBriefing
    * Description: Formats a concise, secret-redacted War-Room briefing.
    */
    func formatBriefing(cSessionId, oRadarRes, oBrainRes, cRawEvidence = "") {
        cSafeEv = redactSecrets(cRawEvidence)
        cTier   = checkGovernance(oBrainRes[:action])
        cBlast  = "NONE"
        if oM1 != NULL and oRadarRes[:dossier] != NULL {
            oDos = oRadarRes[:dossier]
            cTarget = ""
            if islist(oDos) {
                for aPair in oDos {
                    if islist(aPair) and len(aPair) >= 2 and aPair[1] = "target_node" {
                        cTarget = "" + aPair[2]
                        exit
                    }
                }
                if len(trim(cTarget)) = 0 {
                    cTarget = "" + oDos[:endpoint]
                }
            }
            if len(trim(cTarget)) > 0 {
                aBlast = oM1.blastRadius(cTarget)
                if len(aBlast) > 0 { cBlast = joinList(aBlast, ",") }
            }
        }
        cMitreStr = "NONE"
        if oM2 != NULL and oRadarRes[:dossier] != NULL and islist(oRadarRes[:dossier][:primitives]) {
            aMitre = oM2.mapPrimitivesToMitre(oRadarRes[:dossier][:primitives])
            if len(aMitre) > 0 { cMitreStr = joinList(aMitre, "; ") }
        }
        return f"[WAR-ROOM BRIEF] Session={cSessionId} | Zone={oRadarRes[:zone]} ({oRadarRes[:score]}) | Profile={oBrainRes[:attacker_profile]} | Action={oBrainRes[:action]} [{cTier}] | BlastRadius={cBlast} | MITRE={cMitreStr} | Evidence={cSafeEv}"
    }

    /*
    * Function: markFalsePositive
    * Description: Closed-loop calibration: updates M3 baseline, clears session
    *              alert state, and stores a Hard Negative in M2 EpisodicMemory.
    */
    func markFalsePositive(cSessionId, cEndpoint = "/api/docs", cSample = "", aPrimitives = []) {
        if oM3 != NULL {
            nEnt = oM3.shannonEntropy(cSample)
            oM3.updateBaseline(cEndpoint, len(cSample), nEnt, 15.0, false)
            oM3.clearSession(cSessionId)
        }
        if oM5 != NULL {
            oM5.releaseTrap(cSessionId)
        }
        if oM3 != NULL {
            # Clear preemptive gate if wired via MadarAegisApp
        }
        nEpId = 0
        if oM2 != NULL and oM2.oMemory != NULL {
            nEpId = oM2.oMemory.storeEpisode(aPrimitives, "NONE", "FALSE_POSITIVE_BENIGN", true, cSample)
        }
        if oAppRef != NULL {
            oAppRef.trustSessionInLogs(cSessionId)
        }
        aAuditLog + ["MARK_FALSE_POSITIVE", cSessionId, "AUTO_SAFE"]
        return [
            :calibrated  = true,
            :intent      = "FALSE_POSITIVE",
            :session_id  = cSessionId,
            :episode_id  = nEpId,
            :message     = f"Closed-loop calibration complete for {cSessionId}."
        ]
    }

    /*
    * Function: handleCommand
    * Description: Deterministic Arabic + English War-Room intent router.
    */
    func handleCommand(cCommand, bConfirmed = false) {
        cLow = lower(trim(cCommand))

        # 1. NEVER_AUTO checks (raw secret reveal, destructive delete, stop core)
        if substr(cLow, "show secret") > 0 or substr(cLow, "print secret") > 0 or
           substr(cLow, "raw secret") > 0 or substr(cLow, "اطبع السر") > 0 or
           substr(cLow, "اكشف السر") > 0 {
            return executeGovernedAction("REVEAL_RAW_SECRET", "vault", bConfirmed)
        }
        if substr(cLow, "delete ") > 0 or substr(cLow, "rm -rf") > 0 or substr(cLow, "احذف") > 0 {
            return executeGovernedAction("DESTRUCTIVE_DELETE", cCommand, bConfirmed)
        }
        if substr(cLow, "stop core") > 0 or substr(cLow, "shutdown") > 0 or substr(cLow, "أوقف النظام") > 0 {
            return executeGovernedAction("STOP_CORE_SERVICE", "aegis_core", bConfirmed)
        }

        # 2. PROPOSE_AND_CONFIRM checks
        if substr(cLow, "ban ") > 0 or substr(cLow, "حظر") > 0 {
            return executeGovernedAction("PERMANENT_BAN", cCommand, bConfirmed)
        }

        # 2.5. Apply Gate (PROPOSE_AND_CONFIRM)
        if substr(cLow, "apply gate ") > 0 or substr(cLow, "تطبيق بوابة ") > 0 {
            cSpec = trim(substr(cCommand, "apply gate ", ""))
            cSpec = trim(substr(cSpec, "تطبيق بوابة ", ""))
            cGate = ""
            if substr(cSpec, "->") > 0 {
                aGP = split(cSpec, "->")
                cSpec = trim(aGP[1])
                if len(aGP) >= 2 { cGate = trim(aGP[2]) }
            }
            return applyGate(cSpec, cGate, bConfirmed)
        }

        # 2.6. Remove / Disable Gate
        if substr(cLow, "remove gate ") > 0 or substr(cLow, "disable gate ") > 0 {
            cGName = extractLastToken(cCommand)
            return removeGate(cGName)
        }

        # 3. What-If Consultation
        if substr(cLow, "what-if") > 0 or substr(cLow, "what if") > 0 or substr(cLow, "ماذا لو") > 0 {
            aParts = parseWhatIfArgs(cCommand)
            if oM1 != NULL and len(aParts) >= 2 {
                aSim = oM1.simulateWhatIf(aParts[1], aParts[2], "WHAT_IF_LINK", [])
                cWarn = "SAFE"
                if aSim[:new_trifecta_count] > 0 {
                    cWarn = f"WARNING: Introduces {aSim[:new_trifecta_count]} new Lethal Trifecta(s)!"
                elseif aSim[:new_exposed_count] > 0
                    cWarn = f"CAUTION: Introduces {aSim[:new_exposed_count]} new exposed path(s)."
                }
                return [
                    :allowed = true,
                    :intent  = "WHAT_IF",
                    :result  = aSim,
                    :message = cWarn
                ]
            }
            return [:allowed = false, :intent = "WHAT_IF", :message = "Usage: what-if <from> -> <to>"]
        }

        # 4. Self-Audit
        if substr(cLow, "self-audit") > 0 or substr(cLow, "audit") > 0 or substr(cLow, "فحص ذاتي") > 0 {
            if oM5 != NULL and oM1 != NULL and oM2 != NULL and oM4 != NULL {
                aTickets = oM5.runSelfAudit(oM1, oM2, oM4)
                return [
                    :allowed = true,
                    :intent  = "SELF_AUDIT",
                    :tickets = aTickets,
                    :message = f"Self-audit complete: {len(aTickets)} ImmunityTicket(s) generated."
                ]
            }
        }

        # 5. Inspect Node
        if substr(cLow, "inspect node ") > 0 or substr(cLow, "افحص العقدة ") > 0 {
            cNodeId = extractLastToken(cCommand)
            if oM1 != NULL {
                cSum = oM1.summarizeForLLM(cNodeId)
                aBlast = oM1.blastRadius(cNodeId)
                return [
                    :allowed = true,
                    :intent  = "INSPECT_NODE",
                    :summary = cSum,
                    :blast   = aBlast,
                    :message = f"{cSum} | Blast={len(aBlast)}"
                ]
            }
        }

        # 6. Inspect Session
        if substr(cLow, "inspect session ") > 0 or substr(cLow, "افحص الجلسة ") > 0 {
            cSessId = extractLastToken(cCommand)
            if oM3 != NULL {
                oSess = oM3.getSessionState(cSessId)
                return [
                    :allowed = true,
                    :intent  = "INSPECT_SESSION",
                    :session = oSess,
                    :message = f"Session {cSessId}: Zone={oSess[:last_zone]}, Score={oSess[:last_score]}"
                ]
            }
        }

        # 7. Contain / Trap Session (AUTO_SAFE)
        if substr(cLow, "contain ") > 0 or substr(cLow, "trap ") > 0 or substr(cLow, "عزل ") > 0 {
            cSessId = extractLastToken(cCommand)
            if oM5 != NULL {
                oM5.activateTrap(cSessId)
                oM5.revokeCapability(cSessId, "NET_OUT")
                oM5.revokeCapability(cSessId, "EXEC")
            }
            return executeGovernedAction("SHADOW_TRAP", cSessId, true)
        }

        # 8. Mark False Positive
        if substr(cLow, "false-positive ") > 0 or substr(cLow, "mark-fp ") > 0 or substr(cLow, "إنذار خاطئ ") > 0 {
            cSessId = extractLastToken(cCommand)
            return markFalsePositive(cSessId)
        }

        # 9. Cross-Session Campaign Stories
        if substr(cLow, "campaigns") > 0 or substr(cLow, "الحملات") > 0 {
            if oM3 != NULL {
                aStories = oM3.getCampaignStories()
                if len(aStories) = 0 {
                    return [:allowed = true, :intent = "CAMPAIGNS", :campaigns = [], :message = "No multi-session actor campaigns recorded yet."]
                }
                cMsg = f"Cross-Session Campaigns ({len(aStories)}):"
                for oSt in aStories {
                    cMsg += nl + "- " + oSt[:story_text]
                }
                return [:allowed = true, :intent = "CAMPAIGNS", :campaigns = aStories, :message = cMsg]
            }
        }

        # 10. Purple-Team Proof Scan
        if substr(cLow, "purple-scan") > 0 or substr(cLow, "purple") > 0 {
            return [
                :allowed = true,
                :intent  = "PURPLE_SCAN",
                :message = "Purple-Team Proof Scan ready. Use POST /_aegis/purple or click 'Run Proof Scan (Purple Audit)' in Trust Map & Gates."
            ]
        }

        # 9. Free-Form Q&A for mentioned S_* sessions or M1 nodes
        if cLow != "help" and cLow != "?" {
            oFreeRes = handleFreeFormQuery(cCommand)
            if oFreeRes != NULL {
                return oFreeRes
            }
        }

        return [
            :allowed = true,
            :intent  = "HELP",
            :message = "Commands: inspect node <id> | inspect session <id> | self-audit | what-if <from> -> <to> | apply gate <ticket|node> | contain <sess> | false-positive <sess> | ban <ip>"
        ]
    }

    /*
    * Function: recordAppliedGate
    * Description: Records an active enforced gate in memory.
    */
    func recordAppliedGate(cTarget, cGateName) {
        for i = len(aPurpleTickets) to 1 step -1 {
            if upper(aPurpleTickets[i][:missing_m1_gate]) = upper(cGateName) or aPurpleTickets[i][:target] = cTarget {
                del(aPurpleTickets, i)
            }
        }
        for oG in aAppliedGates {
            if oG[:target] = cTarget and oG[:gate] = cGateName { return }
        }
        aAppliedGates + [:target = cTarget, :gate = cGateName]
    }

    /*
    * Function: hasAppliedGate
    * Description: Checks if a given gate policy is currently enforced.
    */
    func hasAppliedGate(cGateName) {
        for oG in aAppliedGates {
            if upper(oG[:gate]) = upper(cGateName) { return true }
        }
        return false
    }

    /*
    * Function: removeGate
    * Description: Removes an applied gate from aAppliedGates and [M1] edges.
    */
    func removeGate(cGateName) {
        cUp = upper(trim(cGateName))
        bRemoved = false
        for i = len(aAppliedGates) to 1 step -1 {
            if upper(trim(aAppliedGates[i][:gate])) = cUp {
                del(aAppliedGates, i)
                bRemoved = true
            }
        }
        nEdges = 0
        if oM1 != NULL {
            nEdges = oM1.removeGateFromEdges(cGateName)
        }
        aAuditLog + ["REMOVE_GATE", cGateName, "ADMIN"]
        return [
            :allowed = true,
            :intent  = "REMOVE_GATE",
            :gate    = cGateName,
            :removed = (bRemoved or nEdges > 0),
            :edges_reset = nEdges,
            :message = f"Disabled gate {cGateName} ({nEdges} edge(s) reset)."
        ]
    }

    /*
    * Function: applyGate
    * Description: Interactive ImmunityTicket closure & M1 gate enforcement
    *              governed by PROPOSE_AND_CONFIRM (GLOBAL_GATE_EDIT).
    */
    func applyGate(cTargetOrTicket, cGateName = "", bConfirmed = false) {
        oGov = executeGovernedAction("GLOBAL_GATE_EDIT", cTargetOrTicket, bConfirmed)
        if not oGov[:allowed] {
            return oGov
        }

        cTarget = trim(cTargetOrTicket)
        cGate   = trim(cGateName)

        # Resolve ImmunityTicket ID (e.g. IMM-1 or IMM-P1)
        if left(upper(cTarget), 4) = "IMM-" and oM5 != NULL and oM1 != NULL and oM2 != NULL and oM4 != NULL {
            bMatched = false
            for oPT in aPurpleTickets {
                if upper(oPT[:ticket_id]) = upper(cTarget) {
                    cTarget  = oPT[:target]
                    if len(cGate) = 0 { cGate = oPT[:missing_m1_gate] }
                    bMatched = true
                    exit
                }
            }
            if not bMatched {
                aTickets = oM5.runSelfAudit(oM1, oM2, oM4)
                for oT in aTickets {
                    if upper(oT[:ticket_id]) = upper(cTarget) {
                        cTarget = oT[:target]
                        if len(cGate) = 0 { cGate = oT[:missing_m1_gate] }
                        exit
                    }
                }
            }
        }
        if len(cGate) = 0 { cGate = "Strict_Capability_Gate" }

        nUpdated = 0
        if oM1 != NULL {
            nUpdated = oM1.applyGateToTarget(cTarget, cGate)
        }
        recordAppliedGate(cTarget, cGate)

        nRemaining = -1
        if oM5 != NULL and oM1 != NULL and oM2 != NULL and oM4 != NULL {
            aAfter = oM5.runSelfAudit(oM1, oM2, oM4)
            nRemaining = len(aAfter) + len(aPurpleTickets)
        }

        return [
            :allowed           = true,
            :tier              = "PROPOSE_AND_CONFIRM",
            :status            = "GATE_APPLIED",
            :target            = cTarget,
            :gate              = cGate,
            :edges_updated     = nUpdated,
            :remaining_tickets = nRemaining,
            :message           = f"Applied gate {cGate} to {cTarget} ({nUpdated} edge(s) hardened). Remaining ImmunityTickets: {nRemaining}."
        ]
    }

    private

    func handleFreeFormQuery(cCommand) {
        aFacts = []
        cFoundSess = ""
        cFoundNode = ""
        cFoundAct  = ""

        # Extract mentioned S_* session, ACT_* actor, or M1 node ID
        aTokens = split(trim(cCommand), " ")
        for cTok in aTokens {
            cClean = stripPunct(cTok)
            if len(cClean) = 0 { loop }
            if left(upper(cClean), 2) = "S_" and len(cFoundSess) = 0 {
                cFoundSess = cClean
            }
            if left(upper(cClean), 4) = "ACT_" and len(cFoundAct) = 0 {
                cFoundAct = upper(cClean)
            }
            if oM1 != NULL and len(cFoundNode) = 0 {
                if oM1.getNode(cClean) != NULL {
                    cFoundNode = cClean
                }
            }
        }

        if len(cFoundAct) > 0 and oM3 != NULL {
            for oSt in oM3.getCampaignStories() {
                if upper(oSt[:actor_id]) = cFoundAct {
                    aFacts + oSt[:story_text]
                    exit
                }
            }
        }

        if len(cFoundSess) > 0 and oM3 != NULL {
            oSess = oM3.getSessionState(cFoundSess)
            bTrap = false
            nCanaries = 0
            if oM5 != NULL {
                bTrap = oM5.isTrapped(cFoundSess)
                if oM5.oCanaries != NULL {
                    for oCan in oM5.oCanaries.aCanaries {
                        if oCan[:session_id] = cFoundSess { nCanaries++ }
                    }
                }
            }
            cStages = joinList(oSess[:stages], "->")
            if cStages = "" { cStages = "NONE" }
            aFacts + f"Session {cFoundSess}: Zone={oSess[:last_zone]}, Score={oSess[:last_score]}, Stages={cStages}, Trapped={bTrap}, Canaries={nCanaries}"
        }

        if len(cFoundNode) > 0 and oM1 != NULL {
            cSum = oM1.summarizeForLLM(cFoundNode)
            aBlast = oM1.blastRadius(cFoundNode)
            aFacts + f"Node {cFoundNode}: {cSum}, BlastRadius={joinList(aBlast, ',')}"
        }

        if len(aFacts) = 0 {
            if oM4 != NULL and oM4.bHasLLM and oM4.oLLM != NULL and oM1 != NULL {
                nTrapped = 0
                if oM5 != NULL { nTrapped = len(oM5.oShadowRouter.aTrappedSessions) }
                aFacts + f"System: M1_Nodes={len(oM1.aNodes)}, M1_Edges={len(oM1.aEdges)}, TrappedSessions={nTrapped}, AppliedGates={len(aAppliedGates)}"
            else
                return NULL
            }
        }

        cFactsStr = joinList(aFacts, " | ")
        cBaseMsg  = f"[COPILOT FACTS] {cFactsStr}"
        nT0 = nanotime()
        aLastTrace = [
            :source         = "DETERMINISTIC",
            :tokens_per_sec = 0.0,
            :compact_prompt = "",
            :raw_output     = "",
            :think_text     = ""
        ]
        if oM4 != NULL and oM4.bHasLLM and oM4.oLLM != NULL {
            cSys = "You are MadarCarrier AI, a concise security copilot. Summarize only the given facts in 1-2 sentences."
            cUsr = f"[MODE: M6_CHAT]\nFacts: {cFactsStr}\nQuestion: {cCommand}"
            cPrompt = "<|im_start|>system" + nl + cSys + "<|im_end|>" + nl +
                      "<|im_start|>user" + nl + cUsr + "<|im_end|>" + nl +
                      "<|im_start|>assistant" + nl
            aLastTrace[:compact_prompt] = cPrompt
            try {
                oM4.oLLM.reset()
                oM4.oLLM.setTemperature(0.0)
                cRawAns   = oM4.oLLM.generate(cPrompt, 120)
                cThink    = oM4.extractThinkBlock(cRawAns)
                cCleanAns = cleanLLMOutput(cRawAns)
                nMs = (nanotime() - nT0) / 1000000.0
                nTps = 0.0
                try { nTps = 0.0 + oM4.oLLM.getTokensPerSecond() catch }
                if nTps <= 0.0 and nMs > 0.0 and len(cRawAns) > 0 {
                    nTps = (len(cRawAns) / 4.0) / (nMs / 1000.0)
                }
                aLastTrace[:source]         = "QWEN_LLM"
                aLastTrace[:tokens_per_sec] = nTps
                aLastTrace[:raw_output]     = cRawAns
                aLastTrace[:think_text]     = cThink
                cMsg = cBaseMsg
                if len(cCleanAns) > 0 { cMsg += nl + "[LLM Note] " + cCleanAns }
                return [
                    :allowed        = true,
                    :intent         = "COPILOT_QA",
                    :source         = "QWEN_LLM",
                    :elapsed_ms     = nMs,
                    :tokens_per_sec = nTps,
                    :compact_prompt = cPrompt,
                    :raw_output     = cRawAns,
                    :think_text     = cThink,
                    :facts          = cFactsStr,
                    :message        = cMsg
                ]
            catch
            }
        }

        nMs = (nanotime() - nT0) / 1000000.0
        return [
            :allowed        = true,
            :intent         = "COPILOT_QA",
            :source         = "DETERMINISTIC",
            :elapsed_ms     = nMs,
            :tokens_per_sec = 0.0,
            :compact_prompt = "",
            :raw_output     = "",
            :think_text     = "",
            :facts          = cFactsStr,
            :message        = cBaseMsg
        ]
    }

    func cleanLLMOutput(cText) {
        if not isstring(cText) { return "" }
        cOut = cText
        # Strip <think>...</think> blocks
        nS = substr(cOut, "<think>")
        while nS > 0 {
            nE = substr(cOut, "</think>")
            if nE > nS {
                cOut = left(cOut, nS - 1) + substr(cOut, nE + 8)
            else
                cOut = left(cOut, nS - 1)
            }
            nS = substr(cOut, "<think>")
        }
        # Strip broken ChatML / stop tags (including {iend| variants)
        aTags = ["<|im_end|>", "<|i|m_end|>", "{iend|>", "{iend|", "|iend|>", "|iend|", "<|endoftext|>", "<|im_start|>assistant", "<|im_start|>", "[MODE: M6_CHAT]"]
        for cTag in aTags {
            cOut = substr(cOut, cTag, "")
        }
        cOut = trim(cOut)
        if left(cOut, 5) = "Fact:" {
            nNL = substr(cOut, nl)
            if nNL > 0 { cOut = trim(substr(cOut, nNL + 1)) }
        }
        return cOut
    }

    func isIdentChar(ch) {
        nA = ascii(ch)
        return (nA >= 48 and nA <= 57) or (nA >= 65 and nA <= 90) or
               (nA >= 97 and nA <= 122) or ch = "_" or ch = "-"
    }

    func stripPunct(cTok) {
        cOut = trim(cTok)
        while len(cOut) > 0 and not isIdentChar(cOut[1]) {
            cOut = substr(cOut, 2)
        }
        while len(cOut) > 0 and not isIdentChar(cOut[len(cOut)]) {
            cOut = left(cOut, len(cOut) - 1)
        }
        return cOut
    }

    func extractLastToken(cText) {
        aParts = split(trim(cText), " ")
        if len(aParts) = 0 { return "" }
        return trim(aParts[len(aParts)])
    }

    func parseWhatIfArgs(cCommand) {
        cClean = substr(cCommand, "->", " ")
        aParts = split(trim(cClean), " ")
        aNodes = []
        for cP in aParts {
            cLow = lower(cP)
            if cLow != "what-if" and cLow != "what" and cLow != "if" and
               cP != "ماذا" and cP != "لو" and len(trim(cP)) > 0 {
                aNodes + trim(cP)
            }
        }
        return aNodes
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
