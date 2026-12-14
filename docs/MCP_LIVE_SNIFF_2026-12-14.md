# CarOBD Complete Live MCP Sniff Report

- **Captured At:** 2026-12-14 01:32 IST (`2026-12-13T20:02:15Z`)
- **Target Endpoint:** `http://192.168.1.14:8766/mcp`
- **Endpoints Sniffed (8/8 read-only + export):**
  1. `carobd_get_status`
  2. `carobd_get_diagnostics`
  3. `carobd_run_health_check`
  4. `carobd_get_live_pids`
  5. `carobd_read_dtcs`
  6. `carobd_get_tuning`
  7. `carobd_export_tuning`
  8. `carobd_get_logs` (`limit: 1500` — full ring buffer)

---

## 1. Device, Performance & UI Layout (iPhone SE 1st Gen)

| Metric | Value |
|---|---|
| Screen Bounds (pt) | `320x568` |
| Native Pixels (px) | `640x1136` (`@2x`, `screen_scale: 2`) |
| Viewport (pt) | `320x492` (SE1 portrait) / `1190x413` (`wide=true` via CarBridge on car infotainment display) |
| Safe Area Insets (pt) | top `47`, bottom `29`, leading `0`, trailing `0` |
| Size Class / Wide | `regular` / `is_wide: false` |
| Active Tab | `Vehicle` |
| Frame Rate | `60` fps |
| Resident RAM | `37.796875` MB (~37.8 MB) |
| Root Body Passes / sec | `0` |
| Dashboard Body Passes / sec | `0` |
| Thermal State | `NSProcessInfoThermalState(rawValue: 0)` (Nominal) |

---

## 2. Vehicle, Connection & Diagnostics

| Field | Value |
|---|---|
| `connected` / `status` | `false` / `"Disconnected"` |
| `adapter` | `""` |
| `connection_stage` | `"idle"` (`0%`, `"Not connected"`) |
| `vehicle_pack` | `"Hyundai_i20_1.0_Turbo_BI3"` |
| `vin` / `mode09_vin` | `"MALBK511LNM124134"` |
| `dtc_count` | `0` (`carobd_read_dtcs`: `[]`) |
| `readiness_mil_on` / `readiness_dtc_count` | `false` / `0` |
| `ecu_discovery_complete` / `ecu_probes` | `false` / `[]` |
| `supported_mode01_count` / `pids` | `0` / `[]` |
| `mode06_count` / `mode06_failed_count` | `0` / `0` |
| `mode09_cal_ids` / `freeze_frame` | `[]` / `[]` |
| `last_disconnect_reason` / `link_failure_kind` | `""` / `"none"` (`is_relinking: false`, `relink_attempts: 0`) |
| `no_vehicle_data` | `false` |
| `snapshot_generation` | `0` |

---

## 3. Health Check (`carobd_run_health_check` @ `2026-12-13T20:02:15Z`)

- **Recommendations:** `["Connect BLE or Wi-Fi ELM327 adapter in the Connect tab."]`

| Check | Status | Detail |
|---|---|---|
| Adapter Connection | `fail` | `Not connected` |
| Zero-Risk Safety Guard | `pass` | `safeReadOnlyMode=true, speed=0.0 km/h, voltage=unknown` |
| Polling & Latency | `warn` | `polling=false, priority_response_ms=0, priority_interval_ms=0, fast_cycle_ms=2449, slow_cycle_ms=0, profile=Fast (ATAT2 + 100ms), batchMode01=true` |
| Standard Mode 01 PIDs | `warn` | `0/31 registered sensor PIDs supported (ECU reports 0 Mode 01 PIDs)` |
| Hyundai i20 Custom PIDs | `warn` | `0 live / 21 loaded` |
| ECU Probe Coverage | `warn` | `Not probed yet` |

---

## 4. Scheduler Tuning & Export (`carobd_get_tuning` + `carobd_export_tuning`)

