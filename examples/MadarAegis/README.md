# MadarAegis — Autonomous Hacker-Minded Cyber Guardian

`MadarAegis` is a standalone, production-ready autonomous cyber defense system built inside `examples/MadarAegis/` on the **Madar** runtime (AI-Native Ring 1.27).

## Architecture (Compute Stratification)
- **95% Deterministic Ring (< 15ms):** `[M1]` Trust-Boundary Graph & Auto-Discovery, `[M2]` 8 Mechanical Attack Primitives & Parser-Differential Normalizer, `[M3]` EWMA Behavioral Radar & LiveAttackGraph, `[M5]` Canary Deception & Shadow Digital Twin, `[M6]` 3-Tier Governed Sysadmin Copilot & Gate Closure.
- **Scoped Cognitive Reasoning:** `[M4]` HackerBrain supports `QwenModel` (`madar-carrier-v3-0.5b`, CPU threads, `temp=0.0`, compact `<=120`-token ChatML prompt) with a deterministic rule-based fallback for headless/CI execution.

## Project Layout
- [aegis_app.ring](aegis_app.ring) — Main orchestrator (`MadarAegisApp`)
- [aegis_cli.ring](aegis_cli.ring) — Interactive War-Room CLI (`--llm`, `/llm on`, `sim`)
- [aegis_server.ring](aegis_server.ring) — Hardened `RingHTTPLib` Reverse Proxy, Event Ingestor & War-Room SOC UI
- [core/m1_self_model.ring](core/m1_self_model.ring) — `[M1]` SystemSelfModel (BFS, Lethal Trifecta, Blast Radius, `RUNTIME_SHADOW`, `What-If`)
- [core/m1_autodiscover.ring](core/m1_autodiscover.ring) — `[M1]` TopologyAutoDiscover (`aegis_topology.json` + safe path discovery + runtime drift)
- [core/m2_primitives.ring](core/m2_primitives.ring) — `[M2]` AttackPrimitives & EpisodicMemory (`MadarVectorDB` + Hard Negatives)
- [core/m3_radar.ring](core/m3_radar.ring) — `[M3]` BehavioralRadar & LiveAttackGraph
- [core/m4_hacker_brain.ring](core/m4_hacker_brain.ring) — `[M4]` HackerBrain
- [core/m5_deception.ring](core/m5_deception.ring) — `[M5]` DeceptionEngine & ProactiveRedTeamer
- [core/m6_copilot.ring](core/m6_copilot.ring) — `[M6]` SysadminCopilot (3-Tier Governance, `apply gate`, Closed-Loop Learning)
- [core/aegis_persistence.ring](core/aegis_persistence.ring) — Atomic JSON + `MadarVectorDB` persistence (`data/aegis_state.json`)

## Quick Start (Live Reverse Proxy & War-Room)
```powershell
# 1. Start a local upstream service (example)
python -m http.server 3000 --bind 127.0.0.1

# 2. Start MadarAegis Guardian Server
set MADAR_AEGIS_SECRET=my-strong-secret
ring aegis_server.ring --port 8095 --upstream 127.0.0.1:3000

# 3. Open War-Room SOC in browser:
# http://127.0.0.1:8095/_aegis/soc?secret=my-strong-secret
```

## Security Controls (`aegis_server.ring`)
- Control endpoints (`/_aegis/soc`, `/_aegis/status`, `/_aegis/ingest`, `/_aegis/copilot`) are bound to `127.0.0.1` and require `MADAR_AEGIS_SECRET` (`X-Aegis-Secret` header or `?secret=`).
- All War-Room HTML outputs are HTML-escaped (`escapeHtml`) to prevent stored XSS.
- Persistent state (`data/aegis_state.json`) uses atomic `.tmp` write-and-rename semantics.

## Running Tests
```powershell
cd examples\MadarAegis\tests
ring run_all_tests.ring
```
