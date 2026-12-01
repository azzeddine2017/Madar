/*
* Project: MadarOpt - Industrial Decision Intelligence
* Module: Modeler - Generalized Two-Phase Simplex LP Solver
* Description: Textbook canonical Two-Phase Simplex algorithm for arbitrary
* continuous linear programming problems (minimization, maximization, equalities, inequalities).
*/

load "chronos.ring"

class OptSimplexSolver

    nMaxIterations = 5000
    nEpsilon       = 0.000001

    /*
    * Function: solve
    * Description: Solves an OptModel containing continuous linear constraints.
    * Inputs: oModel (OptModel instance)
    * Outputs: Solution Map (:status, :objective_value, :variables, :iterations, :latency_us)
    */
    func solve(oModel) {
        nStartNs = nanotime()

        aVars = oModel.aVariables
        aConstrs = oModel.aConstraints
        nN = len(aVars)
        nM = len(aConstrs)

        if nN = 0 or nM = 0 {
            return [
                :status          = OPT_ERROR,
                :objective_value = 0.0,
                :variables       = [],
                :message         = "Empty model"
            ]
        }

        # -------------------------------------------------------------
        # Step 1: Pre-process constraints & count slack/surplus/artificials
        # -------------------------------------------------------------
        aProcessedConstrs = []
        nSlacks = 0
        nSurplus = 0
        nArtificials = 0

        for nI = 1 to nM {
            cSense = aConstrs[nI].cSense
            nRHS = aConstrs[nI].nRHS
            aCoeffs = []
            for nJ = 1 to nN {
                nVal = 0.0
                if nJ <= len(aConstrs[nI].aCoefficients) {
                    nVal = aConstrs[nI].aCoefficients[nJ]
                }
                aCoeffs + nVal
            }

            if nRHS < 0.0 {
                nRHS = -1.0 * nRHS
                for nJ = 1 to nN {
                    aCoeffs[nJ] = -1.0 * aCoeffs[nJ]
                }
                if cSense = "<=" {
                    cSense = ">="
                elseif cSense = ">="
                    cSense = "<="
                }
            }

            if cSense = "<=" {
                nSlacks++
            elseif cSense = ">="
                nSurplus++
                nArtificials++
            else # "=="
                nArtificials++
            }

            aProcessedConstrs + [
                :coeffs = aCoeffs,
                :sense  = cSense,
                :rhs    = nRHS
            ]
        }

        nTotalVars = nN + nSlacks + nSurplus + nArtificials
        nRHSCol = nTotalVars + 1

        # Allocate RingTensor Tableau [(nM + 1) rows, (nTotalVars + 1) cols]
        # Uses in-core C/AVX2 double-precision storage & rank-1 GEMM pivoting
        tTableau = tensor([nM + 1, nRHSCol], "Float32")
        tensor_fill(tTableau, 0.0)

        # Setup Constraint Rows and Basis tracking
        aBasis = []
        nCurSlack = nN + 1
        nCurSurplus = nN + nSlacks + 1
        nCurArt = nN + nSlacks + nSurplus + 1

        for nI = 1 to nM {
            p = aProcessedConstrs[nI]
            for nJ = 1 to nN {
                if p[:coeffs][nJ] != 0.0 {
                    tensor_set(tTableau, nI, nJ, p[:coeffs][nJ])
                }
            }
            tensor_set(tTableau, nI, nRHSCol, p[:rhs])

            if p[:sense] = "<=" {
                tensor_set(tTableau, nI, nCurSlack, 1.0)
                aBasis + nCurSlack
                nCurSlack++
            elseif p[:sense] = ">="
                tensor_set(tTableau, nI, nCurSurplus, -1.0)
                nCurSurplus++
                tensor_set(tTableau, nI, nCurArt, 1.0)
                aBasis + nCurArt
                nCurArt++
            else # "=="
                tensor_set(tTableau, nI, nCurArt, 1.0)
                aBasis + nCurArt
                nCurArt++
            }
        }

        nIterations = 0
        nNonArtCols = nN + nSlacks + nSurplus

        # -------------------------------------------------------------
        # Step 2: Phase 1 (if artificial variables are present)
        # -------------------------------------------------------------
        if nArtificials > 0 {
            nArtStart = nN + nSlacks + nSurplus + 1
            nArtEnd   = nTotalVars

            # Phase 1 Objective: Minimize W = Sum(artificials).
            for nI = 1 to nM {
                if aBasis[nI] >= nArtStart and aBasis[nI] <= nArtEnd {
                    for nJ = 1 to nNonArtCols {
                        nCurObj = tensor_get(tTableau, nM + 1, nJ)
                        tensor_set(tTableau, nM + 1, nJ, nCurObj - tensor_get(tTableau, nI, nJ))
                    }
                    nCurRHS = tensor_get(tTableau, nM + 1, nRHSCol)
                    tensor_set(tTableau, nM + 1, nRHSCol, nCurRHS - tensor_get(tTableau, nI, nRHSCol))
                }
            }
            for nJ = nArtStart to nArtEnd {
                tensor_set(tTableau, nM + 1, nJ, 0.0)
            }

            # Simplex Pivots for Phase 1 (only non-artificial columns may enter)
            while nIterations < nMaxIterations {
                nIterations++
                nQ = selectEnteringCol(tTableau, nM + 1, nNonArtCols)
                if nQ = 0 {
                    exit
                }

                nP = selectLeavingRow(tTableau, nM, nQ, nRHSCol)
                if nP = 0 {
                    return [
                        :status          = OPT_INFEASIBLE,
                        :objective_value = 0.0,
                        :variables       = [],
                        :message         = "Phase 1 unbounded"
                    ]
                }

                tTableau = pivotTensor(tTableau, nP, nQ)
                aBasis[nP] = nQ
            }

            # Phase 1 feasibility check: optimal artificial sum must be 0
            nPhase1Val = fabs(tensor_get(tTableau, nM + 1, nRHSCol))
            if nPhase1Val > 0.0001 {
                return [
                    :status          = OPT_INFEASIBLE,
                    :objective_value = 0.0,
                    :variables       = [],
                    :iterations      = nIterations,
                    :message         = "Constraints are mutually contradictory (Infeasible)"
                ]
            }

            # Drive any remaining degenerate (0-valued) artificial variables out of the basis
            for nI = 1 to nM {
                if aBasis[nI] >= nArtStart and aBasis[nI] <= nArtEnd {
                    for nJ = 1 to nNonArtCols {
                        if fabs(tensor_get(tTableau, nI, nJ)) > nEpsilon {
                            tTableau = pivotTensor(tTableau, nI, nJ)
                            aBasis[nI] = nJ
                            exit
                        }
                    }
                }
            }
        }

        # -------------------------------------------------------------
        # Step 3: Phase 2 (Original Objective Optimization)
        # -------------------------------------------------------------
        aObjMin = []
        for nJ = 1 to nTotalVars {
            nC = 0.0
            if nJ <= nN and nJ <= len(oModel.aObjectiveCoeffs) {
                nC = 0.0 + oModel.aObjectiveCoeffs[nJ]
                if oModel.nObjectiveSense = OPT_MAXIMIZE {
                    nC = -1.0 * nC
                }
            }
            aObjMin + nC
        }

        # Compute initial canonical reduced costs: c_bar_j = c_j - sum(c_B * A_ij)
        for nJ = 1 to nNonArtCols {
            nSumCB_A = 0.0
            for nI = 1 to nM {
                nBasicVar = aBasis[nI]
                nCB = aObjMin[nBasicVar]
                if nCB != 0.0 {
                    nSumCB_A += (nCB * tensor_get(tTableau, nI, nJ))
                }
            }
            tensor_set(tTableau, nM + 1, nJ, aObjMin[nJ] - nSumCB_A)
        }

        # Compute initial objective value: Z_0 = sum(c_B * b_i)
        nInitZ = 0.0
        for nI = 1 to nM {
            nBasicVar = aBasis[nI]
            nCB = aObjMin[nBasicVar]
            if nCB != 0.0 {
                nInitZ += (nCB * tensor_get(tTableau, nI, nRHSCol))
            }
        }
        tensor_set(tTableau, nM + 1, nRHSCol, nInitZ)

        # Simplex Pivots for Phase 2
        while nIterations < nMaxIterations {
            nIterations++
            nQ = selectEnteringCol(tTableau, nM + 1, nNonArtCols)
            if nQ = 0 {
                exit
            }

            nP = selectLeavingRow(tTableau, nM, nQ, nRHSCol)
            if nP = 0 {
                return [
                    :status          = OPT_UNBOUNDED,
                    :objective_value = 0.0,
                    :variables       = [],
                    :iterations      = nIterations,
                    :message         = "Objective function is unbounded (tends to infinity)"
                ]
            }

            tTableau = pivotTensor(tTableau, nP, nQ)
            aBasis[nP] = nQ
        }

        # -------------------------------------------------------------
        # Step 4: Extract Optimal Solution & Metrics
        # -------------------------------------------------------------
        aVarVals = []
        for nJ = 1 to nN {
            aVarVals + 0.0
        }

        for nI = 1 to nM {
            nVarIdx = aBasis[nI]
            if nVarIdx <= nN {
                aVarVals[nVarIdx] = tensor_get(tTableau, nI, nRHSCol)
            }
        }

        # Objective value directly computed from decision variables
        nFinalZ = 0.0
        for nJ = 1 to nN {
            if nJ <= len(oModel.aObjectiveCoeffs) {
                nFinalZ += (oModel.aObjectiveCoeffs[nJ] * aVarVals[nJ])
            }
        }

        nElapsedUs = (nanotime() - nStartNs) / 1000.0

        return [
            :status          = OPT_OPTIMAL,
            :objective_value = nFinalZ,
            :variables       = aVarVals,
            :iterations      = nIterations,
            :latency_us      = nElapsedUs,
            :latency_ms      = nElapsedUs / 1000.0
        ]
    }

    private

    func selectEnteringCol(tTableau, nObjRow, nLimitCols) {
        nMinVal = -nEpsilon
        nBestCol = 0
        for nJ = 1 to nLimitCols {
            nVal = tensor_get(tTableau, nObjRow, nJ)
            if nVal < nMinVal {
                nMinVal = nVal
                nBestCol = nJ
            }
        }
        return nBestCol
    }

    func selectLeavingRow(tTableau, nRows, nCol, nRHSCol) {
        nMinRatio = 999999999999.0
        nBestRow = 0
        for nI = 1 to nRows {
            nEntry = tensor_get(tTableau, nI, nCol)
            if nEntry > nEpsilon {
                nRatio = tensor_get(tTableau, nI, nRHSCol) / nEntry
                if nRatio < nMinRatio {
                    nMinRatio = nRatio
                    nBestRow = nI
                }
            }
        }
        return nBestRow
    }

    /*
    * Function: pivotTensor
    * Description: Performs rank-1 outer product tableau elimination using RingTensor C/AVX2 GEMM.
    * T_new = T - (Col_Q_adj * Row_P_normalized)
    * Simultaneously normalizes pivot row P (by setting Col_Q_adj[P] = T[P,Q] - 1)
    * and eliminates pivot column Q from all other rows in one GEMM + SUB.
    */
    func pivotTensor(tTableau, nP, nQ) {
        aShape = tensor_shape(tTableau)
        nTotalRows = aShape[1]
        nPivotVal = tensor_get(tTableau, nP, nQ)

        tRowP = tensor_slice(tTableau, 1, nP, nP)
        tNormRow = tensor_scale(tRowP, 1.0 / nPivotVal)

        tColQ = tensor([nTotalRows, 1], "Float32")
        for nI = 1 to nTotalRows {
            tensor_set(tColQ, nI, 1, tensor_get(tTableau, nI, nQ))
        }
        tensor_set(tColQ, nP, 1, nPivotVal - 1.0)

        tOuter = tensor_matmul(tColQ, tNormRow)
        return tensor_sub(tTableau, tOuter)
    }