- **Format:** `carobd-scheduler-tuning-v1`
- **Persistence Key:** `CarOBD.AppSettings.v1` (`saved: true`, `app_polling_active: false`)
- **Fixed Hero PIDs (`hero_pids_fixed: true`, `max_fast_lane_pids: 6`):**
  - `0x0C` (`RPM`), `0x0D` (`speed`), `0x49` (`Throttle`)
- **Non-Tunable in This Version:** `hero PID identity`, `maxFastLanePIDs`, `mode01 chunkSize`, `session .latency/.bulk ordering`, `read-only safety`
- **Effective Cadence & Timeouts:** `effective_batch_timeout_seconds: 0.8`, `effective_custom_request_timeout_seconds: 0.8`, `effective_slow_request_timeout_seconds: 0.8`, `effective_slow_tick_ms: 300`

### Full Exported Tuning Payload (`carobd-scheduler-tuning.json`)
```json
{
  "appSettings": {
    "batchMode01": true,
    "elmSpeedProfile": "Fast (ATAT2 + 100ms)",
    "fastSlowTiering": true,
    "pollingIntervalMs": 150,
    "recordAllSensors": false,
    "singleFrameHint": true,
    "smartSensorPolling": true,
    "tier2Every": 3,
    "tier3Every": 15
  },
  "format": "carobd-scheduler-tuning-v1",
  "metricsAtExport": {
    "fast_cycle_p50_ms": 0,
    "fast_cycle_p95_ms": 0,
    "fast_poll_cycle_ms": 2449,
    "priority_poll_ms": 0,
    "priority_update_interval_ms": 0,
    "readout_publish_dropped": 0,
    "readout_publish_interval_ms": 0,
    "slow_poll_cycle_ms": 0,
    "snapshot_error_values": [],
    "snapshot_generation": 0,
    "snapshot_stale_values": [],
    "snapshot_unavailable_values": []
  },
  "schedulerTuning": {
    "coolantIntervalTicks": 3,
    "customRequestTimeoutSeconds": 0.8,
    "demandedCustomTickInterval": 3,
    "fastBatchTimeoutScale": 1,
    "fastFallbackRequestTimeoutSeconds": 0.4,
    "heroSecondaryEveryCycles": 2,
    "slowFallbackTimeoutSeconds": 0.4,
    "slowRequestTimeoutSeconds": 0.8,
    "slowSecondaryLimit": 6,
    "slowTickMsOverride": 0
  }
}
```

### Tuning Bounds
- `pollingIntervalMs`: `[50, 1500]`
- `coolantIntervalTicks`: `[1, 30]`, `demandedCustomTickInterval`: `[1, 30]`
- `tier2Every`: `[1, 120]`, `tier3Every`: `[1, 240]`
- `heroSecondaryEveryCycles`: `[1, 12]`, `slowSecondaryLimit`: `[1, 6]`
- `fastBatchTimeoutScale`: `[0.5, 1.5]`, `fastFallbackRequestTimeoutSeconds`: `[0.15, 1.5]`
- `customRequestTimeoutSeconds`: `[0.3, 2.0]`, `slowRequestTimeoutSeconds`: `[0.3, 2.0]`, `slowFallbackTimeoutSeconds`: `[0.1, 1.0]`
- `slowTickMsOverride`: `[0, 300, 5000]`

---

## 5. Registered PID Inventory (`carobd_get_live_pids`)

All 52 registered PIDs currently report `freshness: "unavailable"` (`pids: {}`, `text_pids: {}`).

