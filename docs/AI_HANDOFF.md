# CarOBD — AI Handoff & Change Log

> Read this first if you are an AI continuing work on this repo.
> Last updated: 2026-10-18 (live OBD session on iPhone + Hyundai i20 N Line)

## Project

CarOBD — iOS OBD-II companion app. SwiftUI app target `CarOBDiOS`, core logic in
SwiftPM package `CarOBDCore` (`Sources/CarOBDCore/`). Vehicle: **Hyundai i20 N Line
1.0 T-GDI (gas)**. Adapter: cheap ELM327 BLE clone ("OBDII"/"VEEPEAK"-style).

- MCP diagnostics endpoint runs **inside the iOS app**: `http://<iphone-ip>:8765/mcp`
  (JSON-RPC 2.0, POST). No desktop MCP server exists.
- Codemagic builds `CarOBDCore` tests only; **the app UI target is never compiled
  on Codemagic** — syntax errors in `CarOBDApp/` only surface in Xcode.
- Full prior audit: `docs/AUDIT_2026-10-18.md` (committed).

## Build / verify

- `swift test` in `CarOBDCore/` — protocol/parsers only (187 tests).
- App code has **no automated compile check** — review diffs carefully.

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
