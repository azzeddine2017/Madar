# ====================================================================
#   MadarAgent Web Studio - Modern Glassmorphism UI (HTMLLib)
#   واجهة ويب حديثة وأنيقة مبنية بالكامل عبر HTMLLib (HTMLWriter)
# ====================================================================

load "htmllib.ring"

func renderAgentUI()
    oHTML = new HTMLWriter
    oHTML.setTitle("MadarAgent Studio | Autonomous AI Agent")
    oHTML.setDirection("rtl")

    oHTML.addRawCSS(getAgentUICSS())
    oHTML.addRawHTML(getAgentUIHTML())
    oHTML.addInlineScript(getAgentUIJS())

    return oHTML.render()

func getAgentUICSS()
    return `
:root {
  --bg: #070b14; --panel: rgba(15, 23, 42, 0.88); --card: rgba(30, 41, 59, 0.72);
  --border: rgba(148, 163, 184, 0.18); --text: #f1f5f9; --muted: #94a3b8;
  --accent: #10b981; --accent2: #3b82f6;
}
* { box-sizing: border-box; font-family: 'Segoe UI', Tahoma, system-ui, sans-serif; }
body { margin: 0; background: radial-gradient(circle at top right, #0f172a, #050811); color: var(--text); height: 100vh; overflow: hidden; }
.layout { display: grid; grid-template-columns: 310px 1fr; height: 100vh; }
.sidebar {
  background: var(--panel); backdrop-filter: blur(16px);
  border-inline-end: 1px solid var(--border); padding: 18px;
  display: flex; flex-direction: column; gap: 16px; overflow-y: auto;
}
.brand { display: flex; align-items: center; justify-content: space-between; padding-bottom: 12px; border-bottom: 1px solid var(--border); }
.brand h1 { margin: 0; font-size: 18px; background: linear-gradient(90deg, #34d399, #60a5fa); -webkit-background-clip: text; -webkit-text-fill-color: transparent; }
.pill { font-size: 11px; padding: 3px 9px; border-radius: 999px; background: rgba(16,185,129,0.15); color: #34d399; border: 1px solid rgba(16,185,129,0.35); font-weight: 600; }
.sec-title { font-size: 11px; text-transform: uppercase; letter-spacing: 0.8px; color: var(--muted); margin: 4px 0 8px; }
.status-box { background: var(--card); border: 1px solid var(--border); border-radius: 10px; padding: 12px; font-size: 12px; line-height: 1.7; }
.tool-list { display: flex; flex-wrap: wrap; gap: 6px; }
.tool-chip { font-size: 11px; padding: 4px 8px; border-radius: 6px; background: rgba(59,130,246,0.12); color: #93c5fd; border: 1px solid rgba(59,130,246,0.28); font-family: Consolas, monospace; }
.tool-chip.opt { background: rgba(16,185,129,0.12); color: #6ee7b7; border-color: rgba(16,185,129,0.3); }
.quick-btn {
  width: 100%; text-align: start; background: var(--card); color: var(--text);
  border: 1px solid var(--border); border-radius: 8px; padding: 9px 12px;
  font-size: 12.5px; cursor: pointer; transition: 0.15s; margin-bottom: 6px;
}
.quick-btn:hover { border-color: var(--accent); background: rgba(16,185,129,0.1); }
.main { display: flex; flex-direction: column; height: 100vh; }
.topbar {
  padding: 12px 22px; border-bottom: 1px solid var(--border);
  display: flex; justify-content: space-between; align-items: center;
  background: rgba(10, 15, 28, 0.75); backdrop-filter: blur(12px);
}
.topbar-actions button {
  background: var(--card); color: var(--text); border: 1px solid var(--border);
  padding: 6px 12px; border-radius: 7px; font-size: 12px; cursor: pointer; margin-inline-start: 6px;
}
.topbar-actions button:hover { border-color: var(--accent2); }
.messages { flex: 1; overflow-y: auto; padding: 22px; display: flex; flex-direction: column; gap: 16px; }
.msg { max-width: 82%; padding: 13px 16px; border-radius: 14px; line-height: 1.65; font-size: 14px; }
.msg.user { align-self: flex-start; background: linear-gradient(135deg, #065f46, #047857); color: #ecfdf5; border-bottom-inline-start-radius: 4px; }
.msg.bot { align-self: flex-end; background: var(--card); border: 1px solid var(--border); border-bottom-inline-end-radius: 4px; width: 100%; max-width: 780px; }
.tool-card { margin-top: 10px; background: #0b1120; border: 1px solid rgba(16,185,129,0.35); border-radius: 10px; padding: 12px; }
.tool-head { display: flex; justify-content: space-between; align-items: center; font-size: 12px; color: #34d399; font-weight: 700; margin-bottom: 8px; }
.kpis { display: grid; grid-template-columns: repeat(auto-fit, minmax(120px, 1fr)); gap: 8px; margin-bottom: 10px; }
.kpi { background: #1e293b; padding: 8px 10px; border-radius: 6px; }
.kpi .l { font-size: 10px; color: var(--muted); }
.kpi .v { font-size: 16px; font-weight: 700; color: #f8fafc; }
.vis-svg { width: 100%; max-height: 280px; background: #070b14; border: 1px solid #334155; border-radius: 8px; display: block; }
table.mini { width: 100%; border-collapse: collapse; font-size: 12px; margin-top: 6px; }
table.mini th, table.mini td { padding: 6px 8px; border-bottom: 1px solid #1e293b; text-align: start; }
table.mini th { color: var(--muted); }
.composer {
  padding: 14px 22px; border-top: 1px solid var(--border); background: rgba(10, 15, 28, 0.9);
  display: flex; gap: 10px; align-items: center;
}
.composer input {
  flex: 1; background: #0f172a; color: var(--text); border: 1px solid var(--border);
  border-radius: 10px; padding: 12px 14px; font-size: 14px; outline: none;
}
.composer input:focus { border-color: var(--accent); }
.composer button {
  background: var(--accent); color: #022c22; border: none; border-radius: 10px;
  padding: 12px 22px; font-weight: 700; font-size: 14px; cursor: pointer;
}
.composer button:hover { filter: brightness(1.08); }
`

