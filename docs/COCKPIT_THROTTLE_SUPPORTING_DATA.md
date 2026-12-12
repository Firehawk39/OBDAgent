# Cockpit Throttle Supporting Data

**Report written:** `2026-12-10T20:06:40Z` (UTC)
**Capture type:** successful read-only samples from this session; not a complete current snapshot
**Source:** read-only MCP checks against the CarOBD app at `http://192.168.1.9:8765/mcp`
**App server:** `carobd-ios`, version `1.3`, reported on an earlier successful check
**Related checklist:** `docs/CAR_SESSION_CHECKLIST.md` → **Cockpit Throttle — Focused Checklist**
**Related source checklist:** repository inspection of `ContentView`, `DashboardView`, `CarOBDApp`, `ELM327Session`, `PIDRegistry`, and `AppTheme`
**Scope:** diagnostic evidence only; no DTC clearing, actuator commands, ECU coding, calibration, or vehicle writes.

> **Implementation update (2026-12-12):** the displayed `Throttle` is now sourced from accelerator pedal `0x49` (`STD_49`). `STD_11` / Throttle Position is no longer scheduled for the dashboard; it is registered only for optional full-recording scope (`recordAllSensors=true` while CSV recording, or `smartSensorPolling=false`). Everything below is the preserved 2026-12-10 capture and is not a statement of current wiring.

## Bottom line

- The app was connected and reported `Connected • 39 PIDs • 2 ECUs`.
- Adapter response included `ELM327 v2.1`.
- Vehicle pack was `Hyundai_i20_1.0_Turbo_BI3_BC3`.
- `supported_mode01_pids` contains `11`; supported count was `39`, registered count `42` at capture time (now `31` after the PID purge described below).
- `supported_mode01_pids` list:
  `01, 03, 04, 05, 06, 07, 0B, 0C, 0D, 0E, 0F, 11, 13, 15, 1C, 1F, 20, 21, 23, 2E, 30, 31, 33, 34, 3C, 40, 41, 42, 43, 44, 45, 46, 47, 49, 4A, 4C, 51, 55, 56`.
- `STD_11` / **Throttle Position** was `error`, not `fresh`; no current throttle value was available in `carobd_get_live_pids`.
- `STD_11` appears in `snapshot_error_values`.
- `dtc_count=0` in the status check; this does not prove physical hardware is healthy.
- Raw `carobd_query_obd` command `0111` returned at least one valid response. Successful reads were intermittent while normal polling was saturated; a later `0111` read timed out in my check.
- No physical pedal sweep, Cockpit screenshot, vehicle-specific hardware inspection, or full in-car checklist run was performed.
- No VIN or secrets are included in this file.

## PID purge applied after this report

The source now omits PIDs that the Hyundai i20 1.0 T-GDI (BI3) ECM does not support, or that cannot be read through this ELM327 adapter.

Standard Mode 01 definitions removed from `PIDRegistry.standardPIDs`:

| PID | Name | Reason |
|---|---|---|
| `0x10` | MAF Air Flow | Not in the car's 39 supported Mode 01 PIDs; speed-density engine |
| `0x24` | Wide-range O2 equivalence ratio | Not supported; `0x44` is the supported lambda PID |
| `0x2C` | Commanded EGR | Not supported; gasoline engine has no EGR PID |
| `0x2F` | Fuel Tank Level | Returns NO DATA; cluster `7C6` does not respond |
| `0x5B` | Hybrid Battery Pack Remaining Life | Not a hybrid vehicle |
| `0x5C` | Engine Oil Temperature | Not supported as a standard PID; oil temp comes from `22E001` |
| `0x5D` | Fuel Injection Timing | Not supported |
| `0x5E` | Engine Fuel Rate | Not supported; fuel rate is calculated |
| `0x61` | Driver's Demand Engine Percent Torque | Not supported |
| `0x62` | Actual Engine Percent Torque | Not supported |
| `0x63` | Engine Reference Torque | Not supported |

Custom-pack entries removed from both `Hyundai_i20_1.0_Turbo_BI3_BC3.json` and `Hyundai_i20_N_iMT_BC3.json`:

