# MadarAegis — Autonomous Hacker-Minded Cyber Guardian

`MadarAegis` is a standalone, production-ready autonomous cyber defense system built inside `examples/MadarAegis/` on the **Madar** runtime (AI-Native Ring 1.27).

## Zero-Friction 1-Command Quick Start (Default Port `8095`)
No `--upstream` or manual `MADAR_AEGIS_SECRET` setup is required. `MadarAegis` listens on `127.0.0.1:8095`, auto-generates a local secret in `data/.aegis_secret`, and prints your clickable War-Room Cockpit URL (`http://127.0.0.1:8095/_aegis/soc?secret=...`):

```powershell
# Windows (Standalone Cockpit + Sensors + 1-Click Attack Lab on port 8095)
aegis.bat --open

# Linux / macOS
chmod +x aegis.sh
./aegis.sh --open

# Or directly via Ring
ring aegis.ring --port 8095 --open
```

### VectorDB Semantic Episodic Memory (`VectorDB: ACTIVE`)
When `models/bge-m3-q4_0.gguf` is present, `MadarAegis` automatically activates `BgeModel` + `MadarVectorDB` (`1024`-dim) and immediately persists learned attack tactics and Hard Negatives to `data/aegis_episodic.vec`, `data/aegis_episodic.idx`, and `data/aegis_episodic.meta` on every `storeEpisode()` call. In headless CI without weights, it falls back cleanly to in-memory Jaccard matching.

### Useful Modes
- **Protect a backend app (Reverse Proxy):** `aegis.bat --protect 127.0.0.1:3000 --open`
- **Enable local `0.5B` LLM (`madar-carrier-v3-0.5b`):** `aegis.bat --llm --open`
- **Attach lazy Deep Audit model (`1.5B`/`3B`):** `aegis.bat --llm --deep-llm ../../models/qwen2.5-coder-3b-instruct-q4_0.gguf --open`
- **Interactive Terminal War-Room:** `aegis.bat --cli`

## War-Room Cockpit Dashboard (`/_aegis/soc`) & How to Test It
When you run `aegis.bat --open` (or `aegis.bat --llm --open`), the browser opens the **Sidebar Multi-View Cockpit** automatically with your local secret (`data/.aegis_secret`).

1. **Overview:** 4 KPI cards (`Trust Nodes`, `Open ImmunityTickets`, `Trapped Sessions`, `Avg Processing`), top open ticket, and last 5 critical incidents.
2. **Attack Lab (No `curl` needed):** 4 preset scenarios (*Hex SSRF*, *Benign Dev Hard Negative*, *Path Traversal*, *Indirect Prompt Injection* on `/api/agent` testing `CONTROL_PLANE_CROSSING` + `COVERT_EXFILTRATION`) plus a **Custom Probe** form (`Session ID`, `Endpoint`, `Payload`) showing `[M2] -> [M3] -> [M4] -> [M5]` results.
3. **Logs & Traps:** Trapped sessions (`Release FP` / `Ban`) and filterable Event & Briefing log (`All`, `ORANGE+RED`, `Shadow Trap`, `Hard Negative`).
4. **Trust Map & Gates:**
   - **Proactive Red-Team & Hypothesis Lab (`POST /_aegis/audit`, `POST /_aegis/fuzz`):** Click **Run Proactive Self-Audit** (or **Deep Audit** for `--deep-llm`) to synthesize Zero-Day & Abuse-of-Functionality hypotheses, map `MITRE ATT&CK / ATLAS` IDs, and auto-vaccinate `MadarVectorDB`. Click **Run Evolutionary Fuzz** (`[M5]`) to mutate seed attacks across generations, discover radar bypasses (`< 0.65`), and auto-vaccinate `MadarVectorDB`. Click **Test Un-attacked Flaw ($50 Refund AI)** (`unattacked_hypothesis`) to simulate a `Prompt_Only_$50_Limit` bypass (`Server_Side_Policy_Limit_Gate`).
   - **Scan Target IP (`POST /_aegis/scan`):** Probe common ports (`22, 80, 443, 3000, 5000, 6379, 8000, 8080, 8090, 8095, 11434`) on `127.0.0.1` or LAN IPs and surface open services/risks.
   - `[M1]` edges table (`RUNTIME_SHADOW` highlighted), `ImmunityTickets` (`Fix / Apply Gate`), and `What-If` simulator.
