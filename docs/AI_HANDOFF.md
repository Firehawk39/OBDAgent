# CarOBD — AI Handoff & Change Log

> Read this first if you are an AI continuing work on this repo.
> Last updated: 2026-12-10 (Phase 1 + Phase 2 + Phase 4, uncommitted)

## Changes made 2026-12-10 — PLAN_FACTORY_GRADE Phase 4 "factory feel" (uncommitted, NOT compile-verified locally)

**No Swift/Xcode toolchain on this Windows machine.** Core changes are covered
by XCTest files that should run on Codemagic/macOS. The repo Codemagic workflow
`ios-unsigned-ipa` runs XcodeGen, `xcodebuild test -scheme CarOBDCoreTests`
(`CarOBDCore` tests), `xcodebuild build -scheme OBDAgent -configuration Release`
(app compile), and unsigned IPA packaging. Local checks here were structural
only; a green Codemagic run would confirm compilation + `CarOBDCore` tests, not
SE1 runtime feel or Instruments numbers.

1. **Two-plane telemetry** (`CarOBDApp.swift`): raw `liveValues` /
   `customValues` / `*History` / `tripComputer` / `accelTimer` / `activeTrip` /
   `calculatedSnapshot` / `obdSnapshot` / per-cycle timings are **no longer
   `@Published`**. A `ReadoutGate` coalesces a published `uiLiveValues` /
   `uiCustomValues` / `ui*History` snapshot at ≤10 Hz via `flushReadouts()`,
   called at the end of both poll lanes and the on-demand PID paths. Views read
   the `ui*` names. This removes whole-dashboard invalidation at link rate.
   `mcpGetDiagnostics` now reports `readout_publish_interval_ms`,
   `readout_publish_dropped`, snapshot counts, and `connection_stage`.
2. **Geometry motion** (`GaugeMotionEngine.swift`, `AppTheme.swift`,
   `GaugeMotion.swift`): critically damped `SpringChannel` (fixed 1/240 s
   sub-steps, slew clamp, exact snap) drives the radial arc on a
   display-linked `TimelineView(.animation(...))` + `Canvas`. Numeric text is
   outside the timeline and never animates. Per-tile Canvas only redraws the
   arc path; `Path.addArc` replaced per-frame polylines. `isActive` pauses
   offscreen pages; `scenePhase` pauses backgrounded clocks. Reduce Motion
   snaps. **No 30 Hz / Low Power / thermal frame cap** — deliberately removed
   from the plan.
3. **N-track and bar fills** use ~0.30–0.34 s critically damped springs
   (`DashboardView`, `AppTheme`) instead of 0.12–0.22 s ease-outs that finished
   before the next poll and read as freeze-then-jump.
4. **Staged connect** (`ConnectionStage.swift` in Core + `ConnectionStageView`,
   `ContentView`): deterministic `.bluetoothConnecting → .pidCacheHit /
   .pidScan → .ecuProbe → .vinFetch → .live` with per-step checklist and a
   monotonic progress fraction. `.relinking(attempt:)` and `.failed(stage:)`
   are first-class stages. Tested in `ConnectionStageTests`.
5. **Core tests added**: `RingBufferTests`, `TelemetryReadoutTests`,
   `GaugeMotionTests`, `ConnectionStageTests`.

**Not done / verify:** app target build, on-device SE1 frame timing, and the
Instruments protocol in `docs/PHASE4_FACTORY_FEEL_PLAN.md` §9.6. Historic note:
histories remain 60-point arrays instead of `RingBuffer` instances to avoid
churning existing consumers; the ring buffer is implemented and tested.

## Changes made 2026-12-10 — PLAN_FACTORY_GRADE Phase 2 (uncommitted, NOT yet compile/test verified)

Phase 2 BLE/transport resilience. **No Swift toolchain on this machine — changes
were made carefully but could not be `swift test`-compiled; verify in Xcode.**

1. **Watchdog classification** (`CarOBDApp.swift`, `ELM327Session.swift`): before
   forcing a reconnect after 5 dead fast cycles + slow-lane silence, probe
   `isAdapterResponsive()` (read-only `ATI`). Adapter answering + bus silent →
   `linkFailureKind = .noVehicleData`, **no reconnect** (car unplugged / ignition
   off); adapter unresponsive → `scheduleRelink(reason:)`. `@Published
   isRelinking / relinkAttempts / relinkReason / relinkBackoffMs / linkFailureKind
   / lastDisconnectReason`. Fixed 120 s cooldown replaced; lane-local reset removed.
2. **Reconnect backoff** (`ReconnectBackoff.swift`, tested in
   `ReconnectBackoffTests.swift`): exponential 5 s → 10 s → 20 s … cap 300 s;
   reset on successful connect / clean disconnect. `scheduleRelink()` cancels any
   pending retry, disconnects `preserveTelemetry: true`, reconnects with backoff;
   telemetry is preserved across re-link (gauges hold last reading, snap back on
   first good cycle); `clearTelemetryState()` only on fresh/manual connect or
   clean disconnect. `connect(preserveTelemetry:)` / `disconnect(preserveTelemetry:
   keepRelinking:)`. Watchdog + BLE/Wi-Fi unexpected-disconnect + failed re-link
   attempts all funnel through `scheduleRelink`. Re-link state exposed in MCP
   `carobd_get_diagnostics` (`is_relinking`, `relink_attempts`, `relink_backoff_ms`,
   `relink_reason`, `last_disconnect_reason`, `link_failure_kind`, `no_vehicle_data`).
3. **Keepalive** (`ELM327Session.sendTesterPresentIfDue`, `AdapterCommandPermit`):
   app session profile sets `testerPresentCommand 3E00`, `testerPresentHeader 7E0`,
   `testerPresentIntervalSeconds 2`. `sendTesterPresentIfDue` uses `tryAcquire`
   (skip rather than queue when an adapter transaction holds the permit), caps
   request timeout at 0.3 s, only stamps `lastTesterPresentAt` on success, logs
   missed pings. `AdapterCommandPermit.isHeld` added.
4. **BLE robustness** (`BLETransport.swift`):
   - Bounded receive buffer (8192); overflow resets buffer, requests resync, fails
     current response instead of completing on corrupt data; bounded streaming buffer.
   - Non-ASCII bytes in chunks are dropped instead of discarding whole chunks.
   - Before a command, if `needsResync`, send bare CR, drain ~50 ms, clear buffer;
     `needsResync` set on timeout / overflow / disconnect; buffer cleared on disconnect.
   - BLE scan timeout (12 s) so `connect()` can't hang; `connect()` on an
     already-connected transport returns immediately.
   - `didDisconnectPeripheral` fires `onUnexpectedDisconnect` only when
     `self.peripheral === peripheral` (i.e. unexpected drop, not clean `disconnect()`).
5. **WiFi robustness** (`WiFiTransport.swift`): receive loop honors `timeout`;
   per-chunk timeout; bounded buffer; lossy non-ASCII filtering; on
   timeout/overflow/error `conn.cancel()`, `isConnected=false`,
   `onUnexpectedDisconnect`; `.failed`/`.cancelled` after ready mark disconnected
   and notify; app wires Wi-Fi `onUnexpectedDisconnect`.
6. **Scanner** (`ContentView.swift`): Scan button checks `!vm.isConnected`;
   auto-scan on connect sheet already gated. **Re-link banner** overlay on
   `ContentView` (re-linking attempts/reason/retry timing + Cancel; "Adapter OK —
   no vehicle data" for `.noVehicleData`).

NOT done in Phase 2 as written; verify on device listed in PLAN_FACTORY_GRADE
Phase 2 + Phase 6. WiFi pending-chunk timeout uses `TaskGroup` racing
`NWConnection.receive` + sleep; on timeout `conn.cancel()` — **must verify no
double-resume / no dropped chunks** with a stalled socket on macOS/iOS.

## Changes made 2026-12-10 — PLAN_FACTORY_GRADE Phase 1 (uncommitted)

Per `docs/PLAN_FACTORY_GRADE.md` Phase 1 (polling pipeline split + adaptive
interval). All in `CarOBDApp/CarOBDApp.swift` + `CarOBDCore/Protocol/ELM327Session.swift`.

1. **Two polling lanes** — `toggleDashboardPolling()` now starts
   `startFastPollingLane()` + `startSlowPollingLane()` tasks sharing
   `dashboardPollingGeneration`. Fast lane: profile fast-tier Mode-01 PIDs only,
   publishes liveValues/snapshot/histories/calc engine/trip/CSV/drive-timer and
   owns `sendTesterPresentIfDue` + watchdog. Slow lane (~`max(300, 2×pollingIntervalMs)`
   tick): tiered secondary Mode-01 (prefix 6/tick) + one custom PID group/tick.
   The `customServiceStride` hack is gone — slow work can't stretch fast cycles.
   Session actor's `commandPermit` serializes adapter transactions between lanes.
2. **Priority preemption** — `SensorPollDemand.standardIDs` now joins the fast
   lane (bounded by `maxFastLanePIDs = 18`); demanded *custom* PIDs poll every
   slow tick (`intervalTicks = 1`) instead of entering the fast lane (non-7E0
   headers would thrash ATSH/ATFCSH per request).
3. **Adaptive interval** — fast lane tracks `strainedStreak`/`calmStreak`;
   cycles > `max(3×pollingIntervalMs, 900ms)` for 3 straight widen sleep to
   `cycleMs + 150` (cap 2500ms), recovering after 5 calm cycles. Healthy ~300ms
   clone cycles never trigger it.
4. **Fast request timeout** — `queryMode01Batch`/`querySingleMode01` accept
   `requestTimeoutSeconds`; fast lane passes 0.3s (was profile default 3s).
   On `OBDTransportError.timeout`/`.notConnected` the batch aborts remaining
   chunks instead of falling back to per-PID retries — dead links fail fast.
5. **Watchdog rework** — fires only when fast lane is empty 5 cycles AND slow
   lane silent >5s (`lastSlowLaneDataAt`); 120s cooldown unchanged.
6. **Diagnostics** — `lastSlowCycleMs` published; fast-cycle p50/p95 tracked
   (`fastCycleSamples`, Phase 0 telemetry); MCP diagnostics report
   `fast_poll_cycle_ms`, `fast_cycle_p50_ms`, `fast_cycle_p95_ms`,
   `slow_poll_cycle_ms` (kept `full_poll_cycle_ms` alias).
7. **ATMA monitor probe (measurement, not adoption)** — new
   `OBDStreamTransport` protocol + `BLETransport` streaming mode
   (`streamLineHandler`, `setStreamingMode`, `writeRawByte`) and
   `ELM327Session.collectMonitorSample(duration:)`. MCP action
   `carobd_control_monitoring` → `monitor_probe` (value=seconds, 1–10).
   Holds the command permit for the whole sample so lanes can't abort it;
   aborts via bare-space `writeRawByte` then resyncs with `ATI`.

**ATMA correction (verified vs ELM327 datasheet):** `ATMA` is *passive*
monitor-all — it prints every bus message until ANY RS232 char aborts it;
it does NOT queue/repeat requests and cannot be used while polling. So it
cannot accelerate gauges; it only tells us whether the bus broadcasts
useful traffic and whether the clone implements it. The request/response
polling pipeline above IS the fastest this adapter class allows.

NOT done: Phase 2 BLE resilience, Phase 4 gauge animation.

**Verify on device:** fast cycle <500ms, slow cycle ~300ms+, gauges update at
fast cadence, MCP `carobd_get_diagnostics` shows both cycle times + p50/p95,
watchdog still reconnects on adapter pull. Run `monitor_probe` at the car to
see if the clone streams ATMA traffic (expect `line_count: 0` or bus noise —
either result is informative).

## Project

CarOBD — iOS OBD-II companion app. SwiftUI app target `CarOBDiOS`, core logic in
SwiftPM package `CarOBDCore` (`Sources/CarOBDCore/`). Vehicle: **Hyundai i20 N Line
1.0 T-GDI (gas)**. Adapter: cheap ELM327 BLE clone ("OBDII"/"VEEPEAK"-style).

- MCP diagnostics endpoint runs **inside the iOS app**: `http://<iphone-ip>:8765/mcp`
  (JSON-RPC 2.0, POST). No desktop MCP server exists.
- Codemagic `ios-unsigned-ipa` runs `xcodebuild test -scheme CarOBDCoreTests`
  and `xcodebuild build -scheme OBDAgent -configuration Release`, plus unsigned
  IPA packaging. Check `codemagic.yaml`. Not a device verification workflow.
- Full prior audit: `docs/AUDIT_2026-10-18.md` (committed).

## Build / verify

- Codemagic `ios-unsigned-ipa` runs `CarOBDCoreTests` + Release `OBDAgent`
  app build; see `codemagic.yaml`.
- Locally `swift test` can test `CarOBDCore` only when a Swift/Xcode toolchain
  is available; app target checks need Xcode + XcodeGen or Codemagic.

## Changes made 2026-10-18 (all uncommitted at time of writing)

### Critical

1. **BUG-7 dead dashboard** — `scanSupportedMode01PIDs()` (ELM327Session.swift):
   the first `0100` bitmask query is eaten right after `ATSH`/`ATFCSH` adapter
   setup → whole PID 0x01–0x20 range hidden for the session. **Fix:** each
   bitmask query now retries up to 3× (150 ms backoff). Verified live: rescan via
   MCP `scan_pids` went 22 → 39 supported PIDs.
2. **BUG-8 stale values** — `CarOBDApp.swift`: new `clearTelemetryState()` wipes
   `liveValues`, `customValues`, `calculatedValues`, histories, `latestECUProbe`
   on connect AND disconnect. Poll loop now *removes* unanswered PIDs from
   `liveValues`/`customValues`/`calculatedValues` each cycle instead of keeping
   stale ones. Custom PID batch has same removal for `customValues`.
3. **BUG-1 MCP desync** — `mcpQueryOBD` (CarOBDApp.swift): only read-only AT
   commands allowed (`ATRV/ATI/AT@1/ATDPN/ATDP/ATH/ATL/ATS/ATV/ATDP`); everything
   else AT-prefixed is blocked. `ATBD` (baud setter) explicitly removed after
   audit. Non-AT commands rely on `OBDSafetyGuard` + new MCP-level block of
   Mode 04/05/08 in `MCPHttpServer.swift` (active test commands).

### Watchdog / resilience (new)

4. **Connection watchdog** — polling loop counts cycles where ALL lanes
   (fast std, secondary std, custom batch) return empty. After **5 consecutive
   dead cycles** (and 120 s cooldown) it calls `disconnect()` +
   `connectSelectedAdapter()`. Mitigates measured 1.5–15 s BLE stalls.
5. **PID-set cache** — supported Mode-01 PIDs persisted in UserDefaults
   (`CarOBD.SupportedMode01PIDs.v1`). Connect uses cache instantly, then
   background-rescans and self-corrects. Eliminates BUG-7 exposure on reconnect
   and speeds connect by ~2–4 s.

### UI fixes

6. **BUG-11 tab taps** — removed `matchedGeometryEffect` "pill" from tab labels
  (ContentView.swift); it broke hit-testing → 7–8 taps needed. Plain selection
  background now.
7. **BUG-9 missing icons** — Cockpit `dial.high.fill`→`speedometer`, Track
  `flag.checkered`→`flag.fill` (SF Symbols not on user's iOS).
8. **BUG-10 swipe** — Charts page + Custom-canvas page embedded ScrollViews
  swallowed TabView page-swipe. Shared `pageSwipeGesture` (horizontal-dominant
  DragGesture) applied via `.simultaneousGesture` on both pages.
9. **BUG-2 fake sparklines** — `WRAreaSparkTile` (AppTheme.swift) now shows
  "No data" when <2 samples instead of a synthetic waveform.
10. **BUG-3 wrong label** — Intake tile no longer falls back to
    `coolantHistory` (DashboardView.swift).
11. **Boost rename** — "Manifold" tile → "Boost"; Air widget first bar changed
    from duplicate boost to **MAP absolute kPa**. `pressureUnit` default → psi.
12. **BUG-12 chart overlay** — coolant chart no longer overlays oil-temp trace.
13. **Phantom temps** — PID "Engine oil temperature for variable oil pump"
    (decodes −273.15 °C unsupported) excluded everywhere via single helper
    `engineOilTempPID()` in CarOBDApp.swift (3 call sites).
14. **BUG-6 timestamp** — snapshot always uses `Date()`.
15. **BUG-5 silent AT fails** — `try?` on adapter state commands now logs
    warnings (ELM327Session.swift `applyAdapterSpeedProfile`, `applyPIDHeaders`).
16. **BUG-4 Mode 06** — `0600` added to query list; sparse/non-9-byte ECU
    frames now logged raw (ELM327Session.swift) instead of silently 0.
17. **Settings migration** — `pressureUnitMigrated` flag flips kPa→psi once.

## Known hardware limits (i20 N Line, NOT app bugs)

- **Fuel level PID 0x2F → NO DATA** — cluster ECU `7C6` doesn't respond through
  gateway. Fuel-rate PIDs 0x5E/0x10 unsupported → all `CALC_*` fuel metrics
  read 0. Fix needs manufacturer PID research (Hyundai pack).
- **Battery 11.1 V resting** — weak battery browns out the adapter → random
  multi-second BLE stalls. Charge battery first.
- **Throttle PID 0x11 wanders engine-off** — DBW self-test + resting position,
  real ECU behavior. `0x49` accelerator responds instantly.
- **LTFT +10.9 %** at idle — recheck warm; possible vacuum leak if persistent.
- Poll cycles measured 4–8 s during degradation (should be ~500 ms).

## Car-specific notes (user's actual car)

- **Vehicle: Hyundai i20 N Line 1.0 T-GDI, iMT (manual), BI3 engine — NOT the
  BC3 diesel i20 N.** i20 N was never sold in India.
- BI3 pack (`Hyundai_i20_1.0_Turbo_BI3_BC3.json`) is the correct pack and
  already sorts first in `availablePacks()` → it is the auto-loaded default.
- **2026-10-18: pruned all 11 `[TCM] [DCT]` PIDs** (Header `7E1`) from the BI3
  pack — the car is iMT, no DCT exists; they only wasted poll slots returning
  NO DATA. Pack now 27 PIDs (26 ECM `7E0` + 1 cluster `7C6` fuel level).
- The BC3 pack remains in Resources for other variants but is unused.

## Fuel/cluster research findings (web, 2026-10-18)

Sources: Pelican Tuning i20 parameter DB, canair Hyundai module map,
navyansh1 CAR-OBD-Dashboard-AI hyundai.py, OBD Lens i20N profile.

- **`22 E0 07` on `7E0` (ECM) = "Fuel level input"** — Pelican documents it
  for Hyundai i20 (2021+): 16-bit **little-endian**, ÷10 → **liters**.
  HUGE: the ECM responds through the gateway, unlike cluster `7C6`.
  CAVEAT: current `CustomPIDDefinition` decoder is big-endian-oriented —
  verify LE support before adding; wrong endianness = garbage value.
- **`7C6` → response is `7CE`** (request+8), not `7C7`. If the app/adapter
  filters responses by `7C7`, cluster replies may be silently dropped —
  CHECK receive filtering before concluding the cluster is dead.
- **"Tester needed for 2008–2020, 2022–2026"** (Pelican) — 2022+ i20 may
  require extended diagnostic session (`10 03`) before cluster/DID reads.
  The app never sends `1003` during normal polling — this could be THE
  reason `7C6` is silent. TEST: `ATSH 7C6` → `1003` → `22B002`.
- Cluster DID candidates on `7C6`: `22B001`–`B005`, `B00C` (odometer km,
  fuel litres/%, trip data). `22B002` ÷2 = liters (Pelican) — catalog
  currently decodes ÷2 as % — RECHECK formula: Pelican says liters.
- `770` = Integrated Gateway & Power Module (IGPM) — worth probing for
  gateway-proxied cluster data.
- `22F190` = VIN (already used), `22BC01`–`BC0A` on `770`.

## Known remaining gaps (not yet fixed)

- ~~**BLE disconnect propagation**~~ **FIXED**: `BLETransport` gained
  `onUnexpectedDisconnect` callback (fires on `didDisconnectPeripheral`,
  skipped on clean `disconnect()`). `connectBLE()` wires it to
  `OBDViewModel.disconnect()` on MainActor — pulling the adapter now drops
  the session instantly instead of polling a dead link.
- **Adapter re-scan on appear**: BLE scanner starts scanning whenever connect
  views appear even if already connected — cosmetic confusion. NOT YET FIXED;
  gate `scanner.startScanning` calls in ContentView on `!vm.isConnected`.
- Fuel PIDs: see hardware limits.
- `fastSlowTiering` is decode-compat only; tiering math lives in the poll loop.

## MCP quick reference (via curl to phone)

```
curl -s -X POST http://<ip>:8765/mcp -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"carobd_control_monitoring","arguments":{"action":"start_polling","profile":"fast"}}}'
```
Tools: `carobd_get_status`, `carobd_get_live_pids`, `carobd_read_dtcs`,
`carobd_query_obd`, `carobd_get_diagnostics`, `carobd_get_logs`,
`carobd_run_health_check`, `carobd_control_monitoring`.