- `[ECM] Engine oil temperature for variable oil pump` — decoded the phantom `-273.15 °C` sentinel.
- `[ECM] Engine oil pressure for variable oil pump` — same unsupported feature set.
- `[ECM] Variable oil pump solenoid output signal` — same unsupported feature set.
- `[ECM] Intake boost throttle valve - actual` — observed `unavailable`.
- `[ECM] Intake boost throttle valve - desired` — observed `unavailable`.
- `[DASH] Fuel Level` — cluster `7C6` did not respond; the pack now contains only `7E0` ECM PIDs.

Result: **31 registered standard sensor PIDs** and **21 custom PIDs per pack**. The runtime support scan can still report 39 Mode 01 PIDs because that count includes status, monitor, bitmask, and fuel-type PIDs that are not numeric sensors.

## Raw response received for PID `0x11`

Observed unspaced response:

```text
7E803411128
```

Spaced form:

```text
7E8 03 41 11 28
```

Decode:

| Field | Value | Meaning |
|---|---:|---|
| `7E8` | response header | ECM response for request header `7E0` |
| `03` | `3` | three payload bytes follow |
| `41` | positive response SID | response to Mode 01 |
| `11` | PID `0x11` | Throttle Position |
| `28` | raw `0x28 = 40` | throttle percentage data byte |

Throttle formula from `PIDRegistry`:

```text
throttle_percent = raw * 100 / 255
```

For raw `0x28` / decimal `40`, throttle percentage is about **`15.69%`**.

The `0x41 0x11 <value>` sequence inside the response confirms PID `0x11` responded; it does not by itself prove Cockpit accepted or rendered the value.

## App status snapshot

From `carobd_get_status`:

```json
{
  "adapter": "ATZ\r\r\rELM327 v2.1\r\r>",
  "connected": true,
  "dtc_count": 0,
  "status": "Connected • 39 PIDs • 2 ECUs",
  "vehicle_pack": "Hyundai_i20_1.0_Turbo_BI3_BC3"
}
```

`carobd_get_diagnostics` fields checked included:

- `connection_stage=live`
- `connection_stage_progress=1`
- `ecu_discovery_complete=true`
- `session_profile=hyundai.i20.bc3.elm327BLE`
- `session_transport=ELM327`
- `supported_mode01_count=39`
- `supported_mode01_pids` includes `11`
- `snapshot_generation`, `snapshot_error_values`, `snapshot_stale_values`, `snapshot_unavailable_values`
- `fast_poll_cycle_ms`, `fast_cycle_p50_ms`, `fast_cycle_p95_ms`
- `priority_poll_ms`, `priority_update_interval_ms`
- `last_disconnect_reason`, `link_failure_kind`, `no_vehicle_data`, `is_relinking`
- `batchMode01`, `profile`, `slow_poll_cycle_ms`, `full_poll_cycle_ms`

Observed diagnostic values:

| Field | Value |
|---|---:|
| `link_failure_kind` | `none` |
| `no_vehicle_data` | `false` |
| `is_relinking` | `false` |
| `last_disconnect_reason` | empty |
| `fast_poll_cycle_ms` | `543` at first check; about `720` in later checks |
| `fast_cycle_p50_ms` | about `721` |
| `fast_cycle_p95_ms` | about `781` |
| `priority_poll_ms` | about `539` at first check; about `718` later |
| `priority_update_interval_ms` | about `543` at first check; about `720` later |
| `slow_poll_cycle_ms` | `539` at first check; `2` in a later health check after slow-lane timing reset/update |
| `batchMode01` | `true` |
| `profile` | `Fast (ATAT2 + 100ms)` |

`carobd_run_health_check` observed:

- **Adapter Connection:** pass, connected ELM327.
- **Zero-Risk Safety Guard:** pass, `safeReadOnlyMode=true`.
- **Polling & Latency:** warn; `fast_poll_cycle_ms` around `720`, `priority_response_ms` around `718`, `priority_update_interval_ms` around `720`, `batchMode01=true`.
- **Standard Mode 01 PIDs:** pass; `39 supported / 42 registered` at time of check (now `39` ECU PIDs, `31` registered numeric sensors after the purge).
- **Hyundai i20 Custom PIDs:** pass; custom PIDs responding, `10 live / 27 loaded` at time of check (now `21` loaded after the purge).
- **ECU Probe Coverage:** pass; `7E0`, `7E1` online.
- Recommendation: check adapter timing and background request load.