5. **Copilot Chat (`[M6]`):** Full-height chat UI with quick chips and per-reply timing/source badges (`Time: ...ms | Source: QWEN_LLM / DETERMINISTIC`).
6. **Debug & Timing (`--debug` or topbar toggle):** Per-stage timing (`m2_ms`, `m3_ms`, `m4_ms`, `total_ms`), `tokens/sec`, `fallback_reason`, `raw_output`, and full `<think>...</think>` reasoning.

## Real Sensor / Telemetry Bridges (No Proxy Required)
Forward live events from existing servers or host files into `POST /_aegis/ingest`:
- **Log Tailer (`aegis_log_bridge.ring`):** Tails `access.log` and forwards new lines to `/_aegis/ingest`:
  ```powershell
  ..\..\bin\ring.exe aegis_log_bridge.ring --file access.log --target http://127.0.0.1:8095/_aegis/ingest
  ```
- **Host Sensor (`aegis_host_sensor.ring`):** Monitors sensitive file presence (names only) and reports to `/_aegis/ingest`:
  ```powershell
  ..\..\bin\ring.exe aegis_host_sensor.ring --target http://127.0.0.1:8095/_aegis/ingest
  ```

## Build a Portable Executable (`ring2exe`)
```powershell
cd examples\MadarAegis
ring2exe aegis.ring
```

## Architecture (Compute Stratification)
- **95% Deterministic Ring (< 15ms):** `[M1]` Trust-Boundary Graph & Auto-Discovery, `[M2]` 8 Mechanical Attack Primitives & Parser-Differential Normalizer, `[M3]` EWMA Behavioral Radar & LiveAttackGraph, `[M5]` Canary Deception & Shadow Digital Twin, `[M6]` 3-Tier Governed Sysadmin Copilot & Gate Closure.
- **Scoped Cognitive Reasoning:** `[M4]` HackerBrain supports `QwenModel` (`madar-carrier-v3-0.5b`, CPU threads, `temp=0.0`, compact `<=120`-token ChatML prompt) with a deterministic rule-based fallback for headless/CI execution.

## Project Layout
- [aegis.ring](aegis.ring), [aegis.bat](aegis.bat), [aegis.sh](aegis.sh) — Unified 1-command launcher
- [aegis_app.ring](aegis_app.ring) — Main orchestrator (`MadarAegisApp`)
- [aegis_cli.ring](aegis_cli.ring) — Interactive War-Room CLI (`--llm`, `/llm on`, `sim`)
- [aegis_server.ring](aegis_server.ring) — Hardened `RingHTTPLib` Reverse Proxy, `/_aegis/simulate` Attack Lab & Flicker-Free Cockpit
- [package.ring](package.ring) — RingPM package descriptor
- [core/m1_self_model.ring](core/m1_self_model.ring) — `[M1]` SystemSelfModel
- [core/m1_autodiscover.ring](core/m1_autodiscover.ring) — `[M1]` TopologyAutoDiscover
- [core/m2_primitives.ring](core/m2_primitives.ring) — `[M2]` AttackPrimitives & EpisodicMemory
- [core/m3_radar.ring](core/m3_radar.ring) — `[M3]` BehavioralRadar & LiveAttackGraph
- [core/m4_hacker_brain.ring](core/m4_hacker_brain.ring) — `[M4]` HackerBrain
- [core/m5_deception.ring](core/m5_deception.ring) — `[M5]` DeceptionEngine & ProactiveRedTeamer
- [core/m6_copilot.ring](core/m6_copilot.ring) — `[M6]` SysadminCopilot
- [core/aegis_persistence.ring](core/aegis_persistence.ring) — Atomic JSON + `MadarVectorDB` persistence
- [core/aegis_server_helpers.ring](core/aegis_server_helpers.ring) — Auto-secret, `/_aegis/status` JSON, & Attack Lab helpers