### Hyundai i20 Custom `[ECM]` PIDs (21 loaded)
1. `[ECM] Battery voltage`
2. `[ECM] Battery voltage at IGN on`
3. `[ECM] Distance since last successful GPF regeneration`
4. `[ECM] Engine oil temperature`
5. `[ECM] GPF Charge state`
6. `[ECM] GPF Differential Pressure`
7. `[ECM] GPF Upstream exhaust temperature sensor 1`
8. `[ECM] GPF Upstream exhaust temperature sensor 2`
9. `[ECM] Knock control adaptation Cyl.1`
10. `[ECM] Knock control adaptation Cyl.2`
11. `[ECM] Knock control adaptation Cyl.3`
12. `[ECM] Knock retard Cyl.1`
13. `[ECM] Knock retard Cyl.2`
14. `[ECM] Knock retard Cyl.3`
15. `[ECM] Misfire current Cyl.1`
16. `[ECM] Misfire current Cyl.2`
17. `[ECM] Misfire current Cyl.3`
18. `[ECM] Odometer at last successful GPF regeneration`
19. `[ECM] RES(PID_INJECTOR_PULSE_WIDTH_CYLINDER) 1`
20. `[ECM] RES(PID_INJECTOR_PULSE_WIDTH_CYLINDER) 2`
21. `[ECM] RES(PID_INJECTOR_PULSE_WIDTH_CYLINDER) 3`

### Standard Mode 01 PIDs (31 registered)
- `Absolute Load Value`, `Absolute pedal position E`, `Absolute throttle position B`, `Accelerator Pedal Pos D`
- `Ambient Air Temp`, `Barometric Pressure`, `Catalyst Temp B1S1`
- `Commanded Equivalence Ratio`, `Commanded EVAP Purge`, `Commanded Throttle Actuator`
- `Control Module Voltage`, `Coolant Temp`, `Distance Since Clear`, `Distance w/ MIL On`
- `Engine Load`, `Engine RPM`, `Engine Run Time`, `Fuel Rail Gauge Pressure`
- `Intake Air Temp`, `Intake Manifold Pressure`
- `Long Term Fuel Trim B1`, `Long term secondary oxygen sensor trim Bank 1`
- `Oxygen sensor 1 Wide Range Current (mA)`, `Oxygen sensor 2 Bank 1 Voltage`
- `Relative Throttle Pos`, `Short Term Fuel Trim B1`, `Short term secondary oxygen sensor trim Bank 1`
- `Throttle Position`, `Timing Advance`, `Vehicle Speed`, `Warm-ups Since Clear`

---

## 6. Full `app_log` Analysis (`1500` buffered / `3358` total logged)

- **Log Stats:** `buffered: 1500`, `capacity: 1500`, `total_logged: 3358`, `dropped: 1858`, `warn_count: 1266`, `error_count: 0`
- **Recording / Backups / Other Logs:** `is_recording_csv: false`, `recorded_sample_count: 0`, `coding_backups_count: 0`, `imported_logs: []`, `terminal_log: 0`, `service_log: 0`, `session_trace: 0`
- **Buffered Window:** `2026-12-13T17:52:29.489Z` → `2026-12-13T20:02:15.911Z`

### Live Drive Polling Summary (`17:52:29Z` → `18:27:38Z`, ~35 min)
| Category | Count | Details |
|---|---|---|
| Live Fast-Lane Polls (`std > 0`) | `1,227` | `RPM`: min `0`, avg `1,469.3`, max **`6,474`** |
| Priority Latency (live) | `1,227` | min `163 ms`, **p50 `535 ms`**, **p95 `568 ms`**, max `4,059 ms` |
| Fast Cycle Time (live) | `1,227` | min `164 ms`, **p50 `717 ms`**, **p95 `932 ms`**, max `4,281 ms` |
| Empty Fast Polls (`std=0/6 rpm=nil`) | `11` | Post-ignition-off (`18:27:48Z`–`18:28:02Z`), `backoff=2500ms` |
| Slow-Lane Polls | `208` | `std=1/1 cust=3/3` (`813–909 ms`) on `Live`; `std=5/5 cust=1/1` (`1,023–1,198 ms`) on `Vehicle` |
| Non-Poll Events (UI / APP / OBD / MCP) | `54` | Full list below |