`carobd_get_live_pids` values observed outside the Cockpit throttle check included:

- `Intake Air Temp=19`
- `Control Module Voltage=11.775`
- `OBD Module Voltage (V)=11.775`
- `Commanded Equivalence Ratio=1.999969482421875`
- `[ECM] Battery voltage=11.716235294117649`
- `[ECM] Battery voltage at IGN on=11.648117647058823`
- `[ECM] Engine oil temperature=18.75`
- `[ECM] Engine oil temperature for variable oil pump=-273.14999999999998` (unrelated / unsupported sensor; not Cockpit throttle)
- Many calculated/fuel/trip values were `0`; those zeros do **not** prove vehicle condition.

Relevant unavailable/error sensor keys observed:

- `STD_11` — Throttle Position — `error`
- `STD_0C` — Engine RPM — `error`
- `STD_0D` — Vehicle Speed — `error`
- `STD_04` — Engine Load — `error`
- `STD_0B` — Intake Manifold Pressure — `error`
- `STD_49` — Accelerator Pedal Pos D — `error`
- `Relative Throttle Pos` — `unavailable`
- `Absolute throttle position B` — `unavailable`
- `Absolute pedal position E` — `unavailable`
- `Commanded Throttle Actuator` — `unavailable`
- `[ECM] Intake boost throttle valve - actual` — `unavailable`
- `[ECM] Intake boost throttle valve - desired` — `unavailable`
- Other unavailable keys shown by app included `STD_2C`, `STD_5B`, `STD_5C`, `STD_5E`, `STD_61`, `STD_62`, `STD_10`, `STD_24`, `STD_63`, `STD_5D`, `STD_2F`, etc. Most of those unsupported definitions have now been purged; see the purge section above. Their absence must not be interpreted as a vehicle fault without a fresh query.

`carobd_get_logs` fields checked:

- `app_log`
- `session_trace`
- `terminal_log`
- `service_log`
- `ui_layout`
- `snapshot_generation`
- `snapshot_committed_at`
- `snapshot_value_count`
- `log_stats`
- `is_recording_csv`
- `recorded_sample_count`
- `last_csv_file`
- `last_gpx_file`
- `imported_logs`
- `coding_backups_count`

Current `ui_layout` at a check was:

```json
{
  "active_tab": "Vehicle",
  "is_wide": true,
  "vertical_size_class": "regular",
  "screen_bounds_pt": "320x568",
  "screen_native_px": "640x1136",
  "screen_scale": 2,
  "viewport_width_pt": 1114,
  "viewport_height_pt": 459,
  "safe_area_top_pt": 0,
  "safe_area_leading_pt": 38,
  "safe_area_trailing_pt": 38,
  "safe_area_bottom_pt": 21
}
```

MCP can report `active_tab`, layout, current snapshot/logs, and diagnostic state; my check was not proof that Cockpit itself was open on screen.

## Relevant ECU probe results

| Header | Name | Response | Detail |
|---|---|---|---|
| `7E0` | ECM (Engine 1.0 T-GDI) | yes | `Part: 3910304BV0` |
| `7E1` | TCM / iMT Clutch | yes | `Part: 95441-26AG0` |
| `7D1` | ABS / ESC / VSM | no | No response |
| `7C6` | Cluster (IPC) | no | No response |
| `7A0` | BCM / SJB / TPMS | no | No response |
| `7D4` | MDPS (Power Steering) | no | No response |
| `7B3` | FATC (Climate Control) | no | No response |

## Relevant polling log excerpts

Repeated live log lines included:

```text
Mode01 batch 01040B0C0D1149 aborted: transport unavailable
fast=... backoff=0ms priority=... interval=... cycle=... std=0/6 rpm=nil
```

The requested batch `01040B0C0D1149` contains six PIDs when supplied, including `0x11`:

