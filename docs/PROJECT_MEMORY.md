# Madar Project Memory & Architectural Registry

## 🏛️ Strategic Vision: Unified Cognitive, Tensor & Decision Intelligence Runtime
**Madar (مدار)** is engineered as an ultra-fast, lightweight (< 4 MB runtime core), multi-modal cognitive, tensor, and mathematical execution engine built on **Ring**.

It unifies three decoupled pillars:
1. **Modernized Ring/Madar VM & Language Core:** Pythonic ergonomics (`f-strings`, comprehensions, slicing, default args), `dour` SLJIT Auto-JIT, native `async`/`await`, Computed Gotos, UTF-8 Arabic support, and RFC 8259 `--json-errors`.
2. **Native Tensor & Neural Inference Engine (`madar_ai`):** Embedded C99 GGML, zero-copy `RingTensor`, memory-mapped GGUF (`Q4_0`, `Q8_0`, `Q6_K`, BitNet `I2_S`), AVX2/FMA SIMD, OpenCL GPU offloading, LoRA training/export, BGE-M3 RAG, C-backed `DataFrame`, and Three-Tier `MadarAgent`.
3. **Decision Intelligence & Operations Research (`MadarOpt`):** High-speed combinatorial optimization and algebraic LP/MILP solvers for industrial problems (1D/2D Cutting Stock, Bin Packing, What-If Simulation).

---

## 🛠️ Engineering Standards & Protocols (`AgentCodeGear_EN.md`)
1. **Supreme Operating Principles (Code Gear-1):**
   - **Module-Driven Engineering (MDE):** Deconstruct into prioritized, self-contained modules; verify each before proceeding.
   - **Madar-First Modern Syntax:** Prefer `f-strings`, `dour` JIT loops, list comprehensions, `seq[start:stop:step]` slicing, default arguments, and `RingTensor` over legacy workarounds.
   - **Surgical Precision:** Read/inspect before editing; avoid blind overwrites.
   - **Autonomous Self-Correction:** Diagnose compiler/runtime/tensor issues via `ring --json-errors <file.ring>`.
   - **Zero Node.js Dependency:** Use `ringpm` or native C extensions exclusively.
   - **Intuition-First UI/UX:** Follow Jacob's Law for user interfaces.
2. **Coding Conventions:**
   - **Hungarian Notation:** `c` (String), `n` (Number), `a` (List/Array), `o` (Object), `b` (Boolean).
   - **Encapsulation & Safety:** Use `private` class sections, `try ... catch` with contextual `cCatchError` (`Line %d %s in %s`), and inline function docblocks.
3. **Persistent Memory Protocol:** Bootstrap context from `docs/PROJECT_MEMORY.md` / `CHANGELOG.md` / `git log` on new sessions; record verified architectural milestones here and in `CHANGELOG.md`.

---

## ⚙️ Core Runtime & Language Milestones (`0.1.0-alpha` – `0.4.0-alpha`)

### 1. Modern Syntax & VM Dispatch Acceleration
- **Scanner & Parser Enhancements:**
  - `f-strings` (`f"..."`, `f'...'`, `f`...``): Scanner-level desugaring with up to 8 nesting levels (`RING_SCANNER_MAXFSTRINGLEVEL = 8`).
  - **List Comprehensions:** `[expr for var in source (if cond)?]` supporting chained `if` filters and nested `for` clauses (`ICO_LISTSTART`, `ICO_JUMPFOR`, `ICO_LISTITEM`, `ICO_LISTEND`).
  - **Advanced Slicing (`ICO_SLICE`):** 1-based inclusive Python-style `seq[start:stop:step]`, negative indices, and `seq[::-1]` reversal while preserving `user[:key]` map lookups.
  - **Default Arguments (`ICO_CHECKARG`):** Dynamic call-time evaluation in callee scope (no shared mutable default bug), plus `argcount()` / `paramcount()`.
  - **Native `async` / `await` (`ICO_AWAIT`):** First-class `K_ASYNC` / `K_AWAIT` keywords (78 total keywords) and `ring_vm_await()`.