func getAgentUIHTML()
    return `
<div class="layout">
  <aside class="sidebar">
    <div class="brand">
      <h1>MadarAgent</h1>
      <span class="pill" id="modeBadge">Connecting...</span>
    </div>
    <div>
      <div class="sec-title">حالة النظام (System Status)</div>
      <div class="status-box" id="statusBox">جاري الاتصال بالخادم...</div>
    </div>
    <div>
      <div class="sec-title">الأدوات المتصلة (Tools + MadarOpt)</div>
      <div class="tool-list" id="toolList"></div>
    </div>
    <div>
      <div class="sec-title">أدوات الوكيل والبرمجة (Agent Tools)</div>
      <button class="quick-btn" onclick="sendQuick('@get_time()')">🕒 الوقت والتاريخ الحالي</button>
      <button class="quick-btn" onclick="sendQuick('@list_files(.)')">📂 استعراض ملفات الوكيل</button>
      <button class="quick-btn" onclick="sendQuick('احسب (125 * 8) + 450')">🧮 عملية حسابية دقيقة</button>
      <button class="quick-btn" onclick="sendQuick('اكتب مثالاً قصيراً لدالة بلغة Ring')">💻 برمجة بلغة Ring</button>
      <button class="quick-btn" onclick="sendQuick('/skills')">🧠 المهارات المعرفية (/skills)</button>
      <button class="quick-btn" onclick="sendQuick('/memory')">💾 إحصائيات الذاكرة (/memory)</button>
      <button class="quick-btn" onclick="sendQuick('/tools')">🛠️ جميع الأدوات (/tools)</button>
    </div>
    <div>
      <div class="sec-title">محركات التحسين (MadarOpt DIOS)</div>
      <button class="quick-btn" onclick="sendPreset('cutting2d')">📐 تقطيع ألواح 2D (Nesting)</button>
      <button class="quick-btn" onclick="sendPreset('schedule')">📅 جدولة الإنتاج (MILP Gantt)</button>
      <button class="quick-btn" onclick="sendPreset('transport')">🚚 شبكة النقل واللوجستيات</button>
      <button class="quick-btn" onclick="sendPreset('cutting1d')">📏 تقطيع قضبان خطي 1D</button>
    </div>
  </aside>

  <main class="main">
    <header class="topbar">
      <div><strong>MadarAgent Studio</strong> &mdash; <span style="color:var(--muted);font-size:12px">Autonomous AI Agent + Tools + RAG + DIOS</span></div>
      <div class="topbar-actions">
        <button onclick="toggleDir()">RTL / LTR</button>
        <button onclick="clearChat()">مسح المحادثة</button>
      </div>
    </header>

    <div class="messages" id="messages">
      <div class="msg bot">
        مرحباً بك في <strong>MadarAgent Studio</strong>! أنا وكيل ذكاء اصطناعي محلي متكامل بقدرات المحادثة، الذاكرة الدلالية (RAG)، البرمجة بلغة <strong>Ring</strong>، أدوات النظام والملفات، ومحركات التحسين <strong>MadarOpt DIOS</strong>.<br>
        اكتب سؤالك أو اختر أي أداة من القائمة الجانبية للبدء.
      </div>
    </div>

    <div class="composer">
      <input id="promptInput" type="text" placeholder="اكتب رسالتك أو أمر التحسين هنا... (مثال: /tools أو احسب 25*4)" onkeydown="if(event.key==='Enter') sendMessage()">
      <button onclick="sendMessage()">إرسال</button>
    </div>
  </main>
</div>
`

