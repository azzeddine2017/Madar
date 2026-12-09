
# MadarSentinel — Architecture & Implementation Specification

**MadarSentinel** is an autonomous, on-premise AI-native API Firewall, Adversarial Threat Radar, and Deception Gateway powered by the **Madar Runtime (Ring 1.27+ AI Dialect)**.

It is engineered to detect and neutralize automated reconnaissance, polymorphic exploit mutations, autonomous LLM hacking agents, and prompt injection attacks—operating fully locally with near-zero text memory overhead via `mmap` and decoupled SSD vector indexing.

---

## 1. High-Level System Architecture

The system enforces strict separation between the **Network Edge (Data Plane)** and the **Inspection Engine (Cognitive Plane)** to guarantee sub-millisecond pass-through for legitimate traffic and fault isolation under heavy load.

```text
                       +-----------------------------------+
                       |        Incoming HTTP / API        |
                       +-----------------+-----------------+
                                         |
                                         v
+-------------------------------------------------------------------------+
|  EDGE GATEWAY (Data Plane: NGINX / Caddy or Bolt Async Rust-Ring Proxy) |
|  - TLS Termination, Rate Limiting, IP Blacklist/Whitelist, Slowloris    |
|  - @before Request Interceptor -> Async/Internal Check (/api/inspect)   |
+------+------------------------------------+-----------------------------+
       |                                    | (Internal 127.0.0.1 + Secret)
       | [Verdict: ALLOW]                   v
       |                     +--------------------------------------------+
       |                     |   MADARSENTINEL DAEMON (HTTPLib Engine)    |
       |                     |                                            |
       |                     |  [Tier 0] Behavioral & Deterministic (<1ms)|
       |                     |   - DataFrame Timing Variance (nanotime)   |
       |                     |   - PCRE2 Extractor + Recursive Decoding   |
       |                     |                    |                       |
       |                     |  [Tier 1] Semantic Radar (<15ms, Zero-LLM) |
       |                     |   - BGE-M3 (1024-d) + MadarRAG (.vec/.idx) |
       |                     |   - AlQalam Hybrid Search + TwoTierMemory  |
       |                     |                    | (Gray Zone Only)      |
       |                     |  [Tier 2] Scoped Cyber LLM & Tarpit        |
       |                     |   - ChatML Sanitizer + Stateless Classifier|
       |                     |   - Deception / Context-Poisoning Engine   |
       |                     +--------------------+-----------------------+
       |                                          |
       |                                          | [Verdict: TARPIT]
       v                                          v
+--------------------+                 +----------------------------------+
|  Upstream Backend  |                 |  AI Deception Tarpit / Honeypot  |
|  (Protected App)   |                 |  (Synthetic Responses & Poison)  |
+--------------------+                 +----------------------------------+
```

---

## 2. Core Inspection Pipeline & Operational Procedures

Every request routed to `/api/inspect` traverses a **3-Tier Execution Pipeline** designed to resolve ~95% of traffic prior to generative inference.

### Tier 0: Behavioral & Deterministic Pre-Filter (`< 1ms` | Zero-LLM)
* **Modules:** `core/behavioral_dataframe.ring`, `core/security_extractor.ring`
* **Engine Primitives:** `nanotime()`, `QalamChronos`, `Madar DataFrame`, `dour` (SLJIT Auto-JIT), `ringregex` (PCRE2).
* **Procedures:**
  1. **Session Telemetry Aggregation:** Record per-session/per-IP timestamps into a rolling sliding window. Compute inter-arrival delta and standard deviation (`std`) via `DataFrame` to flag non-human request cadences and automated scanning bursts.
  2. **Recursive De-obfuscation:** Extract and decode nested Base64, Hex, and URL-encoded payload segments prior to pattern matching.
  3. **Deterministic Signature Matching:** Execute compiled PCRE2 rules against headers, URI paths, and decoded bodies for explicit SSRF targets (e.g., cloud metadata IPs), path traversal, SQLi, and known injection delimiters.
* **Exit Criteria:** Unambiguous exploit signatures trigger an immediate `BLOCK` or `TARPIT` verdict without invoking embedding or LLM layers.