- **Execution Speedups:**
  - **`dour` (دُر) Auto-JIT Loops:** SLJIT native x86_64 compilation for pure numerical loops (**7x–90x speedup**). Introspection: `jit_available()`, `jit_autoloops()`, `jit_sumsq(N)`.
  - **Computed Gotos (`RING_VM_COMPUTEDGOTO 1`):** GCC/Clang direct threading and MSVC monolithic inlined dispatch loop (`language/src/vmcgoto.c`).
  - **`for-in` Compiler Fixes:** Single-evaluation hoisting for anonymous expressions (eliminating $O(N^2)$ bottleneck: >2 min $\to$ ~15 ms) and `lFastLen` zero-copy substring/list indexing.

### 2. Diagnostics, Unicode & System Primitives
- **Structured JSON Diagnostics (`--json-errors` / `MADAR_JSON_ERRORS=1` / `madar_json_errors()`):** Full RFC 8259 coverage (`C1`–`C31`, `S1`–`S3`, `R1`–`R55`, `E1`–`E18`, `TENSOR_ERR`), token reconstruction for `eval()`, visual caret markers, and Levenshtein fuzzy fix hints.
- **Native UTF-8 Arabic & Unicode:** Bijective multi-byte UTF-8 `ascii(cChar)` and `char(nCode)` (`char(ascii("م")) == "م"`).
- **Hardware Monotonic Timers & Console I/O:** `nanotime()`, `microtime()`, `perf_counter()`, `hrtime()`, `Chronos` class (`libraries/chronos.ring`), and non-blocking `checkkey()`, `kbhit()`, `getkey()`.

---

## 🧠 Tensor, AI & Cognitive Runtime (`0.1.0-alpha` – `0.4.3-alpha`)

### 1. `RingTensor`, GGML & GGUF Core
- **Native `RingTensor` (`language/src/ring_tensor.c`):** Ref-counted contiguous `RingTensorStorage` (up to 8 dims, `Float32`, `Float16`, `Int8`, `Int32`, `Float64`), zero-copy views/slices/reshapes, cache-blocked $IKJ$ `tensor_matmul`, and native VM operator overloading (`+`, `-`, `*`, `/`) in `vmexpr.c`.
- **Embedded C99 GGML & Zero-Copy GGUF (`ring_gguf.c`):** Win32 `CreateFileMapping` / `MapViewOfFile` memory-mapped GGUF v2/v3 loader; BPE (GPT-2/Qwen) and SentencePiece/T5 tokenizers; `Q4_0`, `Q8_0`, `Q6_K`, `F16`/`F32`, and **BitNet b1.58 `I2_S`** ternary weights (`RING_GGUF_TENSOR_I2_S = 35`, 7.5x compression vs FP16).
(A crucial tip for your other projects, such as MadarVectorDB and the GGUF exporter: whenever you need to write raw binary bytes with values ​​between 128 and 255 from within your Ring code in Madar, you must use `left(int2bytes(n), 1)` instead of `char(n)`, because `char(n)` is now reserved for UTF-8 text!)

### 2. Hybrid CPU (AVX2) + OpenCL GPU Inference & LoRA Training
- **SIMD & Dynamic OpenCL (`opencl_stub.h`):** Runtime `LoadLibraryA("OpenCL.dll")` with zero SDK link dependencies and automatic AVX2/FMA/F16C CPU fallback.
- **Zero-Copy VRAM & Fused Pipelines:** Pre-mapped `pGPUBuf` across all 28 layers ($Q, K, V, \text{Out}$, FFN Gate/Up/Down, LM Head); chunked layer-wise prefill ($B \le 32$, 32x DRAM traffic reduction); fused SwiGLU FFN GPU pipeline (`madar_gpu_ffn_fused_batch`, 3x decode speedup); FP16 compressed KV-Cache (`nMaxSeq = 2048`).
- **Native LoRA Inference, Training & Export (`0.4.2`–`0.4.3`):**
  - Runtime adapter fusion $y += \text{scale} \cdot (B \cdot (A \cdot x))$ via `.loadLoRA()`, `.enableLoRA()`, `.setLoRAScale()`.
  - Chunked teacher-forcing LoRA training (`ring_model_train_chunk`, 66x fewer OpenCL launches, sub-second per sample on T4) with Fisher-Yates `MadarInstructDataset.shuffle()`.
  - Standalone merged GGUF exporter (`ring_model_export_merged_gguf` + `quantize_row_q4_0_fast`, <4s export).