```text
0x04 Engine Load
0x0B Intake Manifold Pressure
0x0C Engine RPM
0x0D Vehicle Speed
0x11 Throttle Position
0x49 Accelerator Pedal Pos D
```

Because `0x11` is listed as `.fast`, Cockpit `reportSensorDemand` includes `0x11`, and supported PIDs include `11`, scheduling source checks did not reveal a missing Cockpit subscription. The live check could not verify runtime `sensorDemand`, `fastStandardToPoll`, `fastStdVals`, or `settings.smartSensorPolling` because MCP does not expose those fields.

`transport unavailable` in this app’s `queryMode01Batch` corresponds to `.timeout`, `.notConnected`, or cancellation; the log does not say which one occurred. It does not mean PID `0x11` was rejected by the ECU. `STD_11=error` reflects no accepted current value in the app, not a measured throttle angle of zero.

Successful session-trace examples outside the failed Cockpit batch included responses for `0105`, `010F`, `0142`, `0144`, `0133`, `22E001`, and others. These do not substitute for PID `0x11`. Session trace also contained raw `0111` response samples and `MCP query 0111 -> ...` app-log lines from successful reads.

## Subsequent re-check attempted

A broader read-only sweep was attempted after the earlier samples.

- At `2026-12-10T19:59:32Z`, attempts were made for app status, live PIDs, diagnostics, health, logs, read-only DTCs, `ATI`, `ATRV`, `ATDP`, `ATDPN`, `0100`, `0120`, `0140`, `03`, `0111`, `0145`, `0147`, `0149`, `014A`, `014C`, `0104`, `010C`, `010B`, `010D`, `0142`, `0105`, `010F`, `0133`, and `0143`.
- Raw reads had up to **3 attempts each**; failures were `fetch failed`, request timeout, or operation aborted. All raw reads in this later sweep failed.
- In that sweep, app-level `carobd_get_status`, `carobd_get_live_pids`, `carobd_get_diagnostics`, `carobd_run_health_check`, `carobd_get_logs`, and `carobd_read_dtcs` also failed.
- A simple `carobd_get_status` retry at `2026-12-10T20:09:37Z` timed out.
- **Conclusion:** values in this file are successful readings from earlier in the session, not proof that the app or adapter remains reachable now. This broader sweep did not produce additional raw PID values. No data was fabricated to fill gaps.

## Source findings

### Cockpit data path

- `DashboardView` Page 0 / Cockpit builds **Throttle** from `vm.uiLiveValues[0x11] ?? 0`.
- A missing PID currently renders as `0%`, which is indistinguishable from actual `0%` unless `STD_11=fresh`.
- Cockpit `reportSensorDemand` uses `stdIDs` containing `0x11`, `0x0C`, `0x0D`, `0x04`, `0x05`, `0x42`, `0x0F`, `0x33`, `0x0B`; it adds `0x11` through `STD_11`.
- `CarOBDApp` reads `liveValues[0x11]`, removes PIDs requested but not returned, appends `throttleHistory`, updates `STD_11`, and publishes through `flushReadouts`.
- `PIDRegistry` defines PID `0x11`, name `Throttle Position`, unit `%`, `byteLength=1`, formula `raw * 100 / 255`.
- `SessionProfile.RequestSchedulePolicy.hyundaiI20Default` includes `STD_11` as `.fast`, interval `1`.
- `WRRadialGaugeTile` receives `minValue=0`, `maxValue=100`, `format="%.0f"`, `unit="%"`, `value=throttle`, `isActive=selectedPage == 0`.
- Numeric value and animated arc are separate; verify numeric `value`, `progress`, `GaugeMotionEngine`, `isActive`, and reduce-motion if numeric updates but arc does not.

### Regression evidence in repository history

Current release commit `44f90f5` (**Release v1.2: BLE resilience, gauge motion, staged connect + readout coalescing**) is relevant. Compared with `44f90f5^`, it:

