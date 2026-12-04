/*
* Project: MadarOpt - AI-to-Opt Bridge Test Suite
* Description: Verifies that AIAgent registers and executes all MadarOpt deterministic
* optimization tools cleanly.
*/

load "../ai/opt_ai_bridge.ring"

func main() {
    decimals(2)
    ? "===================================================================="
    ? "  MadarOpt Test Suite: AI-to-Opt Bridge (madar_ai + madar_opt)"
    ? "===================================================================="

    oAgent = new AIAgent(NULL, NULL, "test_mem.bin")
    oBridge = new MadarOptAIBridge
    oBridge.registerOptTools(oAgent)

    nPassed = 0
    nTotal  = 4

    # Find registered tool by name
    ? "Test 1: AIAgent Tool Registration & opt_cutting_1d..."
    cRes1 = invokeAgentTool(oAgent, "opt_cutting_1d", [6000, 4, "[2500, 2500, 3000, 3000]"])
    aR1 = json2list(cRes1)
    if aR1["bars_used"] = 2 {
        ? f"  [PASS] opt_cutting_1d -> bars_used={aR1['bars_used']}, waste={aR1['waste_percentage']}%"
        nPassed++
    else
        ? "  [FAIL] opt_cutting_1d mismatch: " + cRes1
    }

    ? "Test 2: AIAgent opt_cutting_2d..."
    cRes2 = invokeAgentTool(oAgent, "opt_cutting_2d", [2440, 1220, 4, '[{"id":"P1","w":1200,"h":600,"qty":4}]'])
    aR2 = json2list(cRes2)
    if aR2["sheets_used"] = 1 {
        ? f"  [PASS] opt_cutting_2d -> sheets_used={aR2['sheets_used']}, waste={aR2['waste_percentage']}%"
        nPassed++
    else
        ? "  [FAIL] opt_cutting_2d mismatch: " + cRes2
    }

    ? "Test 3: AIAgent opt_transport..."
    cRes3 = invokeAgentTool(oAgent, "opt_transport", [
        '[{"id":"S1","supply":300},{"id":"S2","supply":400},{"id":"S3","supply":500}]',
        '[{"id":"D1","demand":250},{"id":"D2","demand":350},{"id":"D3","demand":400},{"id":"D4","demand":200}]',
        '[[3,1,7,4],[2,6,5,9],[8,3,3,2]]'
    ])
    aR3 = json2list(cRes3)
    if fabs(aR3["total_cost"] - 2850.0) < 0.01 {
        ? f"  [PASS] opt_transport -> total_cost=${aR3['total_cost']}, shipped={aR3['total_shipped']}"
        nPassed++
    else
        ? "  [FAIL] opt_transport mismatch: " + cRes3
    }

    ? "Test 4: AIAgent opt_schedule..."
    cRes4 = invokeAgentTool(oAgent, "opt_schedule", [
        6, 2,
        '[{"id":"J1","duration":2,"priority":5,"depends_on":[]},{"id":"J2","duration":2,"priority":5,"depends_on":["J1"]},{"id":"J3","duration":2,"priority":5,"depends_on":[]}]'
    ])
    aR4 = json2list(cRes4)
    if aR4["makespan"] = 4 {
        ? f"  [PASS] opt_schedule -> makespan={aR4['makespan']}, util={aR4['utilization_pct']}%"
        nPassed++
    else
        ? "  [FAIL] opt_schedule mismatch: " + cRes4
    }

    ? "===================================================================="
    ? f"  RESULTS: {nPassed}/{nTotal} AI Bridge Tests Passed Successfully."
    ? "===================================================================="

    if nPassed < nTotal {
        bye 1
    }
}

func invokeAgentTool(oAgent, cName, aArgs) {
    for t in oAgent.aTools {
        if t[1] = cName {
            fn = t[4]
            return call fn(aArgs)
        }
    }
    return ""
}

