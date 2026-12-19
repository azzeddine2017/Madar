/*
* Entrypoint: aegis_server.ring
* Description: Hardened RingHTTPLib Reverse Proxy, Event Ingestor, Attack Lab,
*              and Flicker-Free War-Room Cockpit for MadarAegis.
*              Usage: ring aegis_server.ring [--port 8095] [--protect 127.0.0.1:3000] [--llm] [--open]
*/

load "httplib.ring"
load "simplejson.ring"
load "madar_ai.ring"
load "aegis_app.ring"
load "core/aegis_server_helpers.ring"

nPort           = 8095
cAegisSecret    = ""
cSecretSource   = ""
cUpstreamTarget = ""
cTopoPath       = "aegis_topology.json"
cStatePath      = "data/aegis_state.json"
cLlmPath        = ""
bWantLLM        = false
bOpenBrowser    = false
oApp            = NULL
oServer         = NULL

func main() {
    nArgs = len(sysargv)
    for i = 1 to nArgs {
        cArg = lower(trim(sysargv[i]))
        if cArg = "--port" and i < nArgs {
            nPort = 0 + sysargv[i + 1]
            if nPort <= 0 { nPort = 8095 }
        }
        if (cArg = "--upstream" or cArg = "--protect") and i < nArgs {
            cUpstreamTarget = trim(sysargv[i + 1])
            cUpstreamTarget = substr(cUpstreamTarget, "http://", "")
        }
        if cArg = "--topology" and i < nArgs {
            cTopoPath = trim(sysargv[i + 1])
        }
        if cArg = "--state" and i < nArgs {
            cStatePath = trim(sysargv[i + 1])
        }
        if cArg = "--llm" {
            bWantLLM = true
            cLlmPath = discoverCarrierModel()
        }
        if cArg = "--open" {
            bOpenBrowser = true
        }
    }

    oSecInfo      = resolveAegisSecret("data/.aegis_secret")
    cAegisSecret  = oSecInfo[:secret]
    cSecretSource = oSecInfo[:source]

    oApp = new MadarAegisApp(cLlmPath, cStatePath)
    if fexists(cTopoPath) {
        oApp.initFromEnvironment(cTopoPath, ".")
    else
        oApp.seedDefaultTopology()
        oApp.initFromEnvironment("", ".")
    }

    aTickets = oApp.oM5.runSelfAudit(oApp.oM1, oApp.oM2, oApp.oM4)

    oServer = new Server()
    oServer.route(:Get,  "/_aegis/soc",      :handleSocDashboard)
    oServer.route(:Get,  "/_aegis/status",   :handleStatus)
    oServer.route(:Post, "/_aegis/ingest",   :handleIngest)
    oServer.route(:Post, "/_aegis/copilot",  :handleCopilot)
    oServer.route(:Post, "/_aegis/simulate", :handleSimulate)
    oServer.route(:Get,  "/favicon.ico", func {
        oServer.response().setStatus(204)
        oServer.setContent("", "text/plain")
    })

    if len(cUpstreamTarget) > 0 {
        oServer.route(:Get,  "/",   :handleProxyGet)
        oServer.route(:Get,  "/.*", :handleProxyGet)
        oServer.route(:Post, "/.*", :handleProxyPost)
    else
        oServer.route(:Get, "/", :handleSocDashboard)
    }

    cSocUrl = f"http://127.0.0.1:{nPort}/_aegis/soc?secret={cAegisSecret}"
    ? "===================================================================="
    ? f"  MadarAegis Guardian Cockpit listening on http://127.0.0.1:{nPort}"
    ? f"  War-Room URL: {cSocUrl}"
    ? f"  Secret Source: {cSecretSource} (data/.aegis_secret)"
    cModeLabel = "Standalone Cockpit + Ingest"
    if len(cUpstreamTarget) > 0 { cModeLabel = "Reverse Proxy -> http://" + cUpstreamTarget }
    ? f"  Mode: {cModeLabel}"
    if bWantLLM and not oApp.oM4.bHasLLM {
        ? "  [NOTICE] --llm requested, but no madar-carrier-v3-0.5b GGUF found in ../../models/ (running deterministic fallback)."
    elseif oApp.oM4.bHasLLM
        ? f"  [LLM] Attached (CPU, temp=0.0): {cLlmPath}"
    }
    ? f"  M1 Nodes: {len(oApp.oM1.aNodes)} | ImmunityTickets: {len(aTickets)}"
    ? "===================================================================="

    if bOpenBrowser {
        openDefaultBrowser(cSocUrl)
    }

    oServer.listen("127.0.0.1", nPort)
}