1. Added hard-coded `fastRequestTimeout: TimeInterval = 0.3` for fast-lane queries.
   - Previously `queryMode01Batch` received no explicit `requestTimeoutSeconds`, so `queryHexBytes` used `profile.polling.requestTimeoutSeconds`.
   - `PollingPolicy` default `requestTimeoutSeconds` is `3`; app constructs `PollingPolicy(testerPresentCommand:testerPresentHeader:testerPresentIntervalSeconds:)`, leaving request timeout at default.
   - Current fast-lane calls pass `requestTimeoutSeconds: fastRequestTimeout`.
   - On this repository’s documented ELM327 v2.1 clone with ~40–80 ms command latency, a batched `01040B0C0D1149` query is not proven to finish within `0.3s`.
2. Added `transportDead`.
   - `.timeout`, `.notConnected`, and cancellation set `transportDead`.
   - `transportDead` logs `transport unavailable` and `break`s remaining batches, returning what has already been parsed.
   - It intentionally skips per-PID fallback for transport failures.
   - Before `44f90f5`, a failed `try?` batch fell through to `querySingleMode01` per PID.
3. Conditionally runs per-PID fallback only when a batch returns no parsed PIDs.
   - If some PIDs parse but PID `0x11` is omitted from a partial response, PID `0x11` is not individually retried.
   - `decodeBatchMode01Response` `break`s on an unexpected PID instead of scanning past it; it does not guarantee recovery of later PIDs in a partial response.
4. Leaves `singleFrameHint` first trying `01111`, then `0111`, when enabled.

This is **strong source-level regression evidence**, matching live `01040B0C0D1149` + `transport unavailable` logs. It still is not proof of which runtime error occurred, whether this app build is exactly repo `HEAD`, or whether a physical throttle problem also exists.

### Cockpit not working earlier vs now

Repository history does not prove when throttle last worked in this vehicle, but it shows a precise change set in `44f90f5`. Earlier `queryMode01Batch` used per-PID fallback after batch failure; current `44f90f5` adds shorter fast-lane timeout and stops per-PID retries on transport timeout/not-connected. A previously working slow/batched query can therefore lose throttle if the six-PID request no longer completes reliably. Separately, current rendering converts no reading to `0%`; earlier appearance of `0%` alone does not prove actual `0%` throttle.

Fix applied in source (rebuild and in-car verification still required):

1. Removed the hard-coded `0.3s` fast-lane timeout in `CarOBDApp.swift`; the fast lane no longer uses an aggressive fixed ceiling.
2. Restored per-PID fallback in `ELM327Session.queryMode01Batch` after a batch-level transport failure, matching pre-`44f90f5` behavior.
3. Split the fast lane into two budgets instead of one blanket timeout:
   - **Batch timeout:** adaptive, derived from this adapter's own successful six-PID batch latencies (`2 × p95`, clamped to `0.8s–2.0s`, starting at `1.2s` until four samples exist).
   - **Per-PID fallback:** `0.8s` each, so a dead batch costs about `1.2s + 6 × 0.8s ≈ 6s` instead of `7 × 3s ≈ 21s`.
   - The slow lane keeps the profile's `3s` request timeout.
4. A `.notConnected` batch failure now skips the six-PID fallback entirely, because a dead link cannot answer single PIDs either.
5. A partially decoded batch (for example RPM and speed present but throttle missing) now retries only the missing PIDs instead of accepting the gap.

Verification order:

1. Confirm rebuilt app at `192.168.1.9`; confirm Cockpit `STD_11=fresh`.
2. With pedal position held constant, test `batchMode01=false`, then `smartSensorPolling=false`, restoring settings afterward.
3. Test raw `0111`, then app query after stopping unrelated polling only if permission is given to alter app state.
4. Instrument `queryMode01Batch`: log underlying error, chunk command, `fastStandardToPoll.contains(0x11)`, `chunk.contains(0x11)`, `parsed.keys`, `out.keys`, `fastStandardToPoll`, `fastStdVals`, `sensorDemand`, `settings.batchMode01`, `settings.smartSensorPolling`, and the effective request timeout.
5. If throttle still drops out, add a targeted PID-`0x11` retry or scan past unexpected PIDs in `decodeBatchMode01Response`.
6. Require app `STD_11=fresh` and show `--` / “no data” instead of `0%` when PID `0x11` is absent; don’t silently imply actual zero throttle.
7. If raw PID `0x11` responds but app `STD_11` doesn’t, inspect `queryMode01Batch`, `decodeBatchMode01Response`, `querySingleMode01`, header/filter, scheduling, and `flushReadouts`.
8. If raw PID `0x11` doesn’t respond, check `supportedStandardPIDs`, cached supported PIDs, correct `7E0`, adapter receive filter, vehicle profile, ignition, adapter power/latency, `NO DATA`, `CAN ERROR`, and rescan.
9. If app throttle works but physical acceleration doesn’t match, escalate vehicle-specific checks; app diagnosis alone cannot prove pedal sensor, connector, throttle body, idle adaptation, ECU fault, or mechanical binding.

