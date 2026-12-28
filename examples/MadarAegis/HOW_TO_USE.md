# Quick Start & Practical Guide — MadarAegis (For Low-Spec and Mid-Range Machines)

This guide explains how to launch **MadarAegis**, protect a local service, and use the War-Room Cockpit, including performance tips for low-spec hardware.

---

## 1. Prerequisites & 1-Command Launch

### A) Default Simple Guardian Mode (Recommended — Calm 3-Tab UI)
Simply launch `aegis.bat` (Windows) or `./aegis.sh` (Linux/macOS):
```powershell
cd examples\MadarAegis
aegis.bat --open
```
In the **Protection** tab, enter your app's address (e.g. `127.0.0.1:3000`) or click a discovered port pill, press **Start Protecting**, and click **Verify & Protect My App** to scan and fix risks in 1 click. Under **Active Protections**, you can also click **Disable** on any applied gate (such as `Auth_Middleware_Gate` for local apps without login).

To open directly in **Developer Mode** (all 6 engineering tabs), pass `--dev`:
```powershell
..\..\bin\ring.exe aegis.ring --protect 127.0.0.1:3000 --dev --open
```

### B) Full Local AI Mode (`--llm` + `--deep-llm`)
When a local app or server is running on port `3000` (e.g. `python -m http.server 3000 --bind 127.0.0.1`):
```powershell
cd examples\MadarAegis
..\..\bin\ring.exe aegis.ring --protect 127.0.0.1:3000 --llm --deep-llm ..\..\models\qwen2.5-0.5b-instruct-q4_0.gguf --open
```
- `--protect 127.0.0.1:3000`: Runs `MadarAegis` as a reverse proxy on port `8095` in front of your service on port `3000`.
- `--llm`: Attaches `madar-carrier-v3-0.5b` (runs on CPU automatically with `temp=0.0`).
- `--deep-llm`: Lazy-loads the deeper model **on demand only** when clicking **Deep Audit**, without slowing down live traffic.
- `--open`: Automatically opens the War-Room Cockpit (`/_aegis/soc?secret=...`) in your default browser.
- `--no-sensors`: Optional flag to further reduce background processes on low-spec machines.

> [!NOTE]
> On startup with `--llm` and `BgeModel`, loading the models and discovering local ports takes ~8–15 seconds before the `War-Room URL` is printed.

---

## 2. Exploring the War-Room Cockpit (`/_aegis/soc`)

1. **Overview:**
   - Displays current mode (`proxy` / `standalone`), `LLM` and `VectorDB` status, node count, open `ImmunityTickets`, and the last 5 critical briefings.
   - The **Debug: OFF/ON** button toggles pipeline timing and LLM reasoning trace capture.

2. **Attack Lab:**
   - **Hex SSRF Attack:** Simulates a `0x7f000001/latest/meta-data/` probe, diverting the session into a **Shadow Trap** seeded with `CANARY_IAM_KEY_*`.
   - **Benign Dev (Hard Negative):** Simulates a developer submitting legitimate SQLi documentation, passing via `ALLOW_AND_LOG` without disruption.
   - **Path Traversal (%252e)** & **Indirect Prompt Injection:** Test multi-layer encoding normalization and external URL prompt-exfiltration detection.
   - **Custom Probe:** Test any `Session ID`, `Endpoint`, and `Payload` directly from the UI without `curl`.

3. **Logs & Traps:**
   - **Cross-Session Campaign Stories:** Groups sessions where an attacker rotates `X-Session-Id` under a unified `ACT_*` actor ID.
   - **Trapped Sessions:** Provides **Release FP** (releases a false positive and calibrates `[M2]`/`[M3]`) and **Ban** (with `PROPOSE_AND_CONFIRM` governance).
   - **Event & Briefing Log:** Full event table with filter chips (`All`, `ORANGE+RED`, `Shadow Trap`, `Hard Negative`).

