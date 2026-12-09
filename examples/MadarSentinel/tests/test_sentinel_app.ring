/*
* Test Suite: tests/test_sentinel_app.ring
* Description: End-to-end verification of SentinelApp (Tier 0 -> Tier 1 -> Tarpit).
*/

load "..\core\sanitizer.ring"
load "..\core\security_extractor.ring"
load "..\core\behavioral_dataframe.ring"
load "..\core\threat_radar.ring"
load "..\core\tarpit_engine.ring"

func main() {
    nPassed = 0
    nTotal  = 3

    ? "=== MadarSentinel Phase 2 End-to-End Verification ==="

    oSan  = new SentinelSanitizer()
    oExt  = new SecurityExtractor()
    oBeh  = new BehavioralAnalyzer()
    oRad  = new ThreatRadar()
    oTrap = new TarpitEngine()

    # 1. SSRF Block at Tier 0
    aExt = oExt.inspect("/proxy?url=http://169.254.169.254/latest/meta-data/", "", "")
    if aExt[1] = true and aExt[3] = "BLOCK" {
        ? "[PASS] 1. Tier 0 blocked SSRF cloud metadata probe."
        nPassed++
    else
        ? "[FAIL] 1. Tier 0 missed SSRF probe."
    }

    # 2. Tarpit Trap Generation
    aTrap = oTrap.generateTrap("API_RECON_INJECTION", "/api/v2/users/export")
    if aTrap[1] = 200 and substr(aTrap[3], "pending_audit") > 0 {
        ? "[PASS] 2. TarpitEngine generated synthetic honeypot JSON."
        nPassed++
    else
        ? "[FAIL] 2. TarpitEngine failed."
    }

    # 3. Safe JSON Escaping
    cEsc = oSan.safeToJSON('{"test":"quote"}')
    if substr(cEsc, '\"') > 0 {
        ? "[PASS] 3. SentinelSanitizer.safeToJSON escaped quotes."
        nPassed++
    else
        ? "[FAIL] 3. safeToJSON failed."
    }

    ? f"=== Result: {nPassed}/{nTotal} Passed ==="
}