- **Phase B Radar, Deception & Trace Hygiene:**
  - **Cross-Identity Linking (`ActorFingerprint`):** Links rotated `X-Session-Id` headers sharing `(remote_ip + User-Agent)` into a unified `ActorId`, inheriting Kill-Chain momentum and persisting Shadow Traps across session rotation.
  - **Semantic OOD Anomaly Detection:** Tracks per-endpoint normalized centroids via `BgeModel` (with deterministic 32-dim fallback) to flag zero-signature `OOD_SEMANTIC_DRIFT` while respecting the anti-false-positive cap.
  - **Multi-Turn Crescendo Tracking:** 16-step sliding `risk_history` detects gradual rising escalation (`CRESCENDO_DETECTED`) across 5–10 low-risk turns and escalates to `ORANGE`.
  - **Dynamic Context-Aware Shadow Honeypot & Bounded Tarpit:** `ShadowSessionRouter.respondInShadow` serves realistic endpoint-specific decoys (`/read` `.env`, `/fetch` IAM metadata, `/agent` tool output, DB query rows) with distinct `CANARY_*` tokens, while `aegis_server.ring` applies bounded `AdaptiveTarpit` throttling (`<= 1500ms`).
  - **Trace Hygiene:** Fast-paths (`APPLIED_GATE`, `SHADOW_TRAP_PERSIST`, `EPISODIC_LEARNED_ATTACK`, `DETERMINISTIC`) reset `raw_output`, `think_text`, and `tokens_per_sec` (`0.0`) so `Debug & Timing` never carries stale LLM traces.

- **Phase C Governance, Contracts & Campaign Intelligence:**
  - **Intent-Capability Contracts (`[M1]`):** `setIntentContract` + `checkIntentViolations` detect `CRITICAL` `INTENT_VIOLATION` edges when static or `RUNTIME_SHADOW` flows break declared allowed relations or forbidden targets.
  - **Gate Authenticity Audit (`[M1]`/`[M5]`):** `verifyGatesAuthenticity` actively probes strong gates declared on `[M1]` edges and emits `DECORATIVE_GATE_WARNING` if a gate label is not enforced in the runtime pipeline.
  - **Memory & Hard-Negative Manager (`[M6]`):** `GET /_aegis/memory`, `POST /_aegis/memory/promote`, `/delete`, and `/prune` (plus UI table in `Trust Map & Gates`) let admins promote, delete, or prune episodes.
  - **Cross-Session Campaign Story Viewer (`[M6]`):** `BehavioralRadar.getCampaignStories()` aggregates rotated sessions sharing an `ActorId` into unified campaign narratives in `Logs & Traps` and Copilot Q&A (`campaigns` / `الحملات` / `ACT_*`).

- **Proof-Based Purple-Team Attacker (`core/m5_prober.ring` + `playbooks/`):**
  - `ScopeGuard` firewall (strict `aAllowedHosts`, blocks `DELETE`/`/delete`/`/drop`/`/destroy`, halts on `429` or `>= 3` consecutive `5xx`).
  - `ActiveSurfaceCrawler` discovers `/`, `/robots.txt`, `/openapi.json`, `<a href>`, `<form action>`, `<input name>`, query params, `<script src="*.js">` SPA API routes (`/api/*`, `/rest/*`, `/v1/*`), and live `[M3]`-observed endpoints into `[M1]` (skipping static assets, deduplicating `[M1]` edges, and ignoring 404 probes).
  - Deterministic Proof Oracles (`PROVEN` vs `UNPROVEN`): Unauthenticated Sensitive API Exposure (`proveUnauthSensitiveAPI` -> `Auth_Middleware_Gate` enforcing `401 Unauthorized` in Proxy & `processEvent()`), safe read-only GET API probes (SQL/DB error leaks, XSS, traversal), SSRF Callback Nonce (`GET /_aegis/callback/:nonce`), Dual-Account IDOR (`token_a` vs `token_b`), Reflected XSS (`<aegis_xss_NONCE>` in `text/html` without CSP), Path Traversal structural markers, Timing SQLi repeatable delta, and Indirect Prompt Injection. Unshielded `PROVEN` findings automatically surface as actionable `ImmunityTickets` (`IMM-P*`) with **Fix Now**.
  - `Before vs After` Shield verification (`POST /_aegis/purple`, `purple-scan` in Copilot, **Run Proof Scan** button), `LessonsStore` (`data/aegis_lessons.json`), and **SARIF v2.1.0** export (`data/aegis_purple_report.sarif`).

