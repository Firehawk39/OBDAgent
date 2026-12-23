# CarOBD iOS — Golden Implementation Plan (Cline + Local Qwen/Gemma)

**Date:** 2026-12-22  
**Target:** Fix every verified gap uncovered from the `2026-12-22` Faridabad ↔ Vasundhara round trip (`MID: 93.6 km, 14.6 km/L, 03:04 h`), Car Scanner IPA CSV comparison, and backup export audit.  
**Execution Rig (`gru` — `192.168.1.18`):** `RTX 3080 Ti (12 GB)` + `RTX 3060 (12 GB)` = **24 GB VRAM** | `Ryzen 5 3600` | `46 GiB RAM` | `PM9C1b Gen4 NVMe` | `Ollama 0.40.25` (`OLLAMA_SCHED_SPREAD=1`, `OLLAMA_FLASH_ATTENTION=1`, persistent `/root/.nv`)  
**Recommended Runtime:** **`gemma4:26b` (`18.73 GB`, 100% VRAM @ ~108–113 tok/s) with `OLLAMA_CONTEXT_LENGTH=32768` (32K)**. Do **not** push `gemma4:26b` to 64K FP16 or KV cache will spill past 24 GB VRAM and tank speed. If using **`qwen4:latest` (`36.98 GB`, 57% GPU / 43% RAM @ ~46.3 tok/s)**, 32K–64K fits comfortably in `46 GiB` RAM, but **32K + 1 phase per Cline task** is still faster and sharper.

> **Instructions for Cline (Local Qwen / Gemma):**
> - Execute **ONE phase at a time** (start a fresh Cline task per phase if using 32K context).
> - **ONLY** edit the exact files listed in that phase.
> - **DO NOT** refactor, rename, reformat, or delete unrelated code.
> - **DO NOT** touch `TripDetailView.swift`, `OBDDataCardView.swift`, `MaintenanceStore.swift`, or `CarOBDApp.swift`'s `effectiveOdometerKm` (those fixes are already done).
> - Copy `FIND` → `REPLACE` blocks verbatim.
> - After each phase, summarize the exact diff in ≤ 5 lines and stop.

---

## Already Completed (Do NOT Re-do)
- `MaintenanceStore.load(from:)` returns `[]` on fresh install (no seeded Care items).
- `OBDViewModel.effectiveOdometerKm` returns `max(0, manualOdometerKm)` (no `15000` fallback).
- `OBDDataCardView.swift` restored `Label("OBD Data", ...)` header and changed throttle empty fallback `100` → `0`.
- `TripDetailView.swift` removed `Top Speed` / `Max RPM` tiles and added `(\(formatDuration(trip.durationSeconds)))` in `heroHeader`.

---