## Header revert made in repository source

The app header revert request was applied to `CarOBDiOS/Sources/CarOBDApp/ContentView.swift`, `veloraTopHeader`.

Original current `a50dc10` values replaced:

```swift
.padding(.top, isWide ? 0 : 4)
.padding(.bottom, isPad ? 6 : (isWide ? 4 : 8))
```

Restored original pre-`a50dc10` values:

```swift
.padding(.top, isPad ? 8 : (isWide ? 4 : 6))
.padding(.bottom, isPad ? 14 : (isWide ? 10 : 12))
```

Scope was positioning only; menu contents, icons, tab order, and other unrelated `a50dc10` changes were not reverted. No Swift/Xcode test or rebuilt on-device visual check was available; source `git diff --check` passed apart from a line-ending warning. The app at `192.168.1.9` will not reflect this until rebuilt/reinstalled.

## What was not verified

- Checklist file itself: `0` checked boxes and `64` unchecked boxes in `docs/CAR_SESSION_CHECKLIST.md`; `41` unchecked in the focused Cockpit Throttle section. A separate checklist being “completed” cannot be inferred from file contents.
- No physical pedal travel test, monotonicity test, return-to-baseline test, brake-confidence check, or mechanic inspection.
- No screenshot from inside Cockpit at baseline / partial / full pedal.
- No DTC clear, no write, no actuator test, no ECU coding, no calibration, no adapter-state command, no `ATSH`, no `ATCRA`, no vehicle movement.
- No Swift build or Swift test run; no Swift/Xcode toolchain on this Windows host.
- No confirmation that vehicle physical accelerator pedal, accelerator pedal sensors, connector, throttle body, idle adaptation, ECU fault, or mechanical binding is faulty.
- No proof that this app build on `.9` is repo `HEAD`; source findings and live findings are reported separately.

---

## 2026-12-11 re-capture — 5–6 s cockpit refresh root cause

**Endpoint:** `http://192.168.1.4:8765/mcp` (the installed build still binds 8765; a `velora` app had been squatting 8765, and with it closed CarOBD answered here again). Adapter: `ELM327 v2.1`, `ATDPN=6` (ISO 15765-4 CAN 11-bit/500 k auto), `ATRV=11.4 V` (engine off).

> **Measurement caveat — corrected by the clean re-run below.** The per-command latencies in the first capture were taken **with the app's polling running**, and `ELM327Session` serialises adapter access through a single `AdapterCommandPermit`, so those numbers were **contended** (~6–10× inflated). A clean `stop_polling` re-run at `192.168.1.14:8765` follows; **use the clean numbers, not the contended ones.**

**Raw captures saved locally (gitignored):**
- `local_data/mcp_capture/capture_20261211_192931.json` — status, live PIDs, diagnostics, health, full `app_log` (441 lines) + `session_trace` (1500 rows).
- `local_data/mcp_capture/sweep_20261211_193107.json` — per-command latency sweep.

### Measured cockpit timing (live, engine off)

| Field | Value |
|---|---:|
| `fast_cycle_p50_ms` | 10629 |
| `fast_cycle_p95_ms` | 15354 |
| `fast_poll_cycle_ms` / `full_poll_cycle_ms` | 10796 |
| `priority_poll_ms` / `priority_update_interval_ms` | 10788 / 10803 |
| `slow_poll_cycle_ms` | 1759 |
| `readout_publish_interval_ms` | 1759 |
| `readout_publish_dropped` | 9 |