- **Authorized Target Assessment Engine (`core/m5_prober.ring`, `core/m5_browser.ring`, `playbooks/`):**
  - **Flexible `ScopeGuard` Policy (`data/aegis_scope.json`):** Supports exact hosts, CIDR (`192.168.10.0/24`), wildcards (`*.client.com`), `!exclude` negation rules (`!payments.client.com`), hard-denies `169.254.169.254`, requires `authorized: true` + `authorization_note` for non-loopback targets, and logs all scans to `data/aegis_scan_audit.log`.
  - **HTTPS & Auth Support:** Auto-selects `libcurl.ring` for `https://`, custom headers, cookies, and no-redirect `Open Redirect` detection, plus `RingHTTPLib` `Client` for local `http://`.
  - **11 Modular Playbooks & Proof Oracles:** `sensitive_files`, `idor`, `sqli_timing`, `xss_reflect`, `dom_xss` (`HeadlessBrowserOracle` with Edge/Chrome `--headless=new --dump-dom`), `open_redirect`, `cors_misconfig`, `ssrf`, `path_traversal`, `cookies_headers`, and `prompt_injection`.
  - **Multi-Format Reports (`data/reports/`):** Generates executive offline-ready HTML5 `report.html` (`core/aegis_report_html.ring` with inline SVG severity chart, collapsible finding cards, `@media print` PDF styling, and SHA-256 digest), `report.md`, `report.sarif` (`SARIF v2.1.0`), and `report.json` (`POST /_aegis/assess`, `GET /_aegis/reports/{html|md|sarif|json}`) inside **Developer Mode**.
- **Unified Multi-Provider AI Brain & Guardian Self-Hardening (`core/aegis_llm_provider.ring`):**
  - **1 Provider + 2 Lanes:** `fast` lane (`local_fast` 0.5B or `off`) for real-time traffic; `deep` lane (`local_fast` | `local_deep` | `local_openai` | `external_openai` opt-in via `AEGIS_LLM_API_KEY`) for `[M4_HYPOTHESIS]`, `[M5]` 5-Step AI Assessment Orchestrator, and `[M6]`.
  - **Mandatory Pre-Flight Safety:** `AegisHtmlSanitizer` (strips scripts/styles/comments/hidden DOM/zero-width), `AegisPrivacyMasker` (session-scoped `[[SEC_...]]` placeholders), `SchemaSkeletonizer` (strips real JSON values), Budget Circuit Breaker, and Zero-Trust `validateLLMProposal`.
  - **Self-Hardening:** Bounded memory eviction (`aSessions<=512`, `aActors<=256`, `aCanaries<=512`, `aEventLogs<=200`, `aDebugTrace<=100`), Two-Tier Memory Promotion (`PROVISIONAL` vs `CONFIRMED_VACCINE`), `--trust-proxy` header spoofing guard, security headers, and CSRF `Origin` checks on `/_aegis/*`.
- **Simple Guardian Mode (Default) & Developer Mode (`--dev`):**
  - By default, `/_aegis/soc` opens in **Simple Guardian Mode** (3 calm tabs: **Protection**, **Activity & Threats**, **Assistant**) with plain-language risk descriptions, dynamic **App to Protect** configuration (`POST /_aegis/config` without restarting), **Observe-Only / Safe Monitor** toggle (`bObserveOnly`, logging `WOULD_BLOCK`/`WOULD_TRAP` without blocking live traffic), **Active Protections** with 1-click **Disable** (`POST /_aegis/gates/remove`), **Trust User (False Alarm)** updating activity rows to `Allowed (Trusted)`, and 1-click **Verify & Protect My App** + **Fix Now**.
  - Pass `--dev` or toggle **Developer Mode: ON** at the bottom of the sidebar to access all 6 engineering tabs (`Overview`, `Attack Lab`, `Logs & Traps`, `Trust Map & Gates`, `Copilot Chat`, `Debug & Timing`).

## Running Tests & Security Benchmark
```powershell
cd examples\MadarAegis\tests
ring run_all_tests.ring
ring benchmark_security.ring
```