## Phase 1 — `ActiveTripTracker` Accuracy Fixes (`TripLogbookStore.swift`)
**File:** `CarOBDiOS/Sources/CarOBDCore/Protocol/TripLogbookStore.swift`  
**Fixes:**
1. **Carry forward last valid Coolant & Throttle** instead of writing `0` (fixes the 19.2% bogus `0 °C` / `0 %` samples seen in Trip #0).
2. **Exclude long parked gaps from `drivingSeconds` and `avgSpeedKmh`** (fixes `276.4 min` / `15.0 km/h` vs MID `184 min` / `30.5 km/h`).
3. **Add a 2.5 m altitude deadband** to stop flat-road GPS jitter accumulating `+953.1 m` elevation gain.

### Edit 1A — Add carried-forward state properties
**FIND:**
```swift
    private var lastAcceptedRPM: Double?
    private var pendingPeakSpeed: Double?
    private var pendingPeakRPM: Double?
```
**REPLACE:**
```swift
    private var lastAcceptedRPM: Double?
    private var lastAcceptedCoolantC: Double?
    private var lastAcceptedThrottlePct: Double?
    private var pendingPeakSpeed: Double?
    private var pendingPeakRPM: Double?
```

### Edit 1B — Add 2.5 m deadband to `elevationGainMeters`
**FIND:**
```swift
        if let alt = altitudeMeters {
            if let prevAlt = lastAltitude, alt > prevAlt && (alt - prevAlt) < 50.0 {
                elevationGainMeters += (alt - prevAlt)
            }
            lastAltitude = alt
        }
```
**REPLACE:**
```swift
        if let alt = altitudeMeters, alt.isFinite {
            if let prevAlt = lastAltitude {
                let delta = alt - prevAlt
                if delta >= 2.5 && delta < 50.0 {
                    elevationGainMeters += delta
                    lastAltitude = alt
                } else if delta <= -2.5 {
                    lastAltitude = alt
                }
            } else {
                lastAltitude = alt
            }
        }
```

### Edit 1C — Carry forward Coolant & Throttle (do not write `0` on missing ticks)
**FIND:**
```swift
            let validCoolant = coolantC.flatMap { ($0.isFinite && $0 >= -40.0 && $0 <= 145.0) ? $0 : nil }
            let validThrottle = throttlePct.flatMap { ($0.isFinite && $0 >= 0.0 && $0 <= 100.0) ? $0 : nil }
            let offsetSec = max(0, timestamp.timeIntervalSince(start))

            if shouldSample {
                if telemetryPoints.count >= 1800 {
                    compactTelemetryPointsPreservingPeaks()
                }
                telemetryPoints.append(TripTelemetryPoint(
                    timeOffsetSec: offsetSec,
                    speedKmh: speed,
                    rpm: sanitizedRPM ?? 0,
                    throttlePct: validThrottle ?? 0,
                    coolantC: validCoolant ?? 0
                ))
                lastTelemetrySampleTime = timestamp
            } else if isNewPeak, let lastIdx = telemetryPoints.indices.last {
                let prev = telemetryPoints[lastIdx]
                telemetryPoints[lastIdx] = TripTelemetryPoint(
                    timeOffsetSec: offsetSec,
                    speedKmh: max(prev.speedKmh, speed),
                    rpm: max(prev.rpm, sanitizedRPM ?? 0),
                    throttlePct: max(prev.throttlePct, validThrottle ?? 0),
                    coolantC: max(prev.coolantC, validCoolant ?? 0)
                )
            }
```
**REPLACE:**
```swift
            if let c = coolantC, c.isFinite, c >= -40.0, c <= 145.0 {
                lastAcceptedCoolantC = c
            }
            if let t = throttlePct, t.isFinite, t >= 0.0, t <= 100.0 {
                lastAcceptedThrottlePct = t
            }
            let effectiveCoolant = lastAcceptedCoolantC ?? 0
            let effectiveThrottle = lastAcceptedThrottlePct ?? 0
            let offsetSec = max(0, timestamp.timeIntervalSince(start))

            if shouldSample {
                if telemetryPoints.count >= 1800 {
                    compactTelemetryPointsPreservingPeaks()
                }
                telemetryPoints.append(TripTelemetryPoint(
                    timeOffsetSec: offsetSec,
                    speedKmh: speed,
                    rpm: sanitizedRPM ?? 0,
                    throttlePct: effectiveThrottle,
                    coolantC: effectiveCoolant
                ))
                lastTelemetrySampleTime = timestamp
            } else if isNewPeak, let lastIdx = telemetryPoints.indices.last {
                let prev = telemetryPoints[lastIdx]
                telemetryPoints[lastIdx] = TripTelemetryPoint(
                    timeOffsetSec: offsetSec,
                    speedKmh: max(prev.speedKmh, speed),
                    rpm: max(prev.rpm, sanitizedRPM ?? 0),
                    throttlePct: max(prev.throttlePct, effectiveThrottle),
                    coolantC: max(prev.coolantC, effectiveCoolant)
                )
            }
```

### Edit 1D — Compute `avgSpeedKmh` from active driving+idle time (not parked wall time)
**FIND:**
```swift
        let totalSecs = max(1.0, timestamp.timeIntervalSince(start))
        let avgSpd = distanceKm / (totalSecs / 3600.0)
```
**REPLACE:**
```swift
        let activeSecs = drivingSeconds + idleSeconds
        let avgDenomSecs = activeSecs >= 1.0 ? activeSecs : max(1.0, timestamp.timeIntervalSince(start))
        let avgSpd = distanceKm / (avgDenomSecs / 3600.0)
```

---

## Phase 2 — Widen `fuelCalibrationFactor` Clamp (`AppSettingsAndUnits.swift`)
**File:** `CarOBDiOS/Sources/CarOBDCore/Protocol/AppSettingsAndUnits.swift`  
**Why:** Today's MID implied `6.41 L` vs App `5.16 L` → ratio `1.243×`. Current clamp `[0.85, 1.15]` cannot reach `1.243×`.

### Edit 2A — Update comment & clamp to `[0.75, 1.35]`
**FIND:**
```swift
    /// Fuel calibration multiplier (0.85...1.15) used to match the car's factory MID.
    public var fuelCalibrationFactor: Double = 1.0
```
**REPLACE:**
```swift
    /// Fuel calibration multiplier (0.75...1.35) used to match the car's factory MID.
    public var fuelCalibrationFactor: Double = 1.0
```

**FIND:**
```swift
        fuelCalibrationFactor = try c.decodeIfPresent(Double.self, forKey: .fuelCalibrationFactor) ?? 1.0
        fuelCalibrationFactor = min(max(fuelCalibrationFactor, 0.85), 1.15)
```
**REPLACE:**
```swift
        fuelCalibrationFactor = try c.decodeIfPresent(Double.self, forKey: .fuelCalibrationFactor) ?? 1.0
        fuelCalibrationFactor = min(max(fuelCalibrationFactor, 0.75), 1.35)
```

### Edit 2B — Update Settings Slider (`SettingsAndToolsView.swift`)
**File:** `CarOBDiOS/Sources/CarOBDApp/SettingsAndToolsView.swift`  
**FIND:**
```swift
                                set: { v in vm.updateSettings { $0.fuelCalibrationFactor = min(max(v, 0.85), 1.15) } }
                            ),
                            in: 0.85...1.15,
                            step: 0.01
                        )
                        Text("Scales fuel flow rate (L/h) to match the car's MID. Raise toward 1.15x if km/L reads high vs the cluster, lower toward 0.85x if km/L reads low. 1.00x uses the empirical model.")
```
**REPLACE:**
```swift
                                set: { v in vm.updateSettings { $0.fuelCalibrationFactor = min(max(v, 0.75), 1.35) } }
                            ),
                            in: 0.75...1.35,
                            step: 0.01
                        )
                        Text("Scales fuel flow rate (L/h) to match the car's MID. Raise toward 1.35x if km/L reads high vs the cluster, lower toward 0.75x if km/L reads low. 1.00x uses the empirical model.")
```

### Edit 2C — Update Unit Test (`CarOBDCoreTests.swift`)
**File:** `CarOBDiOS/Tests/CarOBDCoreTests/CarOBDCoreTests.swift`  
**FIND:**
```swift
        XCTAssertEqual(high.fuelCalibrationFactor, 1.15, accuracy: 1e-9)

        let lowJSON = Data(#"{"fuelCalibrationFactor": 0.1}"#.utf8)
        let low = try JSONDecoder().decode(AppSettings.self, from: lowJSON)
        XCTAssertEqual(low.fuelCalibrationFactor, 0.85, accuracy: 1e-9)
```
**REPLACE:**
```swift
        XCTAssertEqual(high.fuelCalibrationFactor, 1.35, accuracy: 1e-9)

        let lowJSON = Data(#"{"fuelCalibrationFactor": 0.1}"#.utf8)
        let low = try JSONDecoder().decode(AppSettings.self, from: lowJSON)
        XCTAssertEqual(low.fuelCalibrationFactor, 0.75, accuracy: 1e-9)
```

> **Note:** Do NOT blind search-and-replace `0.85` / `1.15` globally — those numbers are also used for UI opacity and spring damping in unrelated files.

---

## Phase 3 — Auto-Record All Sensors With Trips & Persist CSV Access (`CarOBDApp.swift`)
**File:** `CarOBDiOS/Sources/CarOBDApp/CarOBDApp.swift`  
**Why:** Currently flipping **Record All Sensors** does nothing unless you separately tap **Start Recording**. Also `lastCSVURL` is lost on cold start.

### Edit 3A — Auto-start CSV recording when `startTrip()` is called (if `settings.recordAllSensors` is on)
**FIND:**
```swift
        AppLogger.shared.info(.app, "Trip started (gpsEnabled=\(gpsEnabled), auth=\(gpsManager.authorizationStatus.rawValue), bg=\(settings.backgroundLoggingEnabled))")
        activeTrip.start(at: Date(), startPlace: "Start")
```
**REPLACE:**
```swift
        AppLogger.shared.info(.app, "Trip started (gpsEnabled=\(gpsEnabled), auth=\(gpsManager.authorizationStatus.rawValue), bg=\(settings.backgroundLoggingEnabled))")
        if settings.recordAllSensors && !isRecordingCSV {
            startCSVRecording()
        }
        activeTrip.start(at: Date(), startPlace: "Start")
```

### Edit 3B — Auto-stop & save CSV recording when `finishAndSaveTrip()` is called
**FIND:**
```swift
        guard activeTrip.isActive else { return }
        let lastCoord = gpsManager.latestCoordinate
```
**REPLACE:**
```swift
        guard activeTrip.isActive else { return }
        if isRecordingCSV && settings.recordAllSensors {
            stopCSVRecording()
        }
        let lastCoord = gpsManager.latestCoordinate
```

### Edit 3C — Expose a helper to list saved CSV/GPX files from Documents
Add right below `exportTelemetryCSVFileURL()` in `CarOBDApp.swift`:
```swift
    func savedRecordingURLs() -> [URL] {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let candidates = [docs, docs.appendingPathComponent("CarOBD/Recordings", isDirectory: true)]
        var urls: [URL] = []
        for dir in candidates {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            urls.append(contentsOf: items.filter {
                let ext = $0.pathExtension.lowercased()
                return ext == "csv" || ext == "gpx"
            })
        }
        return urls.sorted {
            let d1 = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let d2 = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return d1 > d2
        }
    }
```

---

## Phase 4 — Show Saved CSV/GPX Recordings in UI (`DiagnosticsAndToolsViews.swift`)
**File:** `CarOBDiOS/Sources/CarOBDApp/DiagnosticsAndToolsViews.swift`  
**Why:** Even after restarting the app, users must be able to share past CSV/GPX files without losing them.

### Edit 4A — Add a "Saved Recordings" section right after the `if let gpxURL = vm.lastGPXURL` block (line ~739)
**FIND:**
```swift
                        if let gpxURL = vm.lastGPXURL {
                            Button("Share GPX (\(gpxURL.lastPathComponent))") {
                                shareURL = gpxURL
                                showShare = true
                            }
                            .font(CSTheme.textFont(size: 13, weight: .semibold))
                            .foregroundColor(CSTheme.cyanAccent)
                        }
                    }
                    .padding(12)
                    .csCard()
```
**REPLACE:**
```swift
                        if let gpxURL = vm.lastGPXURL {
                            Button("Share GPX (\(gpxURL.lastPathComponent))") {
                                shareURL = gpxURL
                                showShare = true
                            }
                            .font(CSTheme.textFont(size: 13, weight: .semibold))
                            .foregroundColor(CSTheme.cyanAccent)
                        }
                        let pastFiles = vm.savedRecordingURLs()
                        if !pastFiles.isEmpty {
                            Divider()
                            Text("Saved Recordings (\(pastFiles.count))")
                                .font(CSTheme.textFont(size: 12, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)
                            ForEach(pastFiles.prefix(15), id: \.path) { fileURL in
                                Button("Share \(fileURL.lastPathComponent)") {
                                    shareURL = fileURL
                                    showShare = true
                                }
                                .font(CSTheme.textFont(size: 12.5, weight: .medium))
                                .foregroundColor(CSTheme.cyanAccent)
                                .lineLimit(1)
                            }
                        }
                    }
                    .padding(12)
                    .csCard()
```

---

## Phase 5 — Expose Documents Folder in iOS Files App (Xcode Target Setting)
In Xcode → `CarOBDiOS` target → **Info** tab (or `Info.plist`), add:
- `UIFileSharingEnabled` = `YES` (*Application supports iTunes file sharing*)
- `LSSupportsOpeningDocumentsInPlace` = `YES` (*Supports opening documents in place*)

This makes every saved CSV, GPX, and JSON backup directly accessible in **iPhone → Files → On My iPhone → OBDAgent**.

---

## Phase 6 — Respect `isImperial` in `OBDDataCardView` (Small Polish)
**Files:** `CarOBDiOS/Sources/CarOBDApp/OBDDataCardView.swift` and `CarOBDiOS/Sources/CarOBDApp/TripDetailView.swift`
1. Add `var isImperial: Bool = false` property to `OBDDataCardView`.
2. In `seriesValues(for: 0)`, multiply speed by `isImperial ? 0.621371 : 1.0`.
3. In `fallbackPeak(for: 0)`, multiply `trip.maxSpeedKmh` by `isImperial ? 0.621371 : 1.0`.
4. In `channelUnit(for: 0)`, return `isImperial ? "mph" : "km/h"`.
5. In `TripDetailView.swift`, pass `isImperial: isImperial` to both `OBDDataCardView(...)` calls.

---

## Phase 7 — Verification (Run on Mac / Xcode)
1. `cd CarOBDiOS && swift test`
2. Verify all unit tests pass (including updated `testFuelCalibrationFactorClampsOnDecode`).
3. Fresh-install on iPhone (delete old app first) and confirm:
   - 0 trips, 0 care items, 0 km odometer.
   - Start a short test drive with **Record All Sensors** ON → verify CSV is auto-created and appears under **Saved Recordings**.
   - Trip Details shows `OBD Data` header, duration in parentheses, no `Top Speed` / `Max RPM` tiles, matching peaks, and no bogus `0 °C` coolant drops.
