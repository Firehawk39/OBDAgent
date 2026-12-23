# CarOBD iOS — Xcode 27.2 Build Fix Plan (`gemma4:26b` / Cline)

**Date:** 2026-12-24  
**Error:** Codemagic Step 4 (`Build unsigned arm64 iOS 15+ app`) exited with status `65` — **only 1 file failed** (`CarOBDCore` built cleanly).  
**Rig:** `gru` (`192.168.1.18`), `gemma4:26b`, `OLLAMA_CONTEXT_LENGTH=32768`.

> **Rules for Cline (`gemma4:26b`):**
> - Edit **ONLY** `CarOBDiOS/Sources/CarOBDApp/OBDDataCardView.swift`.
> - **DO NOT** touch any other file or fix compiler warnings.
> - Apply the exact `FIND` → `REPLACE` block below verbatim.
> - Summarize the diff in ≤ 3 lines and stop.

---

## Root Cause
In Xcode 27.2, SwiftUI's `@ViewBuilder` parses the `if / else if / else` statement inside `var body: some View` (lines 20–26 of `OBDDataCardView.swift`) as a `View` branch instead of a local `Double` assignment, causing:
```text
error: type '()' cannot conform to 'View' [#ProtocolTypeNonConformance]
```
Moving that calculation into a self-executing closure `let maxV: Double = { ... }()` keeps `var body` strictly declarative and fixes all 3 error lines at once.

---

## Single Edit — `OBDDataCardView.swift`
**File:** `CarOBDiOS/Sources/CarOBDApp/OBDDataCardView.swift`

**FIND:**
```swift
        let maxV: Double
        if vals.isEmpty {
            maxV = peakFallback
        } else if selectedChannel == 0 || selectedChannel == 1 || selectedChannel == 3 {
            maxV = max(vals.max() ?? 0, peakFallback)
        } else {
            maxV = vals.max() ?? peakFallback
        }
```

**REPLACE:**
```swift
        let maxV: Double = {
            if vals.isEmpty {
                return peakFallback
            } else if selectedChannel == 0 || selectedChannel == 1 || selectedChannel == 3 {
                return max(vals.max() ?? 0, peakFallback)
            } else {
                return vals.max() ?? peakFallback
            }
        }()
```

---

## Verification (After Edit)
1. Commit and push to `origin/main` (this build is on Codemagic / macOS).
2. Re-run Step 4 (`xcodebuild build ...`).
3. Confirm the 3 `OBDDataCardView.swift` errors are gone and the unsigned `.app` builds cleanly.
