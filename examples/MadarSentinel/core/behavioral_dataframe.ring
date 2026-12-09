/*
* Module: core/behavioral_dataframe.ring
* Description: Tier 0 Behavioral & Timing Anomaly Analyzer.
*              Tracks per-session/per-IP request timestamps in a bounded
*              sliding window (with LRU/capacity eviction) and computes
*              inter-arrival mean & std using native C-backed RingTensor.
*/

class BehavioralAnalyzer {

    nWindowSize         = 16
    nMinSamples         = 5
    nMaxTrackedSessions = 4096
    nBurstMeanMs        = 25.0   # Mean inter-arrival < 25ms -> automated burst
    nRoboticStdMs       = 3.0    # Very low std dev (< 3ms) -> robotic cadence
    nDefaultBanSec      = 60     # Temporary IP ban TTL (seconds)
    nMaxBanCapSec       = 300    # Strict TTL cap (5 minutes)
    nMaxBannedIPs       = 4096   # Hard cap on banned IPs list
    aSessionWindows     = []     # [ [cKey, [nTs1, ...]], ... ]
    aBannedIPs          = []     # [ [cIP, nExpireNs], ... ]

    func init() {
    }

    /*
    * Function: isProtectedIP
    * Description: Enforces Security Invariant #2 (RFC 1918 private ranges and
    *              loopback 127.0.0.1 must never be auto-banned).
    */
    func isProtectedIP(cIP) {
        if not isstring(cIP) or len(cIP) = 0 { return true }
        if cIP = "127.0.0.1" or cIP = "::1" or cIP = "localhost" or
           cIP = "direct_client" or cIP = "anonymous" or cIP = "0.0.0.0" { return true }
        if left(cIP, 3) = "10." { return true }
        if left(cIP, 8) = "192.168." { return true }
        if left(cIP, 4) = "172." {
            aParts = split(cIP, ".")
            if len(aParts) >= 2 {
                nOct2 = 0 + aParts[2]
                if nOct2 >= 16 and nOct2 <= 31 { return true }
            }
        }
        return false
    }

    /*
    * Function: isBanned
    * Description: Checks if an IP currently has an active TTL ban.
    */
    func isBanned(cIP) {
        if isProtectedIP(cIP) { return false }
        nNow = nanotime()
        nLen = len(aBannedIPs)
        for i = nLen to 1 step -1 {
            if aBannedIPs[i][2] <= nNow {
                del(aBannedIPs, i)
            elseif aBannedIPs[i][1] = cIP
                return true
            }
        }
        return false
    }

    /*
    * Function: banIP
    * Description: Applies a bounded TTL ban to a non-protected external IP.
    */
    func banIP(cIP, nTtlSec = 60) {
        if isProtectedIP(cIP) { return false }
        if nTtlSec > nMaxBanCapSec { nTtlSec = nMaxBanCapSec }
        if nTtlSec <= 0 { nTtlSec = nDefaultBanSec }
        nExpireNs = nanotime() + (nTtlSec * 1000000000)
        for i = 1 to len(aBannedIPs) {
            if aBannedIPs[i][1] = cIP {
                aBannedIPs[i][2] = nExpireNs
                return true
            }
        }
        if len(aBannedIPs) >= nMaxBannedIPs {
            del(aBannedIPs, 1)
        }
        aBannedIPs + [cIP, nExpireNs]
        return true
    }

    /*
    * Function: recordIPAndSession
    * Description: Always tracks cIP independently of cSessionId so attackers
    *              cannot rotate session_id to reset rate/burst windows.
    */
    func recordIPAndSession(cIP, cSessionId, nTimestampNs = 0) {
        if nTimestampNs <= 0 { nTimestampNs = nanotime() }
        aResIP = recordAndAnalyze("ip:" + cIP, nTimestampNs)
        if aResIP[1] = true { return aResIP }
        if len(cSessionId) > 0 and cSessionId != cIP {
            return recordAndAnalyze("sess:" + cSessionId, nTimestampNs)
        }
        return aResIP
    }

    /*
    * Function: recordAndAnalyze
    * Description: Records a request timestamp (ns) for a session/IP key and
    *              evaluates timing variance via RingTensor C-SIMD primitives.
    * Inputs: cKey (String), nTimestampNs (Number, optional; 0 = nanotime())
    * Outputs: List [bAnomalous, cReason, nMeanMs, nStdMs]
    */
    func recordAndAnalyze(cKey, nTimestampNs = 0) {
        if nTimestampNs <= 0 {
            nTimestampNs = nanotime()
        }

        aWindow = getOrCreateWindow(cKey)
        aWindow + nTimestampNs
        if len(aWindow) > nWindowSize {
            del(aWindow, 1)
        }
        updateWindow(cKey, aWindow)

        nCount = len(aWindow)
        if nCount < nMinSamples {
            return [false, "INSUFFICIENT_SAMPLES", 0.0, 0.0]
        }

        aDeltas = []
        for i = 2 to nCount {
            nDeltaMs = (aWindow[i] - aWindow[i - 1]) / 1000000.0
            if nDeltaMs < 0 { nDeltaMs = 0.0 }
            aDeltas + nDeltaMs
        }

        # Native C-accelerated Float32 RingTensor for mean & variance
        tDeltas = tensor_from_list(aDeltas, "Float32")
        nMean   = tensor_mean(tDeltas)

        tMean   = tensor_from_list(buildConstList(len(aDeltas), nMean), "Float32")
        tDiff   = tDeltas - tMean
        tSq     = tDiff * tDiff
        nStd    = sqrt(tensor_mean(tSq))

        if nMean < nBurstMeanMs {
            return [true, "AUTOMATED_BURST", nMean, nStd]
        }
        if nStd < nRoboticStdMs and nMean < 500.0 {
            return [true, "ROBOTIC_CADENCE", nMean, nStd]
        }
        return [false, "HUMAN_NORMAL", nMean, nStd]
    }

    private

    func buildConstList(nLen, nVal) {
        aOut = []
        for i = 1 to nLen {
            aOut + nVal
        }
        return aOut
    }

    func getOrCreateWindow(cKey) {
        for aEntry in aSessionWindows {
            if aEntry[1] = cKey {
                return aEntry[2]
            }
        }
        # Bounded capacity eviction (FIFO) to prevent memory exhaustion
        if len(aSessionWindows) >= nMaxTrackedSessions {
            del(aSessionWindows, 1)
        }
        aNew = []
        aSessionWindows + [cKey, aNew]
        return aNew
    }

    func updateWindow(cKey, aWindow) {
        nTotal = len(aSessionWindows)
        for i = 1 to nTotal {
            if aSessionWindows[i][1] = cKey {
                aSessionWindows[i][2] = aWindow
                return
            }
        }
    }
}