func openDefaultBrowser(cUrl) {
    if iswindows() {
        try { system('start "" "' + cUrl + '"') catch }
    elseif ismacosx()
        try { system('open "' + cUrl + '" >/dev/null 2>&1 &') catch }
    else
        try { system('xdg-open "' + cUrl + '" >/dev/null 2>&1 &') catch }
    }
}

func verifyAegisSecret() {
    oReq = oServer.request()
    if oReq.has_header("X-Aegis-Secret") {
        if trim(oReq.get_header_value("X-Aegis-Secret")) = cAegisSecret {
            return true
        }
    }
    if oReq.has_header("Authorization") {
        if trim(oReq.get_header_value("Authorization")) = "Bearer " + cAegisSecret {
            return true
        }
    }
    if oReq.has_param("secret") {
        if trim(oReq.get_param_value("secret")) = cAegisSecret {
            return true
        }
    }
    oServer.response().setStatus(401)
    oServer.setContent('{"status":"error","message":"Unauthorized: valid X-Aegis-Secret, Bearer token, or ?secret= required"}', "application/json")
    return false
}

func handleSocDashboard() {
    if not verifyAegisSecret() { return }
    cHtml = buildWarRoomHTML()
    oServer.response().setStatus(200)
    oServer.setContent(cHtml, "text/html; charset=utf-8")
}

func handleStatus() {
    if not verifyAegisSecret() { return }
    oServer.response().setStatus(200)
    oServer.setContent(buildAegisStatusJSON(oApp, cUpstreamTarget), "application/json")
}

func handleIngest() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    if not islist(aReq) {
        oServer.response().setStatus(400)
        oServer.setContent('{"status":"error","message":"Invalid JSON"}', "application/json")
        return
    }
    cSess = getJsonStr(aReq, "session_id", "S_INGEST")
    cSrc  = getJsonStr(aReq, "source_node", "public_api")
    cEp   = getJsonStr(aReq, "endpoint", "/ingest")
    cPay  = getJsonStr(aReq, "payload", "")
    nLat  = getJsonNum(aReq, "latency_ms", 12.0)
    bErr  = (getJsonNum(aReq, "is_error", 0) = 1)

    oRes = oApp.ingestTelemetry(cSess, cSrc, cEp, cPay, nLat, bErr)
    oApp.savePersistentState()
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","zone":"' + escSJson(oRes[:zone]) + '","action":"' + escSJson(oRes[:action]) + '"}', "application/json")
}

func handleSimulate() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    cScenario = getJsonStr(aReq, "scenario", "ssrf_attack")
    oSim = runAegisSimulate(oApp, cScenario)
    oApp.savePersistentState()

    cTrapStr = "false"
    if oSim[:trapped] { cTrapStr = "true" }
    cJson = '{"status":"ok","scenario":"' + escSJson(oSim[:scenario]) +
            '","zone":"' + escSJson(oSim[:zone]) +
            '","action":"' + escSJson(oSim[:action]) +
            '","trapped":' + cTrapStr +
            ',"canary":"' + escSJson(oSim[:canary]) +
            '","summary":"' + escSJson(oSim[:summary]) + '"}'
    oServer.response().setStatus(200)
    oServer.setContent(cJson, "application/json")
}

