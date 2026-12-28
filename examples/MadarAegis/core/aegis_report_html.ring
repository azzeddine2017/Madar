/*
* Module: core/aegis_report_html.ring
* Description: Client-Ready Executive HTML5 Report Generator for MadarAegis.
*              Offline-ready (zero external CDN), inline SVG severity chart,
*              collapsible finding cards, redacted PoCs, SHA-256 integrity
*              digest footer, @media print PDF styling, and strict HTML escaping.
*              No func main() allowed in core library modules.
*/

load "stdlibcore.ring"
load "openssllib.ring"

class AegisExecutiveReport {

    func init() {}

    func escapeHtml(cText) {
        cOut = "" + cText
        cOut = substr(cOut, "&", "&amp;")
        cOut = substr(cOut, "<", "&lt;")
        cOut = substr(cOut, ">", "&gt;")
        cOut = substr(cOut, '"', "&quot;")
        cOut = substr(cOut, "'", "&#39;")
        return cOut
    }

    func computeDigest(cCanonicalJson) {
        cPayload = "" + cCanonicalJson
        try {
            cHash = sha256(cPayload)
            if isstring(cHash) and len(cHash) = 64 {
                return [:is_sha256 = true, :value = lower(cHash)]
            }
        catch
        }

        cTmp = "tmp_aegis_hash_" + floor(clock()) + ".json"
        write(cTmp, cPayload)
        cHex = ""
        try {
            if iswindows() {
                cOutFile = cTmp + ".sha"
                system('certutil -hashfile "' + cTmp + '" SHA256 > "' + cOutFile + '" 2>nul')
                if fexists(cOutFile) {
                    aLines = str2list(substr(read(cOutFile), char(13), ""))
                    remove(cOutFile)
                    for cLn in aLines {
                        cClean = lower(trim(substr(cLn, " ", "")))
                        if len(cClean) = 64 and isHex64(cClean) {
                            cHex = cClean
                            exit
                        }
                    }
                }
            else
                cOutFile = cTmp + ".sha"
                system('sha256sum "' + cTmp + '" > "' + cOutFile + '" 2>/dev/null')
                if fexists(cOutFile) {
                    cRaw = trim(read(cOutFile))
                    remove(cOutFile)
                    if len(cRaw) >= 64 {
                        cCand = lower(left(cRaw, 64))
                        if isHex64(cCand) { cHex = cCand }
                    }
                }
            }
        catch
        }
        if fexists(cTmp) { remove(cTmp) }
        if len(cHex) = 64 {
            return [:is_sha256 = true, :value = cHex]
        }
        return [:is_sha256 = false, :value = "checksum-" + len(cPayload)]
    }

    func isHex64(cStr) {
        if len(cStr) != 64 { return false }
        for i = 1 to 64 {
            cCh = cStr[i]
            if not ((cCh >= "0" and cCh <= "9") or (cCh >= "a" and cCh <= "f")) {
                return false
            }
        }
        return true
    }

    func formatAiSummaryHtml(cRawSummary) {
        cTxt = trim("" + cRawSummary)
        if len(cTxt) = 0 { return "" }
        cTxt = substr(cTxt, char(13), "")
        aLines = split(cTxt, nl)
        cOut = ""
        for cLine in aLines {
            cL = trim(cLine)
            if len(cL) = 0 { continue }
            while len(cL) > 0 and left(cL, 1) = "#" {
                cL = trim(substr(cL, 2))
            }
            cL = substr(cL, "**", "")
            cL = escapeHtml(cL)
            cOut += '<p style="margin:0 0 8px 0;">' + cL + '</p>'
        }
        return cOut
    }

    func computeSecurityGrade(nCrit, nHigh, nMed, nLow, nUnshielded) {
        if nCrit > 0 and nUnshielded > 0 { return "F" }
        if nCrit > 0 or nHigh >= 3 { return "D" }
        if nHigh > 0 { return "C" }
        if nMed > 0 or nLow > 0 { return "B" }
        return "A"
    }

