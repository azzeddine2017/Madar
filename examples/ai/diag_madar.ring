load "stdlibCore.ring"
load "madar_ai.ring"

oModel = new QwenModel("../../models/madar-carrier-v3-0.5b-q8_0.gguf")
oModel.setGPU(0)
oModel.setThreads(4)
oModel.setTemperature(0.0)

# 1. فحص التقطيع للرموز الخاصة (المتوقع الصحيح في Qwen2.5: 3 توكنات [151644, 8948, 151645])
aTok1 = oModel.tokenize("<|im_start|>system<|im_end|>")
? "Special tokens count (expected 3): " + len(aTok1)
for t in aTok1 { see "" + t + " " } ? nl

# 2. فحص تقطيع الجلسة العربية
cTxt = "ماذا فعلت الجلسة S-401؟"
aTok2 = oModel.tokenize(cTxt)
? "Arabic+ID tokens count: " + len(aTok2)
? "Detokenize back: " + oModel.detokenize(aTok2)

# 3. اختبار M4 قصير بدون <tools> (~80 توكن)
cShort = "<|im_start|>system" + nl +
         "You are MadarCarrier AI, a unified tactical security brain (M4) and interactive sysadmin copilot (M6). Think briefly inside <think> tags, call tools when live telemetry is needed, and follow [MODE] rules strictly.<|im_end|>" + nl +
         "<|im_start|>user" + nl +
         "[MODE: M4_TACTICAL]" + nl +
         "M1_PATH: Z0_User -> /api/fetch (Z2) -> NET_OUT" + nl +
         "M3_TIMELINE: 1. url=http://127.0.0.1:6379 (403) 2. url=http://0x7f000001:6379 (2.3s)" + nl +
         "M2_CANDIDATES: BOUNDARY_ESCAPE<|im_end|>" + nl +
         "<|im_start|>assistant" + nl

oModel.reset()
? nl + "=== Short M4 Output ==="
? oModel.generate(cShort, 180)