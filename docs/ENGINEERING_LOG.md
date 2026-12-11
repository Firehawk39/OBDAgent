# OBDAgent / CarOBD — Engineering Log & Living Knowledge Base

> **For every new chat / AI session:** Read this file at the start of a task to understand the vehicle hardware, past root-cause fixes, and active architecture. Update this file whenever you ship a meaningful feature or fix a verified bug, following the **Smart Curation Rules** below.

---

## Smart Curation Rules (What to Keep vs. Skip)

### ✅ DO Document
1. **New Features & Architectural Changes**: Concise summary, exact file paths, symbol names, and user-facing behavior.
2. **Verified Root-Cause Bug Fixes**: Symptom → Root Cause → Fix → Affected files.
3. **Confirmed Vehicle / Hardware / Protocol Facts**: Verified ECU headers, supported PID bitmaps, negative responses (`7F xx xx`), and adapter quirks (e.g., `ELM327 v2.1` clone behavior).
4. **Build, Target & Schema Changes**: `project.yml`, `Info.plist`, `AppSettings` keys, and MCP payload additions.

### ❌ DO NOT Document
1. **Transient Session Noise**: Temporary LAN IPs (`.9`, `.15`, `.17`), one-off `fetch failed` errors, or aborted commands.
2. **Unverified Speculation**: Guesses that weren't confirmed by code or live device/car output, or failed experiments that were reverted.
3. **Trivial Edits & Duplicates**: Whitespace/typo fixes, or duplicate entries for an already-documented bug (update the existing entry instead).
4. **Raw Log/Hex Dumps**: Store the decoded summary and only the minimal identifying signature (e.g. `BE3EA813`), never multi-page raw dumps.

### 🔄 Maintenance Rule
- Keep entries **reverse-chronological** (newest at the top).
- If a feature is later removed or replaced (e.g., HUD removal), **update/strike or remove** stale details rather than leaving contradictory docs.

---

## Verified Vehicle & Hardware Baseline

- **Vehicle**: Hyundai i20 1.0 T-GDI (BI3/BC3), VIN `MALBK511LNM124134`
- **OBD-II Protocol**: ISO 15765-4 CAN (11-bit, 500 kbps) (`ATSP6`)
- **Adapter**: Generic `ELM327 v2.1` clone (high command latency ~40–80ms/cmd)
- **Active ECUs**:
  - `7E0` → `7E8` (`ECM-EngineControl`, Part `3910304BV0`, Cal ID `TBI30I600F000L0A`):
    - **39 Mode 01 PIDs**: `0100` (`BE3EA813`), `0120` (`A005B011`), `0140` (`FED08C00`)
    - **Mode 09 (`0900` → `55400000`)**: `02` (VIN), `04` (Cal ID), `06` (CVN), `08` (IPT), `0A` (ECU Name)
  - `7E1` → `7E9` (`TCM / iMT Clutch`, Part `95441-26AG0`):
    - **7 Mode 01 PIDs**: `01, 0C, 20, 30, 31, 40, 41`
    - **Mode 09 (`0900` → `14400000`)**: `04, 06, 0A`
- **Confirmed Unsupported / Unreachable**:
  - `01A6` (Standard OBD-II Odometer): Returns `7E9 03 7F 01 12` (sub-function not supported). Dashboard odometer falls back to `effectiveOdometerKm` (custom PID → fuel log / `manualOdometerKm` → `15000` km default).
  - `7D1` (ABS), `7C6` (Cluster/IPC), `7A0` (BCM/TPMS), `7D4` (MDPS), `7B3` (FATC): No response on standard pins 6 & 14 via `ELM327 v2.1` (likely behind Central Gateway / separate CAN bus).

---

## Changelog & Verified Fixes

### 2026-12-11 21:23 IST — Hero/Secondary Fast Lane + Adapter Latency Tuning (source-only, not build-validated) — author: OpenCode AI agent
- **Symptom**: Cockpit updates at ~5–6s / ~10s; a single adapter FIFO let slow custom + tier reads starve RPM/speed/throttle; fast Mode 01 requests asked for too many PIDs; unanswered custom PIDs held the adapter too long.
- **Changes**:
  - `ELM327Session.swift`: `AdapterCommandPermit` `.latency` + `.bulk` queues, `.latency` preempts already-queued `.bulk`; `queryMode01Batch` `chunkSize = 3`, `.timeout` per-PID retry, retry only missing PIDs, batch-level `.notConnected` / cancellation stops; cancellation checked inside individual reads; adaptive timeout `2×p95`, `0.6–2.0s`, starts `0.8s`; `queryCustomPIDs(requestTimeoutSeconds:)` disables retries when short timeout supplied.
  - `CarOBDApp.swift`: hero `[RPM 0x0C, speed 0x0D, throttle 0x11]` every fast cycle; remaining fast + demanded PIDs every 2nd cycle; total `maxFastLanePIDs = 6`; only `polledThisCycle` can be cleared/marked errored; fast total-cap + hero fallback; `.latency` passed; custom `0.8s` no retry; slow `0.8s/0.4s`; `fastFallbackRequestTimeout = 0.4`; `demandedCustomTickInterval = 3`.
  - `CarOBDCoreTests.swift`: adaptive timeout test updated `1.2s/0.8s → 0.8s/0.6s`.
  - Docs: `AI_HANDOFF.md`, `COCKPIT_THROTTLE_SUPPORTING_DATA.md`.
- **Measured baseline (before)**: fast p50 ~10.6s; p95 ~15.4s; clean adapter single PIDs ~0.15–0.19s; clean 3-PID batches ~0.2s; 4+ PID batches time out; `22E001` ~0.61s.
- **Predicted, not measured after**: rebuilt app + same `stop_polling` sweep required. No Swift/Xcode on this Windows host; no compile/test; no hardware verification. Actual hero/secondary Hz must be measured; do not claim 5 Hz from source alone.
- **Hardware limits remain**: ~0.15–0.19s per CAN round-trip; 4+ PID batches unreliable on this ELM327 clone; in-flight `.bulk` is not preempted; `.latency` only preempts queued work.

### 2026-12-10 14:30 IST — Smart Sensor Polling (Visible-Sensors-Only) + Header-Switch Latency Fix — author: Devin
- **Symptom**: Severe live-value lag vs. Car Scanner on ELM327 v2.1 clone; user requested Car Scanner-style polling of only on-screen sensors.
- **Changes** (full revert notes in `common.md` §5):
  - `ELM327Session.swift`: `ATFCSD`/`ATFCSM1` sent once per session (`flowControlDataConfigured`); only `ATFCSH<hdr>` per header switch (4→2 round-trips).
  - `CarOBDApp.swift`: `customServiceStride` (custom group every other tick when `lastPollCycleMs > 350`); `SensorPollDemand` + `sensorDemand` + `reportSensorDemand`; `coreStandardPollIDs` always-on set; poll-loop filtering of secondary std PIDs and `eligibleCustom`.
  - `DashboardView.swift`: `reportSensorDemand()` per `selectedPage` (pages 0–3) + `.onAppear`/`.onDisappear`/`.onChange` reporting; `ChartMetricOption.requiredStandardIDs`.
  - `AppSettingsAndUnits.swift` + `SettingsAndToolsView.swift`: `smartSensorPolling` setting (default ON) + Settings toggle.
- **Behavior**: Only visible dashboard sensors + core calc/trip inputs poll every cycle; off-screen sensors age to stale. Recording CSV or setting OFF → poll all. Non-Live tabs → core set only.
- **Status**: Implemented; NOT build-validated (Windows host) — pending Codemagic build + on-device MCP metrics check.

### 2026-12-10 — Live Polling Latency Fix (Header-Switch & Custom-Queue Throttling) — author: Devin
- **Symptom**: Severe live-value lag after connecting to the ELM327 v2.1 clone; Car Scanner on the same adapter updated smoothly.
- **Root causes**:
  1. `ELM327Session.setTargetECUUnlocked` sent `ATSH` + `ATFCSH` + `ATFCSD` + `ATFCSM1` (4 round-trips) on every ECU header switch; with custom PIDs spanning `7E0`/`7E1`/`7C6`, the fast Mode 01 batch paid this tax nearly every cycle.
  2. The dashboard loop serviced one custom PID group every tick, stretching slow-adapter cycles to ~600ms–1s and halving fast-value publish rate.
- **Fix**:
  - `ELM327Session.swift`: `ATFCSD`/`ATFCSM1` are global adapter settings — now sent once per session via `flowControlDataConfigured` (reset on `disconnect()`, `initialize()`, and return to default header). Only `ATFCSH<hdr>` is re-sent per header switch (4→2 round-trips).
  - `CarOBDApp.swift`: custom group service is skipped on alternating ticks when `lastPollCycleMs > 350` (`customServiceStride`); fast Mode 01 publishes ~2× more often on slow clones.
- **Status**: Implemented; pending on-device validation via MCP diagnostics (`priority_response_ms`, `priority_interval_ms`, `full_cycle_ms`).

### 2026-12-08 — Multi-ECU PID/RPM Fix, Native iPad Support, Enterprise Logging & Dashboard UX
- **39 ECM PIDs & Live RPM Fix (`ELM327Session.swift`)**
  - *Root cause*: Broadcasting Mode 01 (`7DF`) allowed `7E9` (TCM) to reply first with `7F 01 12` or its 7-PID bitmap, shadowing `7E8` (ECM) and breaking `batchMode01` / RPM (`010C`) updates.
  - *Fix*: `scanSupportedMode01PIDs()` now queries `7E0` then `7E1` (with `7DF` fallback) and restores `7DF`; `queryMode01Batch()` and `querySingleMode01()` default to `header: "7E0"`.
- **Native iPhone + iPad Pro 12.9" Support (`project.yml`, `Info.plist`)**
  - *Root cause*: `TARGETED_DEVICE_FAMILY: "1"` and `UIDeviceFamily: [1]` forced iPad Pro 12.9" to run in iPhone simulation mode.
  - *Fix*: Updated to `TARGETED_DEVICE_FAMILY: "1,2"`, `UIDeviceFamily: [1, 2]`, `UIRequiresFullScreen: false`, and added `UISupportedInterfaceOrientations~ipad`.
- **Landscape / Screen-Tier & Top Gap Fix (`ContentView.swift`, `DashboardView.swift`)**
  - *Root cause*: `verticalSizeClass == .compact` is `false` on iPad and some wide layouts, hiding the top `Live / Trip / Fuel / Care / Vehicle` pill and leaving status-bar/navigation-bar gaps.
  - *Fix*: Replaced with geometry-driven `isWide` (`verticalSizeClass == .compact || geo.size.width > geo.size.height`), applied `.statusBar(hidden: isWide)`, and added `.navigationBarHidden(isWide)` on sub-tab `NavigationView`s.
- **Complete HUD Removal (`ContentView.swift`, `DashboardView.swift`, `SettingsAndToolsView.swift`, `AppSettingsAndUnits.swift`)**
  - Removed the `HUD` header button, `.scaleEffect(y: -1)` flip, HUD Settings toggle, and `AppSettings.hudMirrored`.
- **Light ↔ Dark Theme Re-Render Fix & Editable `Custom` Dashboard (`ContentView.swift`, `DashboardView.swift`, `DashboardCanvasAndThemes.swift`)**
  - *Root cause*: `CSTheme.isLight` was a non-observed `static var`, so toggling Sun/Moon didn't redraw tile backgrounds.
  - *Fix*: Added `.preferredColorScheme(vm.useLightTheme ? .light : .dark)` and `.id(vm.useLightTheme)` on `ContentView`; kept `pageSwitcherBar` visible in landscape; updated `FreeformDashboardCanvas` to use `GeometryReader` bounds, show min/max on `digitalCard`, and render polyline graphs for `sparkline`.
- **Enterprise Logging & UI Telemetry over MCP (`AppLogger.swift`, `MCPHttpServer.swift`, `CarOBDApp.swift`)**
  - Added thread-safe 1,500-entry ring buffer `AppLogger.shared` (`APP`, `UI`, `NET`, `OBD`, `SCAN`, `POLL`, `DIAG`, `MCP`, `TRIP`, `REC`, `CARE`, `SAFETY`) + `ui_layout` metrics (`viewport`, `screen_bounds_pt`, `screen_native_px`, `screen_scale`, `safe_area_*`, `is_wide`, `vertical_size_class`, `active_tab`) exposed via `carobd_get_logs` and `carobd_run_health_check`.