### Tier 1: Semantic Threat Radar (`< 15ms` | Zero-LLM | Injection-Immune)
* **Modules:** `core/threat_radar.ring`
* **Engine Primitives:** `BgeModel` (`bge-m3-q4_0.gguf`, 1024-dim $L_2$-normalized embeddings), `MadarRAG` decoupled disk storage (`.vec`, `.idx`, `.meta` via $O(1)$ `fseek`), `AlQalam` (`QalamIndex`).
* **Two-Tier Knowledge Architecture (`TwoTierMemory`):**
  * **Tier 1 (`oBaseKB` — Read-Only):** Curated corpus of OWASP API Top 10 vectors, MITRE ATLAS adversarial LLM techniques, Prompt Injection archetypes, and **benign baseline traffic samples** (to suppress false positives). Records carry structured prefixes: `[CAT: <type> | SEV: <level> | ACT: <verdict>]`.
  * **Tier 2 (`oWorkingKB` — Validated Incident Store):** Stores newly observed attack payloads promoted **only after confirmed classification** to prevent adversarial memory poisoning.
* **Hybrid Scoring & Decision Thresholds:**
  * Compute combined score: `Hybrid = (w_dense * BGE_Cosine) + (w_lex * AlQalam_Lexical)`.
  * `Hybrid >= 0.85` (Attack match) -> Immediate `TARPIT` / `BLOCK`.
  * `Hybrid >= 0.85` (Benign match) -> Immediate `ALLOW`.
  * `0.55 <= Hybrid < 0.85` (Ambiguous / Gray Zone) -> Escalate to Tier 2.

### Tier 2: Scoped Cognitive Judge & Deception Engine (Gray Zone Only)
* **Modules:** `core/sanitizer.ring`, `core/tarpit_engine.ring`, `sentinel_app.ring`
* **Engine Primitives:** `QwenModel` / `DeepSeekModel` / `BitNet (1.58-bit)` with AVX2 or OpenCL Zero-Copy GPU acceleration (`fTemp = 0.0` for classification).
* **Procedures:**
  1. **Sanitization & Delimiter Isolation:** Strip or neutralize all model control tokens (`<|im_start|>`, `<|im_end|>`, `<tool_response>`, `</tool_response>`) from untrusted inputs before prompt assembly. Encapsulate payload strictly inside `<UNTRUSTED_PAYLOAD>...</UNTRUSTED_PAYLOAD>`.
  2. **Scoped Skill Inference:** Load only the domain-specific defensive skill (e.g., `skill_api_recon`, `skill_prompt_injection`) and manage context budgets via `MadarContextManager` to mitigate lost-in-the-middle degradation.
  3. **Stateless Execution:** Do not share global `aHistory` across requests. Multi-step correlation is restricted strictly to isolated per-session buffers (`aSessions[session_id]`).
  4. **Deception & Tarpit Generation:** Upon confirming an autonomous attacking agent (`verdict: TARPIT`), generate realistic synthetic API errors, honeypot schemas, or subtle context-poisoning directives designed to trap the attacker's reasoning loop and exhaust its token/compute budget.

---

## 3. Internal API Contract (`HTTPLib` Service)

The `MadarSentinel` daemon binds exclusively to `127.0.0.1` and loads all models once at startup.

### `POST /api/inspect`
**Required Header:** `X-Sentinel-Secret: <shared-hmac-or-token>`

**Request Payload:**
```json
{
  "ip": "203.0.113.45",
  "session_id": "sess_a9f82c",
  "method": "POST",
  "path": "/api/v2/users/export",
  "headers": {
    "user-agent": "python-httpx/0.27.0",
    "content-type": "application/json"
  },
  "payload": "{\"filter\": \"1=1 OR ...\"}",
  "timestamp_ns": 1733704200123456000
}
```

**Response Payload:**
```json
{
  "status": "ok",
  "verdict": "TARPIT",
  "tier_resolved": 1,
  "category": "API_RECON_INJECTION",
  "confidence": 0.91,
  "trap_response": {
    "status_code": 200,
    "content_type": "application/json",
    "body": "{\"users\":[{\"id\":1,\"role\":\"pending_audit\",\"debug_endpoint\":\"/internal/v0/trace\"}]}"
  },
  "latency_ms": 8.42
}
```

### Auxiliary Endpoints
* `GET /`: Live SOC Telemetry Dashboard (`HTMLLib` / `Bolt` SSE stream) showing intercepted sessions, tier distribution, and latency metrics.
* `GET /api/status` *(Authenticated)*: Runtime health, loaded model hashes, and KB chunk counts.
* `CLI Mode (--fast-mode)`: Disables Tier 2 generative inference for ultra-low-latency CPU-only deployments (Tier 0 + Tier 1 only).