func getAgentUIJS()
    return `
const PAL = ['#3b82f6','#10b981','#f59e0b','#8b5cf6','#ef4444','#06b6d4'];

const PRESETS = {
  cutting2d: '@opt_cutting_2d(2440, 1220, 4, [{"id":"PANEL_SIDE","w":1200,"h":600,"qty":4},{"id":"PANEL_TOP","w":800,"h":500,"qty":4},{"id":"DOOR_FRONT","w":900,"h":400,"qty":3}])',
  schedule:  '@opt_schedule(8, 2, [{"id":"CUT_BASE","duration":2,"priority":10,"deadline":6,"depends_on":[]},{"id":"CUT_FRAME","duration":3,"priority":8,"deadline":8,"depends_on":[]},{"id":"WELD_ASSY","duration":2,"priority":12,"deadline":8,"depends_on":["CUT_BASE"]},{"id":"PAINT_COAT","duration":2,"priority":6,"deadline":8,"depends_on":["WELD_ASSY"]},{"id":"QC_INSPECT","duration":1,"priority":9,"deadline":8,"depends_on":["CUT_FRAME","PAINT_COAT"]}])',
  transport: '@opt_transport([{"id":"WH_NORTH","supply":300},{"id":"WH_CENTRAL","supply":400},{"id":"WH_SOUTH","supply":500}], [{"id":"DC_EAST","demand":250},{"id":"DC_WEST","demand":350},{"id":"DC_PORT","demand":400},{"id":"DC_INLAND","demand":200}], [[3,1,7,4],[2,6,5,9],[8,3,3,2]])',
  cutting1d: '@opt_cutting_1d(6000, 4, [2500, 2500, 3000, 3000, 1800, 1200])'
};

function toggleDir() {
  const html = document.documentElement;
  html.dir = html.dir === 'rtl' ? 'ltr' : 'rtl';
}

function clearChat() {
  document.getElementById('messages').innerHTML = '';
}

function sendPreset(key) {
  document.getElementById('promptInput').value = PRESETS[key];
  sendMessage();
}

function sendQuick(txt) {
  document.getElementById('promptInput').value = txt;
  sendMessage();
}

function appendUser(text) {
  const d = document.createElement('div');
  d.className = 'msg user';
  d.textContent = text;
  const box = document.getElementById('messages');
  box.appendChild(d);
  box.scrollTop = box.scrollHeight;
}

function renderToolVisual(toolName, res) {
  if (!res || res.status === 'ERROR') return '<pre style="color:#f87171">' + JSON.stringify(res, null, 2) + '</pre>';
  if (toolName === 'opt_cutting_2d' && res.sheets && res.sheets.length > 0) {
    const sw = res.sheet_width || 2440, sh = res.sheet_height || 1220;
    const scale = Math.min(540 / sw, 220 / sh);
    const ox = (580 - sw*scale)/2, oy = (240 - sh*scale)/2;
    let svg = '<svg class="vis-svg" viewBox="0 0 580 240"><rect x="'+ox+'" y="'+oy+'" width="'+(sw*scale)+'" height="'+(sh*scale)+'" fill="#1e293b" stroke="#64748b"/>';
    res.sheets[0].placements.forEach((p, i) => {
      const x = ox + p.x*scale, y = oy + p.y*scale, w = p.w*scale, h = p.h*scale;
      svg += '<rect x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" fill="'+PAL[i%PAL.length]+'" fill-opacity="0.82" stroke="#0f172a"/>';
      if (w > 36 && h > 18) svg += '<text x="'+(x+4)+'" y="'+(y+14)+'" fill="#fff" font-size="10">'+p.id+(p.rotated?' [R]':'')+'</text>';
    });
    svg += '</svg>';
    return '<div class="kpis"><div class="kpi"><div class="l">Sheets</div><div class="v">'+res.sheets_used+'</div></div><div class="kpi"><div class="l">Theo Min</div><div class="v">'+res.theoretical_min+'</div></div><div class="kpi"><div class="l">Waste</div><div class="v">'+Number(res.waste_percentage).toFixed(2)+'%</div></div></div>' + svg;
  }
  if (toolName === 'opt_schedule' && res.schedule) {
    const hor = res.horizon_slots || 8, lm = 95, cw = 460, sw = cw / hor, rh = 28;
    let svg = '<svg class="vis-svg" viewBox="0 0 580 '+(40 + res.schedule.length*rh)+'">';
    for (let t=0; t<=hor; t++) {
      const x = lm + t*sw;
      svg += '<line x1="'+x+'" y1="24" x2="'+x+'" y2="'+(24+res.schedule.length*rh)+'" stroke="#334155"/>';
      if (t<hor) svg += '<text x="'+(x+5)+'" y="16" fill="#94a3b8" font-size="10">T'+(t+1)+'</text>';
    }
    res.schedule.forEach((j, idx) => {
      const y = 28 + idx*rh, bx = lm + (j.start_slot-1)*sw, bw = j.duration*sw;
      svg += '<text x="8" y="'+(y+15)+'" fill="#e2e8f0" font-size="10">'+j.id+'</text>';
      svg += '<rect x="'+bx+'" y="'+y+'" width="'+bw+'" height="20" rx="3" fill="'+PAL[idx%PAL.length]+'"/>';
      svg += '<text x="'+(bx+5)+'" y="'+(y+14)+'" fill="#fff" font-size="10">['+j.start_slot+'..'+j.end_slot+']</text>';
    });
    svg += '</svg>';
    return '<div class="kpis"><div class="kpi"><div class="l">Makespan</div><div class="v">'+res.makespan+'/'+hor+'</div></div><div class="kpi"><div class="l">Utilization</div><div class="v">'+Number(res.utilization_pct).toFixed(1)+'%</div></div><div class="kpi"><div class="l">Latency</div><div class="v">'+Number(res.latency_ms).toFixed(2)+' ms</div></div></div>' + svg;
  }
  if (toolName === 'opt_transport' && res.routes) {
    const rows = res.routes.map(r => '<tr><td>'+r.from+'</td><td>'+r.to+'</td><td>'+r.qty+'</td><td>$'+r.unit_cost+'</td><td>$'+r.route_cost+'</td></tr>').join('');
    return '<div class="kpis"><div class="kpi"><div class="l">Optimal Cost</div><div class="v">$'+res.total_cost+'</div></div><div class="kpi"><div class="l">Shipped</div><div class="v">'+res.total_shipped+'</div></div><div class="kpi"><div class="l">Routes</div><div class="v">'+res.routes.length+'</div></div></div><table class="mini"><thead><tr><th>From</th><th>To</th><th>Qty</th><th>Unit</th><th>Cost</th></tr></thead><tbody>'+rows+'</tbody></table>';
  }
  if (toolName === 'opt_cutting_1d') {
    return '<div class="kpis"><div class="kpi"><div class="l">Bars Used</div><div class="v">'+res.bars_used+'</div></div><div class="kpi"><div class="l">Theo Min</div><div class="v">'+res.theoretical_min+'</div></div><div class="kpi"><div class="l">Waste</div><div class="v">'+Number(res.waste_percentage).toFixed(2)+'%</div></div></div>';
  }
  if (res.raw !== undefined) {
    return '<pre style="margin:0;white-space:pre-wrap;color:#e2e8f0;font-family:Consolas,monospace;font-size:12.5px">' + res.raw + '</pre>';
  }
  return '<pre style="margin:0;white-space:pre-wrap;color:#cbd5e1">' + JSON.stringify(res, null, 2) + '</pre>';
}

function appendBot(data) {
  const d = document.createElement('div');
  d.className = 'msg bot';
  let html = '<div>' + (data.reply || '').replace(/\n/g, '<br>') + '</div>';
  if (data.tool_used && data.tool_result) {
    html += '<div class="tool-card"><div class="tool-head"><span>⚡ Tool: ' + data.tool_used + '</span><span>' + Number(data.latency_ms || 0).toFixed(2) + ' ms</span></div>' + renderToolVisual(data.tool_used, data.tool_result) + '</div>';
  }
  d.innerHTML = html;
  const box = document.getElementById('messages');
  box.appendChild(d);
  box.scrollTop = box.scrollHeight;
}

async function sendMessage() {
  const inp = document.getElementById('promptInput');
  const text = inp.value.trim();
  if (!text) return;
  inp.value = '';
  if (text === '/clear') { clearChat(); return; }
  appendUser(text);
  try {
    const res = await fetch('/api/chat', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ message: text })
    });
    const rawText = await res.text();
    const data = JSON.parse(rawText);
    appendBot(data);
  } catch (err) {
    appendBot({ reply: '⚠️ خطأ في الاتصال أو تحليل الاستجابة: ' + err.message });
  }
}

async function loadStatus() {
  const s = await (await fetch('/api/status')).json();
  document.getElementById('modeBadge').textContent = s.mode;
  document.getElementById('statusBox').innerHTML =
    '<strong>Mode:</strong> ' + s.mode + '<br>' +
    '<strong>Model:</strong> ' + s.model + '<br>' +
    '<strong>Tools:</strong> ' + s.tools.length + ' active';
  document.getElementById('toolList').innerHTML = s.tools.map(t =>
    '<span class="tool-chip ' + (t.startsWith('opt_') ? 'opt' : '') + '">' + t + '</span>'
  ).join('');
}

loadStatus();
`

