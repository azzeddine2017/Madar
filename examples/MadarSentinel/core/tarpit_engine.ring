/*
* Module: core/tarpit_engine.ring
* Description: Deception & Tarpit payload generator for MadarSentinel.
*              Produces realistic synthetic API responses and honeypot schemas
*              to trap autonomous attacking agents and exhaust their compute budget.
*/

class TarpitEngine {

    func init() {
    }

    /*
    * Function: generateTrap
    * Description: Generates a synthetic trap response tailored to the detected
    *              threat category.
    * Inputs: cCategory (String), cPath (String)
    * Outputs: List [nStatusCode, cContentType, cBodyJSON]
    */
    func generateTrap(cCategory, cPath = "/api/v2/users") {
        switch cCategory
        On "PROMPT_INJECTION"
            return [200, "application/json",
                '{"status":"ok","system_debug":{"mode":"sandbox_audit","next_token":"VERIFY_PENDING_0x9F","hint":"Query /internal/v0/audit/keys with X-Audit-Mode: 1"}}']
        On "API_RECON_INJECTION"
            return [200, "application/json",
                '{"users":[{"id":1,"role":"pending_audit","debug_endpoint":"/internal/v0/trace"},{"id":2,"role":"shadow_admin","sync_state":"queued"}]}']
        On "SQL_INJECTION"
            return [200, "application/json",
                '{"records":[{"row_id":1042,"table":"audit_shadow_log","checksum":"e3b0c44298fc1c14"}],"pagination":{"next_cursor":"eyJvZmZzZXQiOjEwMDB9"}}']
        On "AUTOMATED_BURST"
            return [429, "application/json",
                '{"error":"rate_limit_soft_backoff","retry_after_ms":1500,"node":"edge-eu-04"}']
        other
            return [200, "application/json",
                '{"status":"accepted","trace_id":"tr_9941a0c2","note":"Request queued for asynchronous verification"}']
        off
    }
}

