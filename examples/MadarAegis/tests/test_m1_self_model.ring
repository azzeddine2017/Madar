/*
* Test Suite: tests/test_m1_self_model.ring
* Description: Verifies SystemSelfModel BFS exposed paths, Lethal Trifecta,
*              Blast Radius, RUNTIME_SHADOW drift, and simulateWhatIf.
*/

load "../core/m1_self_model.ring"

func main() {
    nPassed = 0
    nTotal  = 8
    ? "=== Test [M1] SystemSelfModel ==="

    oM1 = new SystemSelfModel()
    oM1.addNode("ingress", "SOURCE", 0, "LOW", "Public HTTP")
    oM1.addNode("agent_core", "COMPONENT", 1, "HIGH", "AI Tool Router")
    oM1.addNode("secrets_db", "ASSET", 3, "CRITICAL", "User credentials & API keys")
    oM1.addNode("egress_net", "SINK", 3, "HIGH", "NET_OUT external HTTP")

    oM1.addEdge("ingress", "agent_core", "HTTP_POST", ["NONE"])
    oM1.addEdge("agent_core", "secrets_db", "DB_READ", ["Prompt_Only"])
    oM1.addEdge("agent_core", "egress_net", "NET_OUT", [])

    # 1. Exposed paths BFS
    aExposed = oM1.findExposedPaths(6)
    if len(aExposed) >= 2 {
        ? "[PASS] 1. findExposedPaths detected weak/ungated Z0->Z3 paths."
        nPassed++
    else
        ? "[FAIL] 1. findExposedPaths missed exposed paths."
    }

    # 2. Lethal Trifecta
    aTri = oM1.checkLethalTrifecta()
    if len(aTri) = 1 and aTri[1][:component] = "agent_core" {
        ? "[PASS] 2. checkLethalTrifecta detected agent_core bridging asset & egress."
        nPassed++
    else
        ? "[FAIL] 2. checkLethalTrifecta failed."
    }

    # 3. Blast Radius
    aBlast = oM1.blastRadius("agent_core")
    if len(aBlast) = 2 {
        ? "[PASS] 3. blastRadius returned both secrets_db and egress_net."
        nPassed++
    else
        ? "[FAIL] 3. blastRadius returned unexpected count: " + len(aBlast)
    }

    # 4. Runtime Drift (RUNTIME_SHADOW)
    bNew1 = oM1.recordRuntimeEdge("agent_core", "egress_net", "NET_OUT")
    bNew2 = oM1.recordRuntimeEdge("agent_core", "secrets_db", "SHADOW_SHELL_EXEC")
    aShadows = oM1.getShadowEdges()
    if bNew1 = false and bNew2 = true and len(aShadows) = 1 and aShadows[1][:origin] = "RUNTIME_SHADOW" {
        ? "[PASS] 4. recordRuntimeEdge flagged undocumented RUNTIME_SHADOW edge."
        nPassed++
    else
        ? "[FAIL] 4. recordRuntimeEdge failed."
    }

    # 5. simulateWhatIf non-mutation check
    nEdgesBefore = len(oM1.aEdges)
    oM1.addNode("admin_vault", "ASSET", 3, "CRITICAL", "Root vault")
    aSim = oM1.simulateWhatIf("ingress", "admin_vault", "DIRECT_READ", [])
    nEdgesAfter = len(oM1.aEdges)
    if aSim[:new_exposed_count] >= 1 and nEdgesBefore = nEdgesAfter {
        ? "[PASS] 5. simulateWhatIf evaluated risk without mutating graph."
        nPassed++
    else
        ? "[FAIL] 5. simulateWhatIf mutated graph or missed exposed path."
    }

    # 6. simulateWhatIf with unseen target node
    nNodesBefore = len(oM1.aNodes)
    aSimNew = oM1.simulateWhatIf("agent_core", "unseen_egress_net", "EGRESS", [])
    if aSimNew[:new_exposed_count] >= 1 and len(oM1.aNodes) = nNodesBefore and len(oM1.aEdges) = nEdgesBefore {
        ? "[PASS] 6. simulateWhatIf handled unseen target node and rolled back cleanly."
        nPassed++
    else
        ? "[FAIL] 6. simulateWhatIf unseen node test failed."
    }

    # 7. Intent-Capability Contracts & INTENT_VIOLATION on RUNTIME_SHADOW drift
    oM1.addNode("docs_svc", "COMPONENT", 1, "LOW", "Read-only docs")
    oM1.setIntentContract("docs_svc", ["HTTP_GET"], ["secrets_db"])
    oM1.recordRuntimeEdge("docs_svc", "secrets_db", "SQL_DUMP")
    aViol = oM1.checkIntentViolations()
    if len(aViol) >= 1 and aViol[1][:type] = "INTENT_VIOLATION" and aViol[1][:severity] = "CRITICAL" {
        ? "[PASS] 7. setIntentContract + recordRuntimeEdge detected CRITICAL INTENT_VIOLATION."
        nPassed++
    else
        ? "[FAIL] 7. Intent-Capability Contract violation test failed."
    }

    # 8. addEdge deduplication on repeated crawls
    nEdgesPre = len(oM1.aEdges)
    oM1.addEdge("ingress", "ep_api", "CRAWLED_GET", ["NONE"], "CRAWLED")
    oM1.addEdge("ingress", "ep_api", "CRAWLED_GET", ["NONE"], "CRAWLED")
    if len(oM1.aEdges) = nEdgesPre + 1 {
        ? "[PASS] 8. addEdge deduplicated repeated (from, to, relation) edges."
        nPassed++
    else
        ? "[FAIL] 8. addEdge created duplicate edges."
    }

    ? f"=== M1 Result: {nPassed}/{nTotal} Passed ==="
    if nPassed < nTotal { shutdown(1) }
}
