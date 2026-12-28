/*
* Runner: tests/run_all_tests.ring
* Description: Master test runner for MadarAegis. Executes all 7 test suites
*              and exits non-zero if any suite fails.
*/

func main() {
    aSuites = [
        "test_m1_self_model.ring",
        "test_m2_primitives.ring",
        "test_m3_radar.ring",
        "test_m4_brain.ring",
        "test_m5_deception.ring",
        "test_m5_prober.ring",
        "test_m6_copilot.ring",
        "test_e2e_wargame.ring",
        "test_production_pillars.ring",
        "test_aegis_llm_provider.ring"
    ]

    nSuitePass = 0
    nSuiteFail = 0

    ? "===================================================="
    ? "       MadarAegis Master Test Suite Runner          "
    ? "===================================================="

    cRingBin = "ring"
    if iswindows() {
        if fexists("..\..\..\bin\ring.exe") {
            cRingBin = "..\..\..\bin\ring.exe"
        }
    else
        if fexists("../../../bin/ring") {
            cRingBin = "../../../bin/ring"
        }
    }

    for cSuite in aSuites {
        ? ""
        ? ">>> Running " + cSuite + " ..."
        nExit = system(cRingBin + " " + cSuite)
        if nExit = 0 {
            nSuitePass++
        else
            ? "[SUITE FAILED] " + cSuite + " (exit=" + nExit + ")"
            nSuiteFail++
        }
    }

    ? ""
    ? "===================================================="
    ? f"Suites Passed: {nSuitePass}/{len(aSuites)} | Failed: {nSuiteFail}"
    ? "===================================================="

    if nSuiteFail > 0 {
        shutdown(1)
    }
}