### 3. BGE-M3 RAG, DataFrames & `MadarAgent`
- **BGE-M3 / BERT Encoder (`BgeModel`):** 24-layer bidirectional non-causal transformer with AVX2 `layernorm`, `fast_gelu`, and 1024-dim $L_2$-normalized CLS embeddings; `VectorStore` binary cache (<9 ms) and `RAGPipeline` (`libraries/madar_ai/rag.ring`).
- **C-Accelerated `DataFrame` (`libraries/madar_ai/dataframe.ring`):** Zero-dependency `read_csv()` binding numerical columns to `RingTensor` (`mean`, `sum`, `min`, `max`, `std`, `filter`, `select`, `describe`).
- **Three-Tier `MadarAgent` (`examples/MadarAgent/`):**
  - Tier 1: Zero-LLM instant FAQ/greeting (<1s).
  - Tier 2: Zero-LLM PCRE2 (`ringregex`) direct tool execution (~1.4s).
  - Tier 3: Scoped prompt + Ephemeral RAG + `SemanticIntentRouter` (BGE-M3 `intent_cache.bin`, <1ms load) + real-time streaming with `Esc`/`Ctrl+C` cancellation.

---

## 📦 Decoupled Architecture Principles
1. **Zero-Coupling Boundary:**
   - Neural/LLM inference (`MadarAgent`, GGUF) is strictly decoupled from the mathematical optimization engine (`MadarOpt`).
   - `MadarOpt` has zero dependency on neural weights, GPU VRAM, or prompt text generation.
2. **Headless & Microservice Design:**
   - Industrial plants run headless solvers. Inputs are structured tables (CSV, JSON, SQL/ERP databases), and outputs are deterministic execution schedules (Gantt-compatible JSON, CSV cutting lists).
3. **Numerical Acceleration Rules:**
   - `dour` JIT (SLJIT) accelerates scalar arithmetic, numeric loop reductions, and continuous arrays.
   - Dynamic objects and strings remain in standard VM bytecode; inner calculation kernels stay strictly numerical.

---

## 🔬 `MadarOpt` Milestones & Verified Benchmarks

### 1. `MadarOpt 0.1.0-alpha` (Cutting Stock & Bin Packing)
- **Module:** `libraries/madar_opt/`
- **Problem Formulation:** 1D Linear Cutting Stock with blade saw kerf compensation.
- **Solvers:**
  - `HeuristicCuttingSolver`: First-Fit Decreasing (FFD) and Best-Fit Decreasing (BFD).
  - `GeneticCuttingSolver`: Multi-generation evolutionary search with elitism, tournament selection, and Order Crossover (OX).
- **Industrial Benchmark Results:**
  - Work order: 80 parts, 173 linear meters of profile.
  - Manual naive baseline: 40 stock bars, 67 meters waste (27.92% scrap), Cost: $1,800 USD.
  - MadarOpt BFD / GA: 30 stock bars, 7 meters waste (3.89% scrap), Cost: $1,350 USD.
  - **Direct ROI: $450 USD saved and 60 meters of metal saved on a single order.**
  - **Latency:** BFD solver finished in **6 milliseconds**.

### 2. RingTensor vs `dour` in Operations Research (Empirical Findings)
- **The Reality of `dour` (Auto-JIT):** Excellent for pure scalar mathematical reductions without branching ($s += x \cdot x$). Falls back to interpreted VM bytecode on dynamic list indexing (`aList[i]`) or conditional branching (`if`).
- **The Dominance of `RingTensor` (In-Core AVX2 SIMD):**
  - Formulated batched GA candidate evaluation as matrix multiplication $Y = A \cdot w$ ($A \in \{0, 1\}^{M \times N}$, $w \in \mathbb{R}^{N \times 1}$) via single hardware GEMM call.
  - **Benchmark (`benchmarks/benchmark_tensor_vs_list.ring`):** 1,000 evaluations across 40 bars $\times$ 80 items (3.2M ops): Standard Ring List loops **2,775.02 ms** vs Madar `RingTensor` **24.42 ms** (**113.64x FASTER**).

