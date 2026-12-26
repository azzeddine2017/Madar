# MadarAegis Architecture

```mermaid
flowchart LR
    ENV["aegis_topology.json, Scan Target IP & Env"] --> DISC["TopologyAutoDiscover"]
    DISC --> M1["[M1] SystemSelfModel (Trust Graph)"]
    REQ["Incoming HTTP / Telemetry"] --> M2["[M2] AttackPrimitives & Normalizer"]
    M2 --> M1
    M1 --> M3["[M3] BehavioralRadar (EWMA + LiveAttackGraph)"]
    M3 -->|GREEN| ALLOW["Allow / Forward Upstream & Update Baseline"]
    M3 -->|YELLOW| WATCH["Silent Watch"]
    M3 -->|ORANGE / RED| FAST{"Learned Attack >= 0.82?"}
    FAST -->|Yes| M5["[M5] Shadow Trap + Canaries (EPISODIC_LEARNED_ATTACK)"]
    FAST -->|No| M4["[M4] HackerBrain (Qwen / Deterministic Fallback)"]
    M4 -->|DECEIVE_AND_TRAP| M5
    M4 -->|CONTAIN_AND_BRIEF| M5
    M4 -->|ALLOW_AND_LOG| ALLOW
    M5 --> M6["[M6] SysadminCopilot (3-Tier Governance + Apply Gate)"]
    M6 -->|Closed-Loop Calibration| M2
    M6 -->|Harden Edges| M1
    M1 & M2 & M3 & M6 <--> PERSIST["AegisPersistence (Atomic JSON + MadarVectorDB .vec/.idx/.meta)"]
```

## Operational Loops
1. **Startup Proactive Self-Audit, Evolutionary Fuzz & Shadow-Twin Vaccination:** `TopologyAutoDiscover` + `AegisPersistence` initialize `[M1]`..`[M6]`, then `ProactiveRedTeamer` tests `[M4_HYPOTHESIS]` / `ABUSE_OF_FUNCTIONALITY` predictions and multi-generation `runEvolutionaryFuzz` mutations in an isolated Shadow Digital Twin, attaches MITRE ATT&CK/ATLAS IDs, emits `ImmunityTickets`, and vaccinates `MadarVectorDB` via `vaccinateFromAudit()`.
2. **Live Reverse Proxy & Telemetry (`aegis_server.ring`):** Enforces applied gates (`Post_DNS_RFC1918_Egress_Gate`, `Server_Side_Policy_Limit_Gate`) and Active Preemptive Gates (`aPreemptiveBlocks` on `[M4]`-predicted `next_move`), runs `processEvent()` (fast-pathing `EPISODIC_LEARNED_ATTACK` matches and Dual-Critique borderline `ORANGE` checks), diverts trapped sessions to Canary-seeded Shadow Traps, abstracts multi-step Kill-Chain stories (`storeStoryEpisode`), and checks upstream responses via `inspectOutbound()`.
3. **3-Tier Human-in-the-Loop Governance (`[M6]`):**
   - `AUTO_SAFE`: Adaptive Tarpit, Shadow Trap diversion, per-session capability revocation (`NET_OUT`, `EXEC`, `FS_WRITE`).
   - `PROPOSE_AND_CONFIRM`: Permanent IP/user ban, global `[M1]` gate edits (`apply gate IMM-1`).
   - `NEVER_AUTO`: Destructive deletion, stopping core services, printing raw real secret values.

## Phase B Extensions (`[M3]` Advanced Radar & `[M5]` Dynamic Honeypot)
- **Cross-Identity Linking (`ActorFingerprint`):** `BehavioralRadar` maps `(remote_ip + User-Agent)` hints into `ActorId` records (`aActors`), sharing Kill-Chain stages, `hostile_hits`, `risk_history`, and `trapped` state across rotated `X-Session-Id` values.
- **Semantic OOD Detection:** `updateNormalCentroid` / `computeOODScore` maintain per-endpoint L2-normalized embedding centroids (`BgeModel` when present, 32-dim structural/bigram vector in headless mode) and emit `OOD_SEMANTIC_DRIFT` when cosine similarity drops below threshold.
- **Multi-Turn Crescendo:** `detectCrescendo` inspects the 16-step `risk_history` window for persistent rising slopes (`>= 5` turns, net rise `>= 0.14`) and escalates to `ORANGE` (`>= 0.68`).
- **Dynamic Context-Aware Shadow Honeypot & Bounded Tarpit:** `ShadowSessionRouter.respondInShadow` tailors decoys (`ENV_SECRET` `.env`, `IAM_KEY` metadata JSON, `AGENT_TOKEN`, `DB_TOKEN`) to the targeted endpoint, and `aegis_server.ring` enforces `AdaptiveTarpit` delays capped at `1500ms`.
- **Trace Hygiene:** `processEvent()` only copies `oM4.aLastTrace` when `oM4.analyzeDossier()` actually ran, keeping `raw_output`, `think_text`, and `tokens_per_sec` clean on fast-paths.

## Phase C Extensions (Contracts, Gate Authenticity, Memory & Campaigns)
- **`[M1]` Intent-Capability Contracts:** `setIntentContract` / `checkIntentViolations` audit static and `RUNTIME_SHADOW` edges against allowed relations and forbidden targets, emitting `INTENT_VIOLATION` (`CRITICAL`).
- **`[M5]` Gate Authenticity Audit:** `verifyGatesAuthenticity(oApp)` probes declared strong gates against `oApp.processEvent()` in an isolated session and flags un-enforced labels as `DECORATIVE_GATE_WARNING`.
- **`[M2]`/`[M6]` Memory Manager & Campaign Viewer:** `listEpisodes`, `promoteToHardNegative`, `deleteEpisode`, and `getCampaignStories()` power `/_aegis/memory*` endpoints and the `Logs & Traps` campaign narrative card.

## Proof-Based Purple-Team Attacker (`core/m5_prober.ring` + `playbooks/`)
- **`ScopeGuard` & `PlaybookRegistry`:** Enforces `aAllowedHosts`, destructive-method blocks, request caps, and `429`/`5xx` circuit-breaking while matching 6 compact JSON playbooks (`ssrf`, `path_traversal`, `idor`, `sqli_timing`, `xss_reflect`, `prompt_injection`).
- **`ActiveSurfaceCrawler` & Proof Oracles:** Crawls scoped targets into `[M1]`, requires deterministic proof (SSRF callback nonce, IDOR canary leak, unencoded XSS without CSP, 200 structural traversal marker, repeatable SQLi timing delta), replays proven PoCs through `MadarAegisApp` (`Before -> After`), vaccinates `MadarVectorDB`, and exports **SARIF v2.1.0**.