    func generateHTML(aFindings, oMeta, cCanonicalJson = "") {
        nCrit = 0  nHigh = 0  nMed = 0  nLow = 0  nShielded = 0
        for oF in aFindings {
            cSev = upper("" + oF[:severity])
            if cSev = "CRITICAL" { nCrit++
            elseif cSev = "HIGH" nHigh++
            elseif cSev = "MEDIUM" nMed++
            else nLow++ }
            if substr("" + oF[:shield_status], "SHIELDED") > 0 { nShielded++ }
        }
        nTotal      = len(aFindings)
        nUnshielded = nTotal - nShielded
        cGrade      = computeSecurityGrade(nCrit, nHigh, nMed, nLow, nUnshielded)
        cTarget     = escapeHtml(getMeta(oMeta, "target", "127.0.0.1"))
        cProfile    = escapeHtml(getMeta(oMeta, "profile", "standard"))
        cAuthNote   = escapeHtml(getMeta(oMeta, "auth_note", "Authorized local/staging assessment"))
        cScopeSnap  = escapeHtml(getMeta(oMeta, "scope", "127.0.0.1, localhost"))
        cAiTier     = escapeHtml(getMeta(oMeta, "ai_provider", "DETERMINISTIC"))
        cAiRounds   = escapeHtml(getMeta(oMeta, "ai_rounds", "0"))
        cAiSummaryH = formatAiSummaryHtml(getMeta(oMeta, "ai_summary", ""))
        cCrawled    = escapeHtml(getMeta(oMeta, "crawled_endpoints", "0"))
        oDigInfo    = computeDigest(cCanonicalJson)
        cDigest     = escapeHtml(oDigInfo[:value])
        cDigLabel   = "Integrity Checksum (Fallback)"
        if oDigInfo[:is_sha256] { cDigLabel = "Canonical Report SHA-256" }

        cSvgChart = buildInlineSvgChart(nCrit, nHigh, nMed, nLow)

        cHtml = '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">' +
                '<meta name="viewport" content="width=device-width,initial-scale=1">' +
                '<title>MadarAegis Executive Security Report</title><style>' +
                'body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;background:#f1f5f9;color:#0f172a;margin:0;padding:24px;line-height:1.55;}' +
                '.wrap{max-width:1040px;margin:0 auto;}' +
                '.hero{background:#0b1220;color:#f8fafc;border-radius:14px;padding:28px 32px;display:flex;justify-content:space-between;align-items:center;gap:20px;margin-bottom:20px;}' +
                '.hero h1{margin:0 0 6px 0;font-size:24px;letter-spacing:-0.3px;}.hero .sub{color:#94a3b8;font-size:13px;}' +
                '.grade{width:74px;height:74px;border-radius:16px;background:#1e293b;border:2px solid #38bdf8;display:flex;flex-direction:column;align-items:center;justify-content:center;flex-shrink:0;}' +
                '.grade .gval{font-size:32px;font-weight:800;color:#38bdf8;line-height:1;}.grade .glbl{font-size:10px;text-transform:uppercase;color:#94a3b8;}' +
                '.kpis{display:grid;grid-template-columns:repeat(5,1fr);gap:12px;margin-bottom:20px;}' +
                '.kpi{background:#fff;border:1px solid #e2e8f0;border-radius:12px;padding:14px 16px;}' +
                '.kpi .lbl{font-size:11px;text-transform:uppercase;color:#64748b;font-weight:600;}.kpi .val{font-size:24px;font-weight:800;margin-top:4px;color:#0f172a;}' +
                '.card{background:#fff;border:1px solid #e2e8f0;border-radius:12px;padding:20px 24px;margin-bottom:18px;}' +
                '.card h2{margin:0 0 12px 0;font-size:15px;text-transform:uppercase;letter-spacing:0.6px;color:#1e293b;}' +
                'details.finding{border:1px solid #cbd5e1;border-radius:10px;margin-bottom:12px;background:#fff;overflow:hidden;break-inside:avoid;}' +
                'details.finding summary{padding:14px 18px;cursor:pointer;font-weight:600;display:flex;align-items:center;gap:10px;background:#f8fafc;}' +
                '.fbody{padding:16px 18px;border-top:1px solid #e2e8f0;font-size:13px;}' +
                '.pill{display:inline-block;padding:3px 9px;border-radius:999px;font-size:11px;font-weight:700;text-transform:uppercase;}' +
                '.sev-CRITICAL{background:#fee2e2;color:#b91c1c;}.sev-HIGH{background:#ffedd5;color:#c2410c;}.sev-MEDIUM{background:#fef3c7;color:#b45309;}.sev-LOW{background:#e0f2fe;color:#0369a1;}' +
                '.st-ok{background:#dcfce7;color:#15803d;}.st-warn{background:#fef3c7;color:#b45309;}.mitre-wrap{display:inline-flex;flex-wrap:wrap;gap:6px;vertical-align:middle;}.mitre{background:#f1f5f9;color:#334155;border:1px solid #cbd5e1;margin-right:6px;}' +
                'pre{background:#0f172a;color:#e2e8f0;padding:12px 14px;border-radius:8px;overflow-x:auto;font-size:12px;white-space:pre-wrap;word-break:break-word;}' +
                '.footer{font-size:12px;color:#64748b;text-align:center;margin-top:24px;padding-top:14px;border-top:1px solid #cbd5e1;}' +
                '@media print{body{background:#fff;padding:0;}.hero{-webkit-print-color-adjust:exact;print-color-adjust:exact;}details.finding{break-inside:avoid;}}' +
                '</style></head><body><div class="wrap">' +
                '<div class="hero"><div><h1>MadarAegis Executive Security Report</h1>' +
                f'<div class="sub">Target: <b>{cTarget}</b> | Profile: <b>{cProfile}</b> | Authorization: {cAuthNote}</div></div>' +
                f'<div class="grade"><div class="gval">{cGrade}</div><div class="glbl">Grade</div></div></div>' +
                '<div class="kpis">' +
                f'<div class="kpi"><div class="lbl">Endpoints Crawled</div><div class="val">{cCrawled}</div></div>' +
                f'<div class="kpi"><div class="lbl">Proven Issues</div><div class="val">{nTotal}</div></div>' +
                f'<div class="kpi"><div class="lbl">Shielded</div><div class="val" style="color:#15803d">{nShielded}</div></div>' +
                f'<div class="kpi"><div class="lbl">Unshielded</div><div class="val" style="color:#b91c1c">{nUnshielded}</div></div>' +
                f'<div class="kpi"><div class="lbl">Crit / High / Med</div><div class="val">{nCrit} / {nHigh} / {nMed}</div></div></div>' +
                '<div class="card"><h2>Severity Distribution</h2>' + cSvgChart + '</div>'

        if len(cAiSummaryH) > 0 {
            cHtml += '<div class="card"><h2>AI Executive Summary &amp; Chaining Analysis <span class="pill st-ok">Privacy-Masked</span></h2>' +
                     f'<p style="margin:0 0 8px 0;font-size:12px;color:#64748b;">Provider: <b>{cAiTier}</b> | Rounds: <b>{cAiRounds}</b></p>' +
                     cAiSummaryH + '</div>'
        }

        cHtml += '<div class="card"><h2>Verified Findings (Proof-Based)</h2>'
        if nTotal = 0 {
            cHtml += '<p style="color:#15803d;font-weight:600;">No proven vulnerabilities were detected within the authorized scope.</p>'
        else
            for i = 1 to nTotal {
                oF = aFindings[i]
                cSev   = escapeHtml(upper("" + oF[:severity]))
                cPb    = escapeHtml("" + oF[:playbook])
                cEp    = escapeHtml("" + oF[:endpoint])
                cEv    = escapeHtml("" + oF[:evidence])
                cPoc   = escapeHtml("" + oF[:poc])
                cGate  = escapeHtml("" + oF[:recommended_gate])
                cSh    = escapeHtml("" + oF[:shield_status])
                cShCls = "st-warn"
                if substr(cSh, "SHIELDED") > 0 { cShCls = "st-ok" }
                cPatch = escapeHtml(getRemediationPatch(oF[:playbook], oF[:recommended_gate], oF[:endpoint]))

                cMitreHtml = ""
                if islist(oF[:mitre_refs]) {
                    for cM in oF[:mitre_refs] {
                        cMitreHtml += '<span class="pill mitre">' + escapeHtml("" + cM) + '</span>'
                    }
                }

                cHtml += '<details class="finding" open><summary>' +
                         f'<span class="pill sev-{cSev}">{cSev}</span>' +
                         f'<span>{cPb} — <code>{cEp}</code></span>' +
                         f'<span class="pill {cShCls}" style="margin-left:auto;">{cSh}</span></summary>' +
                         '<div class="fbody">' +
                         f'<p><b>Evidence:</b> {cEv}</p>' +
                         f'<p><b>MITRE ATT&amp;CK / ATLAS:</b> <span class="mitre-wrap">{cMitreHtml}</span></p>' +
                         f'<p><b>Reproducible PoC (Redacted):</b></p><pre>{cPoc}</pre>' +
                         f'<p><b>Recommended Remediation ({cGate}):</b></p><pre>{cPatch}</pre>' +
                         '</div></details>'
            }
        }
        cHtml += '</div>' +
                 f'<div class="footer">Scope: {cScopeSnap} | Authorization: {cAuthNote}<br>{cDigLabel}: <code>{cDigest}</code></div>' +
                 '</div></body></html>'
        return cHtml
    }