### Deep Trip & Scheduler Findings (from all 1,500 `app_log` lines)
- **Batching / PID Coverage (`std` distribution):** `6/6` (`1,005`), `5/5` (`129`), `3/6` (`85`), `3/5` (`8`), `0/6` (`11` post-ignition-off).
- **Idle vs. Active Driving:** `302` polls `< 1,000 RPM` vs. `925` polls `>= 1,000 RPM`.
- **Zero Mid-Drive Backoffs:** `0` backoffs during the entire 35-minute drive; all `9` backoffs (`1351–2500 ms`) occurred after ignition-off (`18:27:44Z`–`18:28:02Z`).
- **Slow-Lane Health (`208` entries):** `82` OK, `117` empty (`t2=false, t3=false`), `9` failed (`0/1` or `0/3`, all post-ignition-off).
- **High-RPM Pulls (`>= 4,500 RPM`, 10 logged):**
  - `18:13:33Z`: `4,845 RPM` (`pri=542 ms`)
  - `18:14:48Z`–`18:14:56Z`: `4,963 → 5,654 → 6,194 → 6,474 RPM` (`pri=524–543 ms`)
  - `18:16:38Z`–`18:16:57Z`: `5,950 → 5,417 → 4,790 → 4,594 → 4,628 RPM` (`pri=331–569 ms`)
- **Latency Spikes Correlate with CarBridge Display Switches:** Only `5` live polls exceeded `1,000 ms` priority (`1884 ms`, `1674 ms`, `1147 ms`, `3387 ms` at `17:54:51Z`–`17:55:02Z` right after switching from `1190x413` to `320x501`; and `4059 ms` at `17:58:49.774Z` right after switching `320x492 → 1190x404 → 1190x413`).
- **CarBridge Infotainment Display (`1190x413`):** The app ran bridged onto the car's widescreen infotainment display (`1190x413|wide=true`) from the iPhone SE 1st Gen (`320x568`).