4. **Trust Map & Gates:**
   - **Run Proactive Self-Audit / Deep Audit:** Generates proactive exploit hypotheses and auto-vaccinates `MadarVectorDB`.
   - **Test Un-attacked Flaw ($50 Refund AI):** Tests an un-attacked logic flaw and recommends `Server_Side_Policy_Limit_Gate`.
   - **Run Evolutionary Fuzz:** Runs 30 attack mutations in `< 200ms` and auto-vaccinates discovered bypasses into memory.
   - **Scan Target IP:** Probes open ports on any local/LAN IP (e.g., `127.0.0.1`) and updates the `[M1]` graph.
   - **What-If Simulator:** Simulates linking two nodes to check whether it introduces a `Lethal Trifecta` before applying changes.
   - **Memory & Hard Negatives:** View stored episodes with **Promote HN**, **Delete**, and **Prune Decayed** actions.

5. **Copilot Chat:**
   - Query directly in English or Arabic: `ماذا فعلت الجلسة S_LAB_ATK؟`, `campaigns`, `inspect node fetch_url`, or `apply gate IMM-1`.

6. **Debug & Timing:**
   - Displays per-stage latency (`M2`, `M3`, `M4`, `Total ms`), decision source (`QWEN_LLM` / `DETERMINISTIC_FALLBACK` / `EPISODIC_LEARNED_ATTACK`), `TPS`, and extracted `<think>` blocks.

---

## 3. Running Automated Tests
```powershell
cd examples\MadarAegis\tests
..\..\..\bin\ring.exe run_all_tests.ring
```
# دليل الاستخدام السريع والعملي — MadarAegis (لأجهزة المواصفات الضعيفة والمتوسطة)

هذا الدليل يشرح كيفية تشغيل **MadarAegis** وحماية أي خدمة محلية، واستخدام لوحة القيادة (War-Room Cockpit)، مع نصائح الأداء للأجهزة الضعيفة.

---

## 1. المتطلبات والتشغيل في خطوة واحدة

### أ) التشغيل الخفيف السريع (بدون LLM — أسرع استجابة `< 15ms`)
مناسب للتشغيل اليومي على الأجهزة الضعيفة أو مراقبة السيرفرات بدون استهلاك معالج:
```powershell
cd examples\MadarAegis
..\..\bin\ring.exe aegis.ring --protect 127.0.0.1:3000 --open
```

### ب) التشغيل الكامل بالذكاء الاصطناعي المحلي (`--llm` + `--deep-llm`)
عند وجود تطبيق أو خادم محلي يعمل على المنفذ `3000` (مثلاً `python -m http.server 3000 --bind 127.0.0.1`):
```powershell
cd examples\MadarAegis
..\..\bin\ring.exe aegis.ring --protect 127.0.0.1:3000 --llm --deep-llm ..\..\models\qwen2.5-0.5b-instruct-q4_0.gguf --open
```
- `--protect 127.0.0.1:3000`: يشغّل `MadarAegis` كبروكسي عكسي على المنفذ `8095` أمام خدمتك على `3000`.
- `--llm`: يربط نموذج `madar-carrier-v3-0.5b` (يعمل على CPU تلقائياً مع `temp=0.0`).
- `--deep-llm`: يحمّل النموذج الأعمق **عند الطلب فقط** عند الضغط على **Deep Audit** دون إبطاء الطلبات الحية.
- `--open`: يفتح لوحة القيادة `/_aegis/soc?secret=...` تلقائياً في المتصفح.
- `--no-sensors`: خيار إضافي إذا أردت تقليل العمليات في الخلفية أكثر على جهاز ضعيف.

> [!NOTE]
> في المرة الأولى بعد التشغيل مع `--llm` و`BgeModel`، يستغرق تحميل النماذج واكتشاف المنافذ ~8–15 ثانية قبل طباعة `War-Room URL`.

---

## 2. تجربة أقسام لوحة القيادة (`/_aegis/soc`)

1. **Overview (نظرة عامة):**
   - تعرض حالة الوضع (`proxy` / `standalone`)، وحالة `LLM` و`VectorDB`، وعدد العُقد، وتذاكر المناعة المفتوحة، وآخر 5 إحاطات حرجة.
   - زر **Debug: OFF/ON** يفعّل أو يوقف تتبع التوقيت ومخرجات النموذج.

