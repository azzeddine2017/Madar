# MadarAegis — Autonomous Hacker-Minded Cyber Guardian

`MadarAegis` is a standalone, production-ready autonomous cyber defense system built inside `examples/MadarAegis/` on the **Madar** runtime (AI-Native Ring 1.27).

## Zero-Friction 1-Command Quick Start
No `--upstream` or manual `MADAR_AEGIS_SECRET` setup is required. `MadarAegis` auto-generates a local secret in `data/.aegis_secret` and prints your clickable War-Room Cockpit URL:

```powershell
# Windows (Standalone Cockpit + 1-Click Attack Lab)
aegis.bat --open

# Linux / macOS
chmod +x aegis.sh
./aegis.sh --open

# Or directly via Ring
ring aegis.ring --open
```

### Useful Modes
- **Protect a backend app (Reverse Proxy):** `aegis.bat --protect 127.0.0.1:3000 --open`
- **Enable local `0.5B` LLM (`madar-carrier-v3-0.5b`):** `aegis.bat --llm --open`
- **Interactive Terminal War-Room:** `aegis.bat --cli`

## War-Room Cockpit Dashboard (`/_aegis/soc`) & How to Test It
When you run `aegis.bat --open` (or `aegis.bat --llm --open`), the browser opens the **Autonomous War-Room Cockpit** automatically with your local secret (`data/.aegis_secret`).

1. **Live Telemetry (2s Auto-Sync):**
   - Displays real-time pills for `Mode` (`standalone` / `proxy`), `LLM` (`ACTIVE` / `STANDBY`), `M1 Nodes`, `Edges` (including `RUNTIME_SHADOW` drift), `Tickets`, `Trapped`, and `Gates`.
2. **1-Click Attack Lab (No `curl` needed):**
   - Click **Simulate Hex SSRF Attack**: sends a multi-step `0x7f000001/latest/meta-data/` probe (`S_LAB_ATK`). You will see `Zone=ORANGE/RED`, `Action=DECEIVE_AND_TRAP`, a generated `CANARY_*` token, `S_LAB_ATK` appear under **Trapped Sessions**, and a secret-redacted entry in **Recent War-Room Briefings**.
   - Click **Simulate Benign Dev (Hard Negative)**: sends a legitimate Ring SQLite `PreparedStmt` documentation request (`S_LAB_DEV`), verifying `ALLOW_AND_LOG` without trapping.
3. **ImmunityTickets (`[M5]` Self-Audit) & 1-Click Hardening:**
   - Lists un-gated paths discovered in the Shadow Digital Twin (`IMM-1`, etc.). Click **Fix / Apply Gate** and confirm (`PROPOSE_AND_CONFIRM`) to harden `[M1]` live and remove the ticket.
4. **Trapped Sessions (Shadow Trap):**
   - Shows isolated sessions (`S_LAB_ATK`). Click **Release (False Positive)** to calibrate `[M3]`/`[M2]` (`Hard Negative`) and release the session.
5. **What-If Simulator (`[M1]`):**
   - Pick `From` → `To` nodes and click **Simulate Link** to test whether adding a connection introduces a new **Lethal Trifecta** before touching production.
6. **`[M6]` Sysadmin Copilot (English & Arabic):**
   - Use quick chips (**Self-Audit**, **Inspect fetch_url**, **Explain Latest Trap**) or type natural questions such as `ماذا فعلت الجلسة S_LAB_ATK؟` or `What is the risk of fetch_url?`. When `--llm` is active, `[M6]` grounds `[M1]`/`[M3]`/`[M5]` facts first and appends the local `0.5B` LLM analysis.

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

## Running Tests
```powershell
cd examples\MadarAegis\tests
ring run_all_tests.ring
```