### 3. Production Ingestion & Headless CLI Engine
- **Module:** `libraries/madar_opt/io/` & `libraries/madar_opt/cli.ring`
- **Data Ingestion (`OptDataLoader`):** Ingests factory CSV work orders (`item_id, length, quantity`).
- **Plan Export (`OptPlanExporter`):** Emits `cutting_plan.csv` and CNC/MES-ready `cutting_plan.json`.
- **Verification Run:** 106 pieces (193.9 meters) solved in **21.5 ms** (34 bars vs theoretical lower bound 33; waste ratio **4.95%**).

### 4. What-If Multi-Scenario Simulation Engine & Data Isolation Protocol
- **Module:** `libraries/madar_opt/core/scenario_engine.ring`, `io/decision_reporter.ring`
- **Data Directory Isolation:** Inputs strictly in `libraries/madar_opt/data/inputs/`; outputs strictly in `libraries/madar_opt/data/outputs/`.
- **Scenario Simulation:** Evaluates competing supply/procurement scenarios in parallel, identifying **Recommended Winner** (Pareto-optimal), **Cheapest Option**, and **Greenest Option**, exporting `scenario_comparison.csv` and `executive_decision_brief.json`.
- **Benchmark Performance:** 4 enterprise scenarios (106 parts, 193.9 meters) in **20.21 ms**; Regression Suite: **7/7 Passed**.

### 5. Generalized Mathematical Modeler & Algebraic Optimization Engine
- **Module:** `libraries/madar_opt/modeler/`
- **Algebraic Modeler (`OptModel`, `OptVariable`, `OptConstraint`):** Continuous (`OPT_CONTINUOUS`), integer (`OPT_INTEGER`), and binary (`OPT_BINARY`) variables compiled into `RingTensor` matrices ($A x \le b$, $A x \ge b$, $A x == b$).
- **Solvers:** `OptSimplexSolver` (Two-Phase Simplex) and `OptBranchBoundSolver` (MILP Branch-and-Bound).
- **Verification (`tests/test_modeler.ring`, 4/4 Passed):**
  1. Dantzig Product Mix LP: $x_1^* = 2.0, x_2^* = 6.0, Z^* = 36.0$ (**665 us**).
  2. Two-Phase Diet LP: $x_1^* = 3.0, x_2^* = 1.0, Z^* = 9.0$ (**422 us**).
  3. Discrete Knapsack MILP: $x_1^* = 2, x_2^* = 1, Z^* = 16.0$ (**4.6 ms**).
  4. Capital Budgeting Binary 0/1: $P_1 = 1, P_2 = 0, P_3 = 1, Z^* = 35.0$ (**1.01 ms**).

### 6. 2D Rectangular Cutting Stock & Generalized MILP Nesting
- **Modules:** `cutting_stock_2d.ring` (`toPatternMILP()`), `heuristic_2d_solver.ring` (BSSF guillotine with 90° rotation), `plan_exporter.ring`, `cli.ring` (`--2d` workflow).
- **Optimization Insight:** Integer objective ceiling pruning rule `ceil(nNodeObj - 0.0001) >= nBestObj` reduced Branch-and-Bound exploration from 500 nodes (25s) to 5 nodes (**11.49 ms**).
- **Verification (`tests/test_cutting_2d.ring`):** **4/4 Passed** (Total `MadarOpt` suite: **15/15 Passed**).

### 7. Supply Chain & Transportation Logistics Network (`TransportationNetwork`)
- **Modules:** `problems/transportation.ring` (`toLPModel()`, `solve()`), `io/data_loader.ring` (`loadTransportJSON()`), `io/plan_exporter.ring` (`exportTransportCSV()`, `exportTransportJSON()`), `cli.ring` (`--transport` / `-t` and `--network <file>`).
- **Simplex Degenerate Artificial Basis Fix:** Added Phase 1 post-optimality cleanup in `OptSimplexSolver` to pivot any remaining 0-valued (degenerate) artificial variables out of the basis before Phase 2, preventing Phase 2 pivots from re-activating artificial variables on equality/greater-than constraints.
- **Verification (`tests/test_transport.ring`):** **4/4 Passed** (Balanced 3x4 optimal cost \$2850, capacitated unbalanced network \$490, JSON I/O round-trip, and infeasible supply guard). Total `MadarOpt` suite: **19/19 Passed**.