### Complete Non-Poll Event Timeline (All 54 Entries)
```text
[2026-12-13T17:52:55.227Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Live|safeTop=47
[2026-12-13T17:52:55.326Z] [INFO] [UI] Layout: 1190x404|wide=false|vsc=regular|tab=Live|safeTop=47
[2026-12-13T17:52:55.348Z] [INFO] [UI] Layout: 1190x413|wide=true|vsc=regular|tab=Live|safeTop=38
[2026-12-13T17:53:27.065Z] [INFO] [UI] Layout: 1190x413|wide=true|vsc=regular|tab=Vehicle|safeTop=38
[2026-12-13T17:53:42.658Z] [INFO] [UI] Layout: 1190x413|wide=true|vsc=regular|tab=Live|safeTop=38
[2026-12-13T17:54:49.659Z] [INFO] [UI] Layout: 320x501|wide=true|vsc=regular|tab=Live|safeTop=38
[2026-12-13T17:58:49.467Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Live|safeTop=47
[2026-12-13T17:58:49.587Z] [INFO] [UI] Layout: 1190x404|wide=false|vsc=regular|tab=Live|safeTop=47
[2026-12-13T17:58:49.606Z] [INFO] [UI] Layout: 1190x413|wide=true|vsc=regular|tab=Live|safeTop=38
[2026-12-13T17:58:52.281Z] [INFO] [UI] Layout: 1190x413|wide=true|vsc=regular|tab=Trip|safeTop=38
[2026-12-13T18:02:02.882Z] [INFO] [UI] Layout: 1190x413|wide=true|vsc=regular|tab=Live|safeTop=38
[2026-12-13T18:27:38.954Z] [INFO] [UI] Layout: 320x501|wide=true|vsc=regular|tab=Live|safeTop=38
[2026-12-13T18:27:48.654Z] [INFO] [APP] Watchdog: adapter responsive but no vehicle data — check ignition / OBD port; not reconnecting
[2026-12-13T18:28:04.274Z] [WARN] [APP] Re-linking adapter (attempt 1, retry in 5000ms): BLE link lost — adapter disconnected
[2026-12-13T18:28:04.275Z] [WARN] [APP] Re-link scheduled (attempt 1): BLE link lost — adapter disconnected
[2026-12-13T18:28:04.700Z] [INFO] [APP] Slow polling lane stopped
[2026-12-13T18:28:04.700Z] [INFO] [APP] Fast polling lane stopped
[2026-12-13T18:28:04.701Z] [INFO] [OBD] Session disconnected
[2026-12-13T18:35:58.373Z] [INFO] [APP] connect(OBDII) started
[2026-12-13T18:35:58.609Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Live|safeTop=47
[2026-12-13T18:36:00.167Z] [INFO] [OBD] Session disconnected
[2026-12-13T19:52:04.462Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Vehicle|safeTop=47
[2026-12-13T19:54:34.537Z] [INFO] [MCP] -> carobd_get_status()
[2026-12-13T19:54:34.542Z] [DEBUG] [MCP] <- carobd_get_status (5ms)
[2026-12-13T19:54:40.261Z] [INFO] [MCP] -> carobd_get_diagnostics()
[2026-12-13T19:54:40.262Z] [DEBUG] [MCP] <- carobd_get_diagnostics (1ms)
[2026-12-13T19:54:40.281Z] [INFO] [MCP] -> carobd_run_health_check()
[2026-12-13T19:54:40.285Z] [DEBUG] [MCP] <- carobd_run_health_check (3ms)
[2026-12-13T19:54:44.050Z] [INFO] [MCP] -> carobd_get_live_pids()
[2026-12-13T19:54:44.055Z] [DEBUG] [MCP] <- carobd_get_live_pids (4ms)
[2026-12-13T19:54:44.126Z] [INFO] [MCP] -> carobd_read_dtcs()
[2026-12-13T19:54:44.127Z] [DEBUG] [MCP] <- carobd_read_dtcs (0ms)
[2026-12-13T19:54:44.241Z] [INFO] [MCP] -> carobd_get_logs(limit)
[2026-12-13T19:54:44.250Z] [DEBUG] [MCP] <- carobd_get_logs (9ms)
[2026-12-13T19:54:47.840Z] [INFO] [MCP] -> carobd_get_tuning()
[2026-12-13T19:54:47.844Z] [DEBUG] [MCP] <- carobd_get_tuning (4ms)
[2026-12-13T19:58:18.402Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Fuel|safeTop=47
[2026-12-13T19:58:18.832Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Trip|safeTop=47
[2026-12-13T20:00:29.666Z] [INFO] [UI] Layout: 320x492|wide=false|vsc=regular|tab=Vehicle|safeTop=47
[2026-12-13T20:02:15.168Z] [INFO] [MCP] -> carobd_get_status()
[2026-12-13T20:02:15.169Z] [DEBUG] [MCP] <- carobd_get_status (0ms)
[2026-12-13T20:02:15.232Z] [INFO] [MCP] -> carobd_get_diagnostics()
[2026-12-13T20:02:15.233Z] [DEBUG] [MCP] <- carobd_get_diagnostics (0ms)
[2026-12-13T20:02:15.344Z] [INFO] [MCP] -> carobd_run_health_check()
[2026-12-13T20:02:15.347Z] [DEBUG] [MCP] <- carobd_run_health_check (2ms)
[2026-12-13T20:02:15.456Z] [INFO] [MCP] -> carobd_get_live_pids()
[2026-12-13T20:02:15.460Z] [DEBUG] [MCP] <- carobd_get_live_pids (4ms)
[2026-12-13T20:02:15.571Z] [INFO] [MCP] -> carobd_read_dtcs()
[2026-12-13T20:02:15.572Z] [DEBUG] [MCP] <- carobd_read_dtcs (1ms)
[2026-12-13T20:02:15.684Z] [INFO] [MCP] -> carobd_get_tuning()
[2026-12-13T20:02:15.688Z] [DEBUG] [MCP] <- carobd_get_tuning (3ms)
[2026-12-13T20:02:15.797Z] [INFO] [MCP] -> carobd_export_tuning()
[2026-12-13T20:02:15.801Z] [DEBUG] [MCP] <- carobd_export_tuning (3ms)
[2026-12-13T20:02:15.911Z] [INFO] [MCP] -> carobd_get_logs(limit)
```