    private

    func buildInlineSvgChart(nCrit, nHigh, nMed, nLow) {
        nMax = nCrit
        if nHigh > nMax { nMax = nHigh }
        if nMed > nMax { nMax = nMed }
        if nLow > nMax { nMax = nLow }
        if nMax < 1 { nMax = 1 }

        nWC = floor((nCrit * 360.0) / nMax)
        nWH = floor((nHigh * 360.0) / nMax)
        nWM = floor((nMed * 360.0) / nMax)
        nWL = floor((nLow * 360.0) / nMax)

        return '<svg width="100%" height="120" viewBox="0 0 560 120" xmlns="http://www.w3.org/2000/svg">' +
               f'<text x="10" y="24" font-size="12" fill="#334155">Critical ({nCrit})</text><rect x="130" y="12" width="{nWC}" height="16" rx="4" fill="#dc2626"/>' +
               f'<text x="10" y="52" font-size="12" fill="#334155">High ({nHigh})</text><rect x="130" y="40" width="{nWH}" height="16" rx="4" fill="#ea580c"/>' +
               f'<text x="10" y="80" font-size="12" fill="#334155">Medium ({nMed})</text><rect x="130" y="68" width="{nWM}" height="16" rx="4" fill="#d97706"/>' +
               f'<text x="10" y="108" font-size="12" fill="#334155">Low ({nLow})</text><rect x="130" y="96" width="{nWL}" height="16" rx="4" fill="#0284c7"/>' +
               '</svg>'
    }