---

## 4. Security Invariants & Hardening Standards

1. **Zero Execution Surface:** Diagnostic or file-mutating agent tools (`RingRunTool`, `WriteFileTool`, `ReadFileTool`) and unauthenticated `@tool(...)` bypass routes are strictly prohibited.
2. **Bounded Defensive Actions:** Any automated enforcement action (temporary IP ban, rate throttle, tarpit routing) must validate against RFC 1918 private ranges, loopback (`127.0.0.1`), and administrator whitelists, enforcing strict TTL caps.
3. **Concurrency & State Integrity:** Model KV-cache access and `oWorkingKB` writes must be serialized or worker-isolated so concurrent `HTTPLib` threads cannot corrupt inference state or cross-contaminate tenant sessions.
4. **Structured Serialization:** All outbound JSON must pass through deterministic escaping (`safeToJSON`); untrusted inputs must never be interpolated into dynamically evaluated code strings.
5. **Commercial Model Licensing:** Production GGUF weights and LoRA adapters must adhere to permissive commercial licenses (e.g., Apache-2.0 such as `BaronLLM-v2` / Qwen-based security models or custom LoRA adapters).

---

## 5. Repository Structure

```text
MadarSentinel/
├── ARCHITECTURE.md               # System specification & operational blueprint
├── sentinel_app.ring             # Core 3-Tier pipeline orchestrator (SentinelApp)
├── sentinel_server.ring          # Hardened HTTPLib daemon + SOC Dashboard
├── edge/
│   ├── nginx_mirror.conf         # Reference NGINX edge proxy & inspection config
│   └── bolt_gateway.ring         # Bolt async gateway + SSE live alert stream
├── core/
│   ├── behavioral_dataframe.ring # Timing & burst analysis (DataFrame + nanotime)
│   ├── security_extractor.ring   # PCRE2 artifact extraction & recursive decoding
│   ├── threat_radar.ring         # BGE-M3 + MadarRAG (.vec/.idx/.meta) + AlQalam
│   ├── sanitizer.ring            # ChatML & delimiter injection sanitizer
│   └── tarpit_engine.ring        # Deception payload & honeypot generator
├── skills/                       # Scoped security analysis playbooks (.md/.ring)
├── threat_kb/                    # Curated attack & benign baseline datasets
└── tests/
    ├── test_tier0_tier1.ring     # Offline precision & latency benchmark suite
    └── red_vs_blue_sim.ring      # Automated adversarial LLM simulation harness
```

---

## 6. Phased Implementation Roadmap

### Phase 1: Core Detection Engine & Offline Benchmark
* Implement `core/sanitizer.ring`, `core/behavioral_dataframe.ring`, `core/security_extractor.ring`, and `core/threat_radar.ring`.
* Build an initial `threat_kb` dataset combining OWASP API attacks, prompt injections, and benign baseline requests into `.vec/.idx/.meta`.
* Validate false-positive rate and sub-15ms Tier 0/1 latency via `tests/test_tier0_tier1.ring`.

### Phase 2: Hardened Inference Daemon & SOC Dashboard
* Implement `sentinel_app.ring` (Stateless Tier 0 -> Tier 1 -> Tier 2 orchestration) and `sentinel_server.ring` (`HTTPLib` bound to `127.0.0.1` with `X-Sentinel-Secret` auth).
* Implement `--fast-mode` (Zero-LLM) and live SOC telemetry UI (`HTMLLib`).
* Run concurrency stress tests against parallel HTTP requests to verify KV-cache thread safety.

### Phase 3: Adversarial Simulation & LoRA Specialization
* Deploy `tests/red_vs_blue_sim.ring` to pit an attacking LLM against `MadarSentinel`, logging bypass attempts.
* Fine-tune a lightweight security **LoRA** adapter (targeting payload triage and deception synthesis) for low-footprint `1.5B` / `3B` / `7B` GGUF deployment.

### Phase 4: Production Edge Gateway Integration
* Ship reference `edge/nginx_mirror.conf` for drop-in enterprise deployment.
* Integrate `edge/bolt_gateway.ring` (`Bolt`) as a standalone async front-end appliance providing TLS, `@before` inspection hooks, rate limiting, IP blacklists, and real-time WebSocket/SSE threat feeds.
```