`[WARN] [POLL]` lines show the fast lane reporting `std=10/10` (10 standard PIDs) with `cycle=10796ms` and `backoff=2500ms` — i.e. **~1.05 s per PID**, and the "fast" lane is ~6× slower than the "slow" lane.

### Per-command latency — CONTENDED (polling running; ~6–10× inflated, superseded)

`010C=1.08s`, `0101=1.56s`, `0149=1.60s`, `0111=1.65s`, `0104=1.68s`, `010B=1.68s`, `0142=1.74s`, `0133=1.77s`, `010D=1.82s`, `0144=1.91s`, `0105=1.95s`, `010F=1.95s`.

### Batch boundary — CONTENDED (polling running)

| Command | PIDs | Result |
|---|---:|---|
| `010C0D05` | 3 | 2.86 s, success (2-frame ISO-TP: `7E81 00 84 10C0000 0D00` + `7E82 1 0585AAAAAAAAAA`) |
| `01040B0C0D` | 4 | timeout |
| `010C0D0B05040A` | 6 | timeout |

So ≤3 PIDs per request works, 4+ times out — but a 3-PID batch (~2.86 s) is not meaningfully faster than three singles (~3–5 s), so **batching is not the lever here**.

### Session-trace command census (284 s window)

`22E001`×834 (extended UDS oil-temp, 8-frame multi-frame reply — polled very heavily), `01441`×138, then the `*1` single-frame-hinted reads the fast lane actually uses: `010C1`, `010D1`, `010B1`, `01421`, `01041`, `01491`, `01111`, `01331`, `010F1`, `01051` (~46–51 each). **No multi-PID batch commands appear in the trace** — a timed-out batch is not traced, so the app's batch attempts fail silently and fall back to these singles.

### Source cross-check

- `CarOBDApp.startFastPollingLane` appends UI-demanded standard PIDs up to `maxFastLanePIDs` (`= 6`, already committed) — the running build polled 10.
- Backoff is `min(cycleMs + 150, 2500) = 2500 ms`, but it never applies because `cycleMs (10796) > interval`.
- No artificial `Task.sleep` per command in `BLETransport.sendAndReceive` / `ELM327Session.queryHexBytes`; the contended ~1 s therefore comes from **queueing behind the app's other poll traffic** (single `AdapterCommandPermit`), not per-command overhead — confirmed by the clean re-run.
- `0100` (supported-PID bitmask) and the multi-PID batch tests wedged the session: it returned 40 s, then the phone dropped off the network entirely (ping fails) — screen-lock suspending the app, or WiFi loss.

## 2026-12-11 clean re-run (`stop_polling`) — corrected root cause

**Endpoint:** `http://192.168.1.14:8765/mcp` (phone re-registered on `.14`). Protocol: `carobd_control_monitoring {action:"stop_polling"}` → sweep → `{action:"start_polling"}`. Capture saved to `local_data/mcp_capture/clean_sweep_20261211_194655.json`.

### Clean per-command latency (adapter idle)

| Command | avg | min | max |
|---|---:|---:|---:|
| `010C` (first, warm-up) | 0.32 s | 0.17 | 0.77 |
| `010D` | 0.15 s | 0.15 | 0.16 |
| `0105` | 0.17 s | 0.16 | 0.19 |
| `0111` | 0.17 s | 0.15 | 0.20 |
| `0104` | 0.15 s | 0.15 | 0.15 |
| `010B` | 0.15 s | 0.15 | 0.15 |
| `010F` | 0.18 s | 0.15 | 0.21 |
| `0133` | 0.17 s | 0.15 | 0.22 |
| `0142` | 0.16 s | 0.15 | 0.20 |
| `0149` | 0.17 s | 0.16 | 0.17 |
| `0144` | 0.17 s | 0.16 | 0.18 |
| `0101` | 0.19 s | 0.15 | 0.21 |
| `22E001` (8-frame extended UDS) | **0.61 s** | — | — |
| `220101` | 0.16 s | — | — |
| `ATRV` / `ATI` | 0.07 s / 0.07 s | — | — |

### Clean batch boundary