### 8. Tensorized Simplex Acceleration (`RingTensor`) & Production Scheduling (`ProductionScheduler`)
- **Vectorized Simplex Pivoting (`modeler/simplex_solver.ring`):**
  - Replaced nested Ring list row-elimination in `OptSimplexSolver` with in-core `RingTensor` storage (`tTableau`) and rank-1 GEMM outer-product pivoting (`pivotTensor`: `tensor_slice` + `tensor_scale` + `tensor_matmul` + `tensor_sub`), updating the entire tableau in C/AVX2 SIMD.
  - Added exact objective recomputation in `OptBranchBoundSolver` after integer variable rounding to prevent Float32 drift.
- **Production & Workforce Scheduling MILP (`problems/scheduling.ring`):**
  - Time-indexed binary MILP (`x_{j,t} in {0, 1}`) minimizing weighted completion time subject to single-assignment, per-slot machine/workforce capacity, deadlines, and job precedence (`depends_on`) constraints.
  - Integrated JSON ingestion (`loadScheduleJSON()`), Gantt CSV/JSON export (`exportScheduleCSV()`, `exportScheduleJSON()`), and CLI `--schedule` / `--jobs` workflow.
- **Verification (`tests/test_schedule.ring`):** **4/4 Passed** (Smith's rule optimality, multi-machine parallelization + precedence, JSON I/O round-trip with 7/8 makespan in 15.44 ms, and deadline infeasibility guard). Total `MadarOpt` suite: **23/23 Passed**.

### 9. MadarOpt Studio - Native Desktop GUI (`RingLibUI`)
- **Module:** `libraries/madar_opt/ui/madar_opt_studio.ring` (zero Node.js, native Windows GUI via `RingLibUI 1.0.8`).
- **4 Interactive Tabs:**
  1. `2D Nesting Visualizer`: `uiArea` vector canvas rendering sheet bounds, color-coded nested rectangles, dimensions, rotation flags (`[R]`), and multi-sheet pagination.
  2. `Production Gantt (MILP)`: `uiArea` vector Gantt chart showing job timelines across discrete slots alongside tabular breakdown.
  3. `Supply Chain & Logistics`: Network JSON browser, Tensor-Simplex solver trigger, and dispatch/utilization report.
  4. `1D Cutting & What-If`: Multi-scenario comparative evaluation (`BFD`, `FFD`, `GA`) with automated CSV/JSON export.

### 10. MadarOpt Enterprise REST API Server (`httplib.ring`)
- **Module:** `libraries/madar_opt/api/server.ring` (multi-threaded C++ `cpp-httplib` HTTP/JSON microservice, default port `8080` or `--port <n>`).
- **Verified Endpoints (6/6 HTTP/JSON Tests Passed):**
  - `GET /api/health`
  - `POST /api/optimize/cutting-1d`
  - `POST /api/optimize/cutting-2d`
  - `POST /api/optimize/transport`
  - `POST /api/optimize/schedule`
  - `POST /api/optimize/model` (Generalized LP/MILP JSON solver)
- **Zero-Node Web Dashboard (`libraries/madar_opt/api/dashboard.html`):**
  - Served at `GET /` with pure HTML/CSS/SVG (zero Node.js), rendering live interactive SVG 2D Nesting sheets, SVG Production Gantt charts, Supply Chain dispatch tables, and Generalized LP/MILP solver output.
- **AI-to-Opt Decision Bridge (`libraries/madar_opt/ai/opt_ai_bridge.ring`):**
  - Registers `opt_cutting_1d`, `opt_cutting_2d`, `opt_transport`, and `opt_schedule` as native Function-Calling tools on `madar_ai`'s `AIAgent`.
  - **Verification (`tests/test_ai_bridge.ring`):** **4/4 Passed** (Total `MadarOpt` suite: **27/27 Passed** + **6/6 API Endpoints** + **Dashboard HTTP 200**).

### 11. MadarPlot - Interactive Scientific Plotting Library (`libraries/madar_plot/`)
- **Architecture:** Built atop `HTMLLib` (`HTMLWriter`) and `RingTensor`:
  - `core/scale_engine.ring`: Heckbert's Nice Numbers tick generator, histogram binning, and direct `RingTensor` extraction (`istensor` -> `tensor_to_list`, `toMatrix2D` for 2D matrices).
  - `core/axes.ring`: `MadarAxes` supporting `plot` (solid/dashed), `scatter`, `bar`, `hist`, `heatmap` (Viridis/Plasma colormaps), `surface3d`, and `scatter3d`.
  - `core/figure.ring`: `MadarFigure` with `subplot(r, c, idx)` grid, interactive SVG backend (zoom, pan, crosshair, legend toggle, SVG/PNG export), and `HTMLLib` `Three.js` + `OrbitControls` WebGL 3D rendering.
  - `core/live_server.ring`: `HTTPLib`-backed `plt_serve(port)` / `oFig.serve(port)` live browser preview server.
  - `madar_plot.ring`: PyPlot-style procedural API (`plt_figure`, `plt_subplot`, `plt_plot`, `plt_scatter`, `plt_bar`, `plt_hist`, `plt_heatmap`, `plt_surface3d`, `plt_scatter3d`, `plt_savefig`, `plt_show`, `plt_serve`).
  - `examples/madaropt_visual_report.ring`: Combines `MadarOpt` (`RingTensor` distance matrix + What-If scenarios) with `MadarPlot`.
- **Verification (`tests/test_madar_plot.ring`):** **6/6 Passed** + Live `HTTPLib` Server **HTTP 200**.

### 12. MadarAgent Web Studio (`examples/MadarAgent/` + `MadarOpt` Integration)
- **Tool Bridge (`examples/MadarAgent/tools/opt_tools.ring` + `app.ring`):**
  - Wrapped `opt_cutting_1d`, `opt_cutting_2d`, `opt_transport`, and `opt_schedule` as `AgentTool` subclasses registered in `AgentApp.setupTools()`.
- **Modern Glassmorphism UI (`examples/MadarAgent/web/agent_ui.ring` via `HTMLLib`):**
  - RTL/LTR toggleable chat workspace with sidebar status, registered tool badges, quick DIOS presets, and inline SVG visualizations (2D Nesting sheets, Gantt charts, Transport dispatch tables).
- **HTTP/JSON Server (`examples/MadarAgent/web/agent_server.ring` via `httplib.ring`):**
  - Exposes `GET /`, `GET /api/status`, and `POST /api/chat` (verified 5/5 live HTTP checks: UI `200`, `opt_cutting_2d`, `opt_schedule`, `opt_transport`).

### 13. MadarAegis - Autonomous Hacker-Minded Cyber Guardian (`examples/MadarAegis/`)
- **Architecture:** Standalone 6-module (`[M1]`..`[M6]`) cyber defense engine running 95% in deterministic Ring (`< 15 ms`) with optional `QwenModel` (`madar-carrier-v3-0.5b`, CPU `setGPU(0)`, `temp=0.0`, compact ChatML prompts) and `BgeModel` + `MadarVectorDB` (`load "madar_ai.ring"` + `load "rag.ring"`, constructor `MadarVectorDB(1024, cDbPath)`, `addDocument(cText, oVec)`, `query(oVec, nTopK, fMinScore)`, immediate `saveDB(cDbPath)` writing `.vec/.idx/.meta`).
- **Ring Semantics Note:** Ring passes objects/lists by value unless wrapped in `ref(...)`; shared cross-module references (`SysadminCopilot`, `ShadowSessionRouter`, `AegisPersistence.loadState`) must use `ref(...)`. Also `simplejson.ring`'s `json_decode()` represents JSON `true` as `"__JSON_TRUE__"`.
- **Operational Server (`aegis_server.ring`):** `RingHTTPLib` Reverse Proxy + `/_aegis/*` 6-View War-Room Cockpit, Attack Lab (`/_aegis/simulate`), Proactive Red-Team & Hypothesis Lab (`/_aegis/audit` + `unattacked_hypothesis` + `vaccinateFromAudit`), Evolutionary Fuzz (`/_aegis/fuzz`), Scan Target IP (`/_aegis/scan`), & Telemetry Ingestor (`/_aegis/ingest`) on default port `8095` gated by `MADAR_AEGIS_SECRET` / `data/.aegis_secret`, bounded `AdaptiveTarpit` (`<= 1500ms`), XSS-safe `textContent` DOM updates, and atomic `.tmp` JSON state writes (`data/aegis_state.json`).
- **Phase B Radar & Deception:** `[M3]` Cross-Identity `ActorFingerprint` linking across rotated `X-Session-Id`s, Semantic OOD detection (`OOD_SEMANTIC_DRIFT` via `BgeModel` / 32-dim fallback), 16-step Multi-Turn Crescendo (`CRESCENDO_DETECTED`), `[M5]` context-aware Shadow Honeypot decoys (`ENV_SECRET`, `IAM_KEY`, `AGENT_TOKEN`, `DB_TOKEN`), and fast-path trace hygiene (`raw_output`/`think_text`/`tokens_per_sec` reset).
- **Phase C Governance & Contracts:** `[M1]` Intent-Capability Contracts (`setIntentContract` / `checkIntentViolations` -> `INTENT_VIOLATION`), `[M5]` Gate Authenticity Audit (`verifyGatesAuthenticity` -> `DECORATIVE_GATE_WARNING`), `[M6]` Memory & Hard-Negative Manager (`/_aegis/memory*`, `listEpisodes`/`promoteToHardNegative`/`deleteEpisode`), and Cross-Session Campaign Story Viewer (`getCampaignStories()`, `campaigns`/`ACT_*` Copilot Q&A).
- **Proof-Based Purple-Team Attacker (`core/m5_prober.ring` + `playbooks/`):** `ScopeGuard`, `ActiveSurfaceCrawler` (HTML + `<script src="*.js">` SPA API route extraction + `[M3]` observed endpoint merging, skipping static assets), `PlaybookRegistry` (6 JSON playbooks), `LessonsStore` (`data/aegis_lessons.json`), deterministic Proof Oracles (Unauthenticated Sensitive API Exposure -> `Auth_Middleware_Gate`, safe GET API probes, SSRF Callback Nonce, Dual-Account IDOR, Reflected XSS, Path Traversal, Timing SQLi, Prompt Injection), `Before vs After` Shield Verification (`POST /_aegis/purple`, `GET /_aegis/callback/:nonce`), and **SARIF v2.1.0** export (`data/aegis_purple_report.sarif`).
- **Simple Guardian Mode & Dynamic Config:** Default 3-tab UI (`Protection`, `Activity & Threats`, `Assistant`) with plain-language risk translator (`translateRiskPlain`), dynamic `POST /_aegis/config` upstream switching without restart, and `--dev` / **Developer Mode** toggle for all 6 engineering tabs.
- **Verification (`examples/MadarAegis/tests/run_all_tests.ring`):** **9/9 Suites Passed (98/98 assertions)**; wired into `.github/workflows/sanitizers.yml`.
- **Authorized Target Assessment Engine (`core/m5_prober.ring`, `core/m5_browser.ring`, `playbooks/`):** `ScopeGuard` policy (`IP`, `CIDR`, `*.domain`, `!exclude`, `169.254.169.254` hard deny, `authorized` + `authorization_note` gate, `data/aegis_scan_audit.log`), `libcurl.ring` `https://` transport, `HeadlessBrowserOracle` (`DOM XSS`), 11 modular playbooks, `POST /_aegis/assess`, and multi-format reports (`report.html` via `HTMLLib`, `report.md`, `report.sarif`, `report.json` under `data/reports/`).
- **Verification (`examples/MadarAegis/tests/run_all_tests.ring`):** **9/9 Suites Passed (103/103 assertions)**; wired into `.github/workflows/sanitizers.yml`.