func handleCopilot() {
    if not verifyAegisSecret() { return }
    cBody = trim(oServer.request().body())
    aReq = []
    try { aReq = json_decode(cBody) catch }
    cCmd  = getJsonStr(aReq, "command", "help")
    bConf = (getJsonNum(aReq, "confirm", 0) = 1)
    oRes  = oApp.oM6.handleCommand(cCmd, bConf)
    oApp.savePersistentState()
    oServer.response().setStatus(200)
    oServer.setContent('{"status":"ok","message":"' + escSJson(oRes[:message]) + '"}', "application/json")
}

func handleProxyGet() {
    handleProxyCommon("GET", "")
}

func handleProxyPost() {
    handleProxyCommon("POST", oServer.request().body())
}

func handleProxyCommon(cMethod, cPayload) {
    oReq  = oServer.request()
    cPath = oReq.path()
    if len(cPath) = 0 { cPath = "/" }

    cFullUri = oReq.target()
    if len(cFullUri) = 0 {
        cQuery = oReq.raw_query()
        cFullUri = cPath
        if len(cQuery) > 0 { cFullUri += "?" + cQuery }
    }

    cIP = oReq.remote_addr()
    if len(cIP) = 0 { cIP = "127.0.0.1" }
    cSess = cIP
    if oReq.has_header("X-Session-Id") {
        cSessHdr = trim(oReq.get_header_value("X-Session-Id"))
        if len(cSessHdr) > 0 { cSess = cSessHdr }
    }

    cTargetNode = oApp.mapEndpointToNode(cPath)
    if oApp.oDiscover != NULL {
        oApp.oDiscover.observeRuntimeTraffic(oApp.oM1, "public_api", cTargetNode, "PROXY_" + cMethod)
    }

    cInspectPay = cMethod + " " + cFullUri + " " + cPayload
    oRes = oApp.processEvent(cSess, cPath, cInspectPay, 10.0, false, cTargetNode)

    if oRes[:shadow] != NULL {
        oApp.savePersistentState()
        oServer.response().setStatus(oRes[:shadow][:status])
        oServer.setContent(oRes[:shadow][:body], "application/json")
        return
    }

    try {
        oCli = new Client(cUpstreamTarget)
        if cMethod = "GET" {
            oUpRes = oCli.get_response(cFullUri)
        else
            cOutCT = "application/json"
            if oReq.has_header("Content-Type") {
                cOutCT = oReq.get_header_value("Content-Type")
            }
            oUpRes = oCli.post_response(cFullUri, cPayload, cOutCT)
        }
        if oUpRes.is_valid() {
            nUpStatus = oUpRes.status()
            if nUpStatus <= 0 { nUpStatus = 200 }
            cRespCT = oUpRes.get_header_value("Content-Type")
            if len(cRespCT) = 0 { cRespCT = "application/json" }
            cRespBody = oUpRes.body()

            if nUpStatus >= 400 {
                oApp.oM3.observeEvent(cSess, cPath, cFullUri, 15.0, true, ["ORACLE_PROBING"], false, oApp.oM1, cTargetNode)
            }

            oLeak = oApp.inspectOutbound(cSess, cRespBody)
            if oLeak[:leaked] {
                oApp.savePersistentState()
                oServer.response().setStatus(403)
                oServer.setContent('{"status":"blocked","reason":"CANARY_LEAK_DETECTED"}', "application/json")
                return
            }
            oServer.response().setStatus(nUpStatus)
            oServer.setContent(cRespBody, cRespCT)
        else
            oServer.response().setStatus(502)
            oServer.setContent('{"status":"error","message":"Upstream unavailable"}', "application/json")
        }
    catch
        oServer.response().setStatus(502)
        oServer.setContent('{"status":"error","message":"Upstream unavailable"}', "application/json")
    }
}