    func getRemediationPatch(cPlaybook, cGate, cEndpoint = "/api/resource") {
        cPb = lower(trim("" + cPlaybook))
        cEp = trim("" + cEndpoint)
        if len(cEp) = 0 { cEp = "/api/resource" }
        if cPb = "unauth_sensitive_api" or cPb = "idor" {
            return "// Express / Node.js example:" + nl +
                   f"app.use('{cEp}', requireAuth, verifyOwnership);" + nl +
                   "// Ring / MadarAegis:" + nl +
                   f"// Enable Auth_Middleware_Gate on {cEp}."
        }
        if cPb = "xss_reflect" or cPb = "dom_xss" {
            return "// Encode untrusted output & enforce strict CSP on " + cEp + ":" + nl +
                   "res.setHeader('Content-Security-Policy', " + '"' + "default-src 'self'; script-src 'self'" + '"' + ");"
        }
        if cPb = "sqli_timing" {
            return "// Use parameterized queries instead of string concatenation on " + cEp + ":" + nl +
                   "db.prepare('SELECT * FROM items WHERE name = ?').all(req.query.q);"
        }
        if cPb = "cors_misconfig" {
            return "// Allowlist explicit trusted origins on " + cEp + ":" + nl +
                   "if (ALLOWED_ORIGINS.includes(req.headers.origin)) res.setHeader('Access-Control-Allow-Origin', req.headers.origin);"
        }
        if cPb = "cookies_headers" {
            return "// Enforce security headers on " + cEp + ":" + nl +
                   "res.setHeader('X-Content-Type-Options', 'nosniff');" + nl +
                   "res.setHeader('X-Frame-Options', 'DENY');" + nl +
                   "res.setHeader('Content-Security-Policy', " + '"' + "default-src 'self'" + '"' + ");"
        }
        return "// Enforce " + cGate + " on " + cEp + " and validate all untrusted inputs."
    }

    func getMeta(oMap, cKey, cDef) {
        if not islist(oMap) { return cDef }
        for item in oMap {
            if islist(item) and len(item) >= 2 and lower("" + item[1]) = lower(cKey) {
                return "" + item[2]
            }
        }
        return cDef
    }
}