| Command | PIDs | Result |
|---|---:|---|
| `010C0D` | 2 | 0.15 s ✓ (`7E806410C00000D00`) |
| `010C0D05` | 3 | 0.22 s ✓ (`7E81 008 410C00000D00` + `7E82 1 057B…`) |
| `010C0D0B` | 3 | 0.20 s ✓ |
| `010C0D0B05` | 4 | **timeout** ✗ |
| `010C0D0B0511` | 5 | timeout ✗ |
| `010C0D0B05111F` | 6 | timeout ✗ |

**4 × 3-PID batches covering 12 PIDs (`010C0D05`, `010F3311`, `010B0442`, `01490449`) = 0.72 s total.** So `chunkSize = 3` in `queryMode01Batch` is correct and is a real ~2.4× win (0.72 s vs ~1.8 s for the same PIDs as singles).

### Corrected root cause

- **A clean 10-PID fast cycle costs ~0.72 s.** The app takes **7.7 s** (`fast_poll_cycle_ms=7712` immediately after `start_polling`) to **10.6 s** (`fast_cycle_p50_ms=10629`). That is a **~10× inflation caused by contention on the single `AdapterCommandPermit`**, not by adapter latency.
- The fast lane does not run in isolation: the slow lane and the extended-PID requests queue on the same permit, so the fast lane waits for them each cycle. `22E001` alone costs **0.61 s** (≈4× a Mode 01 read) and is polled very heavily.
- Therefore the earlier "~1 s per PID floor" conclusion was **wrong**; it was queue wait, not turnaround.

### Revised fix levers (in impact order)

**Implementation status:** 1–3 below are **implemented + committed + pushed**; 4 is a follow-up. **Codemagic is pending / not verified.**

1. **Ship `chunkSize = 3`** — DONE.
2. **Stop the extended `22E001` and the slow lane from starving the fast lane** — DONE via: `AdapterCommandPermit` priority (fast lane `.latency`, preempts queued `.bulk`), demanded-custom interval `1 → 3`, custom-PID polling timeout `3s+retry → 0.8s no-retry`, slow-lane batch timeouts `1.5/0.5 → 0.8/0.4`.
3. **Cap the fast lane** — DONE (`maxFastLanePIDs = 6`).
4. `0100` wedged the session earlier (40 s, then the phone dropped off the network) — treat a `0100` read as suspect and avoid it in the hot path.

### Additional hero/secondary follow-up (implemented in source; committed + pushed; unmeasured)

**Recorded:** `2026-12-11 21:23 IST`
**Author:** `OpenCode AI agent`
**Verification corrections + documentation saved; no Swift build/test or hardware verification.**

- `heroFastPIDIDs = [0x0C, 0x0D, 0x11]`: **RPM, speed, throttle** go out every
  fast cycle as one ≤3-PID `.latency` request.
- `heroSecondaryEveryCycles = 2`: remaining fast-tier + demanded PIDs share
  every second cycle; total remains `maxFastLanePIDs = 6`.
- If no hero PID is available/supported, up to three real PIDs are used as the
  primary-frame fallback; an empty supported set still returns cleanly.
- Only PIDs in `polledThisCycle` can have stale values removed or `.error`
  marked. PIDs on a skipped secondary cycle retain prior value/freshness;
  histories are appended only for values refreshed this cycle.
- Hero/secondary scheduling improves hero priority at the cost of slower
  secondary refresh. **Actual hero/secondary Hz are not claimed until a rebuilt
  app is tested with the same clean `stop_polling` sweep.**

### Original impact notes

1. **Ship `chunkSize = 3`** (already edited) — turns a 10-PID fast lane into 4 requests ≈ 0.7 s of adapter time instead of 10.
2. **Stop the extended `22E001` (0.61 s, 8-frame) and the slow lane from starving the fast lane** — e.g. priority in the permit queue, or moving `22E001` to a low-rate slow-lane slot. This is the biggest single win (~7 of the ~7.7 s).
3. **Cap the fast lane** (`maxFastLanePIDs`) at the 3–4 PIDs that actually need sub-second updates.
4. `0100` wedged the session earlier (40 s, then the phone dropped off the network) — treat a `0100` read as suspect and avoid it in the hot path.