func buildWarRoomHTML() {
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>MadarAegis Cockpit</title>' +
           '<style>' +
           ':root{--bg:#060913;--card:rgba(15,23,42,0.82);--border:rgba(56,189,248,0.18);--text:#e2e8f0;--muted:#94a3b8;--accent:#38bdf8;--green:#10b981;--red:#ef4444;--blue:#3b82f6;}' +
           '*{box-sizing:border-box;}' +
           'body{font-family:"Inter","Segoe UI",system-ui,sans-serif;background:radial-gradient(circle at top right,#0f172a,#060913 60%);color:var(--text);margin:0;padding:28px;min-height:100vh;}' +
           '.wrap{max-width:1280px;margin:0 auto;}' +
           '.header{display:flex;justify-content:space-between;align-items:center;margin-bottom:22px;padding-bottom:16px;border-bottom:1px solid var(--border);}' +
           '.brand{display:flex;align-items:center;gap:12px;}' +
           '.shield{width:36px;height:36px;border-radius:10px;background:linear-gradient(135deg,#0ea5e9,#2563eb);display:flex;align-items:center;justify-content:center;font-weight:800;color:#fff;box-shadow:0 0 20px rgba(56,189,248,0.35);}' +
           'h1{font-size:22px;margin:0;font-weight:700;letter-spacing:-0.3px;}' +
           '.sub{font-size:12px;color:var(--muted);margin-top:2px;}' +
           '.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(360px,1fr));gap:18px;margin-bottom:18px;}' +
           '.card{background:var(--card);backdrop-filter:blur(12px);border:1px solid var(--border);border-radius:14px;padding:18px 20px;margin-bottom:18px;box-shadow:0 10px 30px rgba(0,0,0,0.35);}' +
           'h2{font-size:14px;text-transform:uppercase;letter-spacing:0.8px;color:var(--accent);margin:0 0 12px 0;font-weight:600;}' +
           '.pills{display:flex;flex-wrap:wrap;gap:10px;}' +
           '.pill{background:rgba(30,41,59,0.85);border:1px solid rgba(148,163,184,0.18);border-radius:10px;padding:8px 14px;font-size:13px;font-weight:500;}' +
           '.pill b{color:#fff;margin-left:4px;}' +
           'input,select{padding:10px 12px;border-radius:8px;border:1px solid rgba(148,163,184,0.25);background:rgba(2,6,23,0.7);color:#fff;font-size:13px;outline:none;}' +
           'input:focus,select:focus{border-color:var(--accent);}' +
           'button{padding:9px 14px;border-radius:8px;border:none;background:var(--green);color:#fff;font-size:13px;font-weight:600;cursor:pointer;transition:transform 0.12s,opacity 0.15s;margin-right:8px;}' +
           'button:hover{opacity:0.92;transform:translateY(-1px);}' +
           'button.warn{background:linear-gradient(135deg,#ef4444,#b91c1c);}' +
           'button.sec{background:linear-gradient(135deg,#3b82f6,#1d4ed8);}' +
           '.chip{background:rgba(30,41,59,0.9);color:var(--accent);border:1px solid var(--border);font-size:12px;padding:6px 11px;margin-bottom:10px;}' +
           'ul{padding-left:18px;margin:0;}li{margin-bottom:8px;font-size:13px;line-height:1.5;}' +
           'code{background:rgba(2,6,23,0.8);border:1px solid rgba(148,163,184,0.15);padding:3px 7px;border-radius:6px;font-family:ui-monospace,Consolas,monospace;font-size:12px;color:#7dd3fc;}' +
           'pre{background:rgba(2,6,23,0.85);border:1px solid rgba(148,163,184,0.15);border-radius:10px;padding:12px;font-family:ui-monospace,Consolas,monospace;font-size:12px;color:#cbd5e1;white-space:pre-wrap;margin:10px 0 0 0;min-height:38px;}' +
           '</style></head><body><div class="wrap">' +
           '<div class="header"><div class="brand"><div class="shield">MA</div><div><h1>MadarAegis — Autonomous War-Room Cockpit</h1><div class="sub">Real-Time Trust-Boundary Defense, Shadow Traps &amp; Copilot Governance</div></div></div><div class="pill" id="liveBadge">Sync: 2s</div></div>' +
           '<div class="card"><h2>Live Telemetry</h2><div class="pills" id="stats"><div class="pill">Loading...</div></div></div>' +
           '<div class="card"><h2>1-Click Attack Lab</h2>' +
           '<button class="warn" id="btnSimAtk">Simulate Hex SSRF Attack</button>' +
           '<button class="sec" id="btnSimBen">Simulate Benign Dev (Hard Negative)</button>' +
           '<pre id="labOut">Click a scenario above to test live detection, Shadow Trap isolation, and Hard-Negative learning.</pre></div>' +
           '<div class="grid">' +
           '<div class="card"><h2>ImmunityTickets ([M5] Self-Audit)</h2><ul id="tickets"></ul></div>' +
           '<div class="card"><h2>Trapped Sessions (Shadow Trap)</h2><ul id="trapped"></ul></div>' +
           '</div>' +
           '<div class="card"><h2>What-If Simulator ([M1])</h2>' +
           'From: <select id="wfFrom"></select> To: <select id="wfTo"></select> ' +
           '<button class="sec" id="btnWhatIf">Simulate Link</button></div>' +
           '<div class="card"><h2>Recent War-Room Briefings</h2><ul id="briefs"></ul></div>' +
           '<div class="card"><h2>[M6] Sysadmin Copilot</h2>' +
           '<div><button class="chip" id="chipAudit">Self-Audit</button>' +
           '<button class="chip" id="chipFetch">Inspect fetch_url</button>' +
           '<button class="chip" id="chipTrap">Explain Latest Trap</button></div>' +
           '<input id="cmd" style="width:68%" placeholder="Ask in English/Arabic (e.g. ماذا فعلت الجلسة S_LAB_ATK؟) or run command..."/> ' +
           '<button id="btnRun">Run</button> <button id="btnConfirm">Confirm</button>' +
           '<pre id="out">Ready.</pre></div>' +
           '</div>' +
           '<script>' +
           'const urlSec=new URLSearchParams(location.search).get("secret");' +
           'if(urlSec){sessionStorage.setItem("aegis_secret",urlSec);}' +
           'const sec=sessionStorage.getItem("aegis_secret")||"";' +
           'async function api(path,method="GET",body=null){' +
           'const opts={method,headers:{"X-Aegis-Secret":sec,"Content-Type":"application/json"}};' +
           'if(body)opts.body=JSON.stringify(body);' +
           'const r=await fetch(path,opts);return await r.json();}' +
           'function clearEl(el){while(el.firstChild)el.removeChild(el.firstChild);}' +
           'function addPill(parent,label,val){const div=document.createElement("div");div.className="pill";div.textContent=label+": ";const b=document.createElement("b");b.textContent=val;div.appendChild(b);parent.appendChild(div);}' +
           'async function refresh(){try{const d=await api("/_aegis/status");' +
           'const st=document.getElementById("stats");clearEl(st);' +
           'addPill(st,"Mode",d.mode);addPill(st,"LLM",d.llm_active?"ACTIVE":"STANDBY");' +
           'addPill(st,"M1 Nodes",d.nodes_count);addPill(st,"Edges",`${d.edges_count} (Shadow: ${d.shadow_edges})`);' +
           'addPill(st,"Tickets",d.immunity_tickets);addPill(st,"Trapped",d.trapped_count);addPill(st,"Gates",d.applied_gates_count);' +
           'const wfF=document.getElementById("wfFrom"),wfT=document.getElementById("wfTo");' +
           'if(wfF.options.length===0&&d.nodes){d.nodes.forEach(n=>{const o1=document.createElement("option");o1.value=n.id;o1.textContent=n.id;wfF.appendChild(o1);const o2=document.createElement("option");o2.value=n.id;o2.textContent=n.id;wfT.appendChild(o2);});}' +
           'const tUl=document.getElementById("tickets");clearEl(tUl);' +
           '(d.tickets||[]).forEach(t=>{const li=document.createElement("li");const sp=document.createElement("span");sp.textContent=`${t.id} [${t.severity}] ${t.target} -> ${t.missing_gate} `;const btn=document.createElement("button");btn.textContent="Fix / Apply Gate";btn.onclick=()=>{if(confirm(`Apply ${t.missing_gate} for ${t.id}?`))runDirect(`apply gate ${t.id}`,true);};li.appendChild(sp);li.appendChild(btn);tUl.appendChild(li);});' +
           'if(tUl.children.length===0){const li=document.createElement("li");li.textContent="None detected (Topology hardened)";tUl.appendChild(li);}' +
           'const trUl=document.getElementById("trapped");clearEl(trUl);' +
           '(d.trapped_sessions||[]).forEach(s=>{const li=document.createElement("li");const sp=document.createElement("span");sp.textContent=s+" ";const btn=document.createElement("button");btn.className="sec";btn.textContent="Release (False Positive)";btn.onclick=()=>runDirect(`false-positive ${s}`,false);li.appendChild(sp);li.appendChild(btn);trUl.appendChild(li);});' +
           'if(trUl.children.length===0){const li=document.createElement("li");li.textContent="No active Shadow Traps";trUl.appendChild(li);}' +
           'const bUl=document.getElementById("briefs");clearEl(bUl);' +
           '(d.briefings||[]).slice().reverse().forEach(b=>{const li=document.createElement("li");const c=document.createElement("code");c.textContent=b;li.appendChild(c);bUl.appendChild(li);});' +
           '}catch(e){}}' +
           'async function simRun(sc){document.getElementById("labOut").textContent="Running simulation...";const j=await api("/_aegis/simulate","POST",{scenario:sc});document.getElementById("labOut").textContent=j.summary||JSON.stringify(j);refresh();}' +
           'async function runDirect(cmd,conf){document.getElementById("out").textContent="Processing...";const j=await api("/_aegis/copilot","POST",{command:cmd,confirm:conf?1:0});document.getElementById("out").textContent=j.message;refresh();}' +
           'function runCmd(c){runDirect(document.getElementById("cmd").value,c);}' +
           'function quickCmd(c){document.getElementById("cmd").value=c;runDirect(c,false);}' +
           'function runWhatIf(){const f=document.getElementById("wfFrom").value,t=document.getElementById("wfTo").value;quickCmd(`what-if ${f} -> ${t}`);}' +
           'document.getElementById("btnSimAtk").onclick=()=>simRun("ssrf_attack");' +
           'document.getElementById("btnSimBen").onclick=()=>simRun("benign_dev");' +
           'document.getElementById("btnWhatIf").onclick=runWhatIf;' +
           'document.getElementById("chipAudit").onclick=()=>quickCmd("self-audit");' +
           'document.getElementById("chipFetch").onclick=()=>quickCmd("inspect node fetch_url");' +
           'document.getElementById("chipTrap").onclick=()=>quickCmd("inspect session S_LAB_ATK");' +
           'document.getElementById("btnRun").onclick=()=>runCmd(false);' +
           'document.getElementById("btnConfirm").onclick=()=>runCmd(true);' +
           'refresh();setInterval(refresh,2000);' +
           '</script></body></html>'
}

func discoverCarrierModel() {
    aCandidates = [
        "../../models/madar-carrier-v3-0.5b-q8_0.gguf",
        "../../models/madar-carrier-v3-0.5b-q4_0.gguf"
    ]
    for cPath in aCandidates {
        if fexists(cPath) { return cPath }
    }
    return ""
}

func getJsonStr(aMap, cKey, cDef) {
    if not islist(aMap) { return cDef }
    for item in aMap {
        if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
            return "" + item[2]
        }
    }
    return cDef
}

func getJsonNum(aMap, cKey, nDef) {
    if not islist(aMap) { return nDef }
    for item in aMap {
        if islist(item) and len(item) >= 2 and lower(item[1]) = lower(cKey) {
            return 0.0 + item[2]
        }
    }
    return nDef
}
