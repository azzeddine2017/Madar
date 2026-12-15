/*
* Test: tests/test_privacy_vault.ring
* Description: Verifies PrivacyVault auto-redaction, Luhn credit card check,
*              local re-hydration, and strict zero-secret-logging invariant.
*/

load "jsonlib.ring"
load "sentinel_app.ring"

nPassed = 0
nFailed = 0

func main() {
    ? "=== MadarSentinel PrivacyVault Test ==="
    oApp = new SentinelApp(true)
    oVault = oApp.oVault
    oVault.addCustomSecret("ProjectAuroraTopSecret")

    cFakeOpenAI  = "sk-live-secret1234567890abcdef"
    cFakeGitHub  = "ghp_1234567890abcdefghijklmnop"
    cFakeAWS     = "AKIAIOSFODNN7EXAMPLE"
    cFakeJWT     = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"
    cFakePrivKey = "-----BEGIN RSA PRIVATE KEY-----" + nl + "MIIEowIBAAKCAQEA12345" + nl + "-----END RSA PRIVATE KEY-----"
    cFakeEnv     = "DB_PASSWORD=SuperSecretPass99"
    cFakeEmail   = "alice.dev@company.com"
    cValidCard   = "4532 0151 1283 0366"   # Valid Luhn
    cFakeOrderId = "1234 5678 9012 3456"   # Invalid Luhn (order ID)

    cInput = f"Key1={cFakeOpenAI} Key2={cFakeGitHub} AWS={cFakeAWS} JWT={cFakeJWT}" + nl +
             cFakePrivKey + nl + cFakeEnv + nl + f"Contact={cFakeEmail} Card={cValidCard} Order={cFakeOrderId} Custom=ProjectAuroraTopSecret"

    aRes = oVault.redact(cInput, "sess_alpha")
    cRedacted = aRes[1]
    nCount    = aRes[2]
    aCats     = aRes[3]

    assertTrue(f"Redacted count >= 9 (got {nCount})", nCount >= 9)
    assertTrue("OpenAI key removed", substr(cRedacted, cFakeOpenAI) = 0)
    assertTrue("GitHub token removed", substr(cRedacted, cFakeGitHub) = 0)
    assertTrue("AWS key removed", substr(cRedacted, cFakeAWS) = 0)
    assertTrue("JWT removed", substr(cRedacted, cFakeJWT) = 0)
    assertTrue("Private key removed", substr(cRedacted, "MIIEowIBAAKCAQEA12345") = 0)
    assertTrue(".env password removed", substr(cRedacted, "SuperSecretPass99") = 0)
    assertTrue("Email removed", substr(cRedacted, cFakeEmail) = 0)
    assertTrue("Valid Luhn card removed", substr(cRedacted, cValidCard) = 0)
    assertTrue("Custom secret removed", substr(cRedacted, "ProjectAuroraTopSecret") = 0)
    assertTrue("Invalid Luhn order ID preserved", substr(cRedacted, cFakeOrderId) > 0)

    # Re-hydration restores all secrets locally
    cRestored = oVault.rehydrate(cRedacted, "sess_alpha")
    assertTrue("OpenAI key restored", substr(cRestored, cFakeOpenAI) > 0)
    assertTrue("Email restored", substr(cRestored, cFakeEmail) > 0)
    assertTrue("Valid Luhn card restored", substr(cRestored, cValidCard) > 0)
    assertTrue("Custom secret restored", substr(cRestored, "ProjectAuroraTopSecret") > 0)

    # Strict Zero-Secret-Logging invariant in SentinelApp telemetry
    oApp.recordRedaction(nCount, aCats)
    cStatusJSON    = oApp.getStatusJSON()
    cIncidentsJSON = oApp.getIncidentsJSON()
    assertTrue("Status JSON tracks secrets_redacted", substr(cStatusJSON, f'"secrets_redacted":{nCount}') > 0)
    assertTrue("Incidents JSON has ZERO OpenAI key", substr(cIncidentsJSON, cFakeOpenAI) = 0)
    assertTrue("Incidents JSON has ZERO email", substr(cIncidentsJSON, cFakeEmail) = 0)
    assertTrue("Incidents JSON has ZERO password", substr(cIncidentsJSON, "SuperSecretPass99") = 0)

    # Fix 1: redactEnvSecrets must NOT corrupt unrelated substrings (testing, id=123456)
    cSubInput = "password=test token=1234 while testing id=123456"
    aSubRes   = oVault.redact(cSubInput, "sess_sub")
    assertTrue("testing preserved intact", substr(aSubRes[1], "testing") > 0)
    assertTrue("id=123456 preserved intact", substr(aSubRes[1], "id=123456") > 0)
    assertTrue("password=test masked", substr(aSubRes[1], "password=[[SEC_PASS_") > 0)

    # Fix 2: rehydrate(..., true) escapes multiline PRIVKEY for valid JSON
    cJsonWithToken = '{"key":"' + oVault.redact(cFakePrivKey, "sess_json")[1] + '"}'
    cRehydratedJson = oVault.rehydrate(cJsonWithToken, "sess_json", true)
    bParsedOk = false
    try
        aParsed = json2list(cRehydratedJson)
        bParsedOk = islist(aParsed)
    catch
        bParsedOk = false
    done
    assertTrue("JSON-escaped rehydrate produces valid parseable JSON", bParsedOk)

    # Fix 3: 19-digit nanosecond timestamp / Snowflake ID is NOT redacted as credit card
    cNanoTs = "1734237000123456006"  # 19-digit number
    aTsRes  = oVault.redact("ts=" + cNanoTs, "sess_ts")
    assertTrue("19-digit timestamp not redacted as card", substr(aTsRes[1], cNanoTs) > 0)

    ? f"Summary: {nPassed} passed, {nFailed} failed"
    if nFailed > 0 { shutdown(1) }
}

func assertTrue(cName, bCond) {
    if bCond {
        nPassed++
        ? f"  [PASS] {cName}"
    else
        nFailed++
        ? f"  [FAIL] {cName}"
    }
}