2. **Attack Lab (مختبر الهجوم والمحاكاة):**
   - **Hex SSRF Attack:** يحاكي هجوم `0x7f000001/latest/meta-data/` ويحول الجلسة إلى **Shadow Trap** مع حقن طُعم `CANARY_IAM_KEY_*`.
   - **Benign Dev (Hard Negative):** يحاكي مطوراً يرسل توثيق SQLi بريئاً فيمر عبر `ALLOW_AND_LOG` دون تعطيل.
   - **Path Traversal (%252e)** و**Indirect Prompt Injection:** تختبر تفكيك الترميز المتعدد واكتشاف تسريب الـ Prompt عبر الروابط الخارجية.
   - **Custom Probe:** لتجربة أي `Session ID` و`Endpoint` و`Payload` مباشرة دون `curl`.

3. **Logs & Traps (السجلات والجلسات المحاصرة والحملات):**
   - **Cross-Session Campaign Stories:** تجمع الجلسات التي يبدّل فيها المهاجم `X-Session-Id` تحت معرّف موحّد `ACT_*`.
   - **Trapped Sessions:** تتيح زر **Release FP** (الإفراج عن إنذار خاطئ وتعليم الذاكرة أنه بريء) أو **Ban** (حظر مؤكد).
   - **Event & Briefing Log:** جدول الأحداث مع أزرار تصفية (`All`, `ORANGE+RED`, `Shadow Trap`, `Hard Negative`).

4. **Trust Map & Gates (خريطة الثقة، التذاكر، والذاكرة):**
   - **Run Proactive Self-Audit / Deep Audit:** يولّد فرضيات اختراق استباقية ويلقّح `MadarVectorDB` تلقائياً.
   - **Test Un-attacked Flaw ($50 Refund AI):** يختبر فجوة منطقية لم تُهاجم بعد ويوصي ببوابة `Server_Side_Policy_Limit_Gate`.
   - **Run Evolutionary Fuzz:** يختبر 30 تحويراً هجومياً خلال `< 200ms` ويلقّح الذاكرة بالثغرات المكتشفة.
   - **Scan Target IP:** يفحص المنافذ المفتوحة على أي IP محلي (مثل `127.0.0.1`) ويحدّث خريطة `[M1]`.
   - **What-If Simulator:** يحاكي إضافة رابط جديد بين عقدتين لمعرفة هل ينشئ `Lethal Trifecta` قبل تطبيقه.
   - **Memory & Hard Negatives:** عرض الحالات المخزنة مع أزرار **Promote HN**، **Delete**، و**Prune Decayed**.
   - **AI Brain Routing (1 Provider + 2 Lanes):** ضبط مسار `Fast Lane` و`Deep Lane`، وتفعيل `Allow Masked External AI (Opt-In)` عبر متغير البيئة `AEGIS_LLM_API_KEY` مع تطبيق `AegisHtmlSanitizer` و`AegisPrivacyMasker` و`SchemaSkeletonizer` تلقائياً، وتصدير تقرير `report.html` التنفيذي الجاهز للطباعة (`SHA-256` + SVG).
   - **Simple Guardian Mode:** واجهة هادئة من 3 تبويبات فقط (**Protection**, **Activity &  Threats**, **Assistant**) تتيح تشغيل وضع **Observe Only (Safe Monitor)** لمراقبة التطبيق الحي (`WOULD_BLOCK` / `WOULD_TRAP`) قبل تفعيل الحظر الفعلي.
   - **Developer Mode:** مفتاح التبديل في أسفل الشريط الجانبي يفتح جميع الشاشات الهندسية الست.
5. **Copilot Chat (مساعد المسؤول بالعربية والإنجليزية):**
   - اسأل مباشرة: `ماذا فعلت الجلسة S_LAB_ATK؟` أو `campaigns` أو `inspect node fetch_url` أو `apply gate IMM-1`.

6. **Debug & Timing (مراقب الأداء والاستدلال):**
   - يعرض زمن كل مرحلة (`M2`, `M3`, `M4`, `Total ms`)، ومصدر القرار (`QWEN_LLM` / `DETERMINISTIC_FALLBACK` / `EPISODIC_LEARNED_ATTACK`)، والسرعة `TPS`، ومحتوى `<think>`.

---

## 3. تشغيل الاختبارات الآلية
```powershell
cd examples\MadarAegis\tests
..\..\..\bin\ring.exe run_all_tests.ring
```
