# MCP Scheduler Tuning

This document covers runtime tuning for OBDAgent’s scheduler, exposed through the app’s read-only-safe MCP bridge. It is separate from rendering tuning, vehicle settings, and unsafe diagnostic service routines.

> **Status:** source implemented; not yet validated by `swift test`, an Xcode/Codemagic app build, a rebuilt iPhone app, or live ELM327 hardware. No claim is made that any particular value is optimal. The scheduler’s shipped defaults remain unchanged.

*Document updated 2026-12-12 by **OpenCode AI agent**; P0/P1/hero fast-lane work is attributed to **Trae**.*

## What this lets you tune

The MCP additions are:

| Tool | Purpose |
|---|---|
| `carobd_get_tuning` | Return persisted scheduler values, app polling flags, current metrics, hero PIDs, effective values, bounds, and fixed limitations. |
| `carobd_set_tuning` | Merge one or more known keys under `values`, clamp them, persist them, and return current metrics. Omitted fields retain current values. Unknown and invalid keys are reported. |
| `carobd_reset_tuning` | Reset scheduler tuning and related polling flags to shipped defaults; it does **not** reset vehicle/unit settings. |
| `carobd_export_tuning` | Return `json`, `payload`, `recommended_filename`, persistence details, restore instructions, and Codemagic/rebuild guidance. |

Existing scheduler controls through `carobd_control_monitoring` remain available:

- `start_polling` / `stop_polling`
- `start_recording` / `stop_recording`
- `scan_pids`
- `probe_ecus`
- `monitor_probe`
- `set_speed_profile`: `normal`, `fast`, or `turbo`

### Required raw-timing rule

**Whenever I am polling, first turn off app polling.** Before any raw timing check, scheduler tuning run, adapter probe, or measurement:

1. Call `carobd_control_monitoring` with `{"action": "stop_polling"}`.
2. Verify `app_polling_active == false`, `is_polling == false`, and `is_polling_custom == false`.
3. Call `carobd_control_monitoring` with `{"action": "stop_recording"}` if CSV recording is active.
4. Do not run `scan_pids`, `probe_ecus`, `monitor_probe`, `carobd_query_obd`, `carobd_read_dtcs`, or my own polling concurrently.
5. Wait for any already in-flight adapter request to finish or cancel; `stop_polling` cancels tracked polling tasks but cannot reverse a CAN round-trip already at the adapter.
6. Confirm no other person, app, diagnostic scanner, or MCP client is using the same adapter.

`stop_polling` cancels OBDAgent’s dashboard fast lane, dashboard slow lane, legacy standard-polling task, legacy custom-polling task, and app polling flags. It does not cancel every possible one-shot operation, every external scanner, or an adapter request already in flight. It does **not** silently discard saved tuning.

For an **app-generated scheduler measurement**, start only OBDAgent’s scheduler after all external polling/probing is stopped. Keep all other queries silent while it runs. Stop app polling again before reading my independent raw timings or changing settings for the next comparison.

### App polling and smart polling

`smartSensorPolling` affects which slow-lane PIDs are submitted. When testing raw or full-app timing, explicitly choose `smartSensorPolling=true` or `false`; do not leave it accidental. On the visible cockpit page, already-demanded sensors can affect scheduling. CSV recording disables smart-polling filtering in the current app, which can change adapter load.

CSV recording also records the latest values; it is not a reliable per-PID raw acquisition trace. Do not infer acquisition cadence from CSV row counts alone. `SensorValue.updatedAt` exists internally, but `carobd_get_live_pids` currently returns freshness, not per-PID `updatedAt`; use session trace timestamps + scheduler metrics, or add explicit per-PID timestamp output.

## Build and connect

1. Build/reinstall OBDAgent from source containing this MCP scheduler tuning commit.
2. On iPhone, enable **Local MCP Server** under Connect.
3. Use the displayed URL, normally `http://<iphone-ip>:8766/mcp`.
4. For the repo stdio bridge, run `node tools/carobd-mcp/server.js`.
5. Either call `carobd_set_target` with the full `http://<iphone-ip>:8766/mcp` URL or set `CAROBD_MCP_URL`.
6. Confirm `carobd_get_tuning` returns `saved`, `app_polling_active`, `app_settings`, `tuning`, `metrics`, and `effective_*` fields.

No runtime web page or UI rebuild is needed after the rebuilt app contains this MCP source. A rebuild **is** required to get these tools into an already-installed older app.

## Tunable keys

### Fast lane

| Key | Type | Shipped default | Applied clamp | What it controls |
|---|---:|---:|---:|---|
| `pollingIntervalMs` | integer ms | `150` | `50…1500` | Sleep requested after each fast cycle. Actual period is cycle time + remaining sleep + any active backoff; it is not a hard real-time guarantee. |
| `heroSecondaryEveryCycles` | integer | `2` | `1…12` | Hero speed/RPM/throttle are sent every cycle; remaining fast + demanded PIDs are sent on cycle numbers divisible by N. |
| `fastBatchTimeoutScale` | number | `1.0` | `0.5…1.5` | Multiplies adaptive base batch timeout. Adaptive base is ~2× recent p95 successful batch time, clamped to `0.6…2.0s`, with `0.8s` before enough samples. |
| `fastFallbackRequestTimeoutSeconds` | number seconds | `0.4` | `0.15…1.5` | Per-PID timeout for retrying missing PIDs / reads after failed 3-PID batches. Only missing PIDs are retried; `.notConnected` and cancellation stop. |
| `batchMode01` | boolean | `true` | `true` / `false` | Enables multi-PID Mode 01 requests. If false, single reads are used. |
| `singleFrameHint` | boolean | `true` | `true` / `false` | Passes the session single-frame fallback hint. It does not require all 3-PID responses to fit one ISO-TP frame. |

### Slow lane

| Key | Type | Shipped default | Applied clamp | What it controls |
|---|---:|---:|---:|---|
| `slowTickMsOverride` | integer ms | `0` | `0`, or `300…5000` | `0` = derive `max(300, pollingIntervalMs * 2)`; positive values override target slow-lane period. Actual period is slow-cycle work + remaining sleep. |
| `slowRequestTimeoutSeconds` | number seconds | `0.8` | `0.3…2.0` | Batch timeout for secondary standard Mode 01 requests. |
| `slowFallbackTimeoutSeconds` | number seconds | `0.4` | `0.1…1.0` | Per-PID fallback timeout for slow standard retries. |
| `slowSecondaryLimit` | integer | `6` | `1…6` | Maximum secondary standard PIDs selected per slow tick. Reducing it can free adapter time but can increase per-PID refresh interval. |
| `customRequestTimeoutSeconds` | number seconds | `0.8` | `0.3…2.0` | Timeout for custom/UDS reads. Short-timeout custom reads are not retried. |
| `demandedCustomTickInterval` | integer ticks | `3` | `1…30` | Minimum scheduling interval for an on-screen/always-on custom PID when `demanded`; shared command groups take the shortest interval among their members. |
| `coolantIntervalTicks` | integer ticks | `3` | `1…30` | Coolant `STD_05` interval in slow ticks. With `fastSlowTiering=false`, it is `1`. |
| `tier2Every` | integer ticks | `3` | `1…120` through MCP | Requested tier-2 interval. `pollInterval` still applies `max(configured, profile intervalTicks)`; profile policy can impose a longer minimum. Coolant `STD_05` uses `coolantIntervalTicks`. |
| `tier3Every` | integer ticks | `15` | `1…240` through MCP | Requested tier-3 interval. `pollInterval` still applies `max(configured, profile intervalTicks)`. |
| `fastSlowTiering` | boolean | `true` | `true` / `false` | `false` makes standard intervals `1`; custom/demanded scheduling still follows its own path. |
| `smartSensorPolling` | boolean | `true` | `true` / `false` | Restrict slow/custom work to displayed + core sensors when true. `false` polls every registered supported PID, including optional throttle-position PIDs. |
| `recordAllSensors` | boolean | `false` | `true` / `false` | With `smartSensorPolling=true` **and** CSV recording active, also read every registered supported PID, including optional throttle-position PIDs `0x11`, `0x45`, `0x47`, `0x4C`. Ignored when `smartSensorPolling=false` (that already reads full scope). Never changes the displayed `Throttle` source. |

### Speed profile

Use `carobd_control_monitoring`:

```json
{"action": "set_speed_profile", "value": "fast"}
```

Accepted values are `normal`, `fast`, and `turbo`. `turbo` applies `ATAT2` + 48 ms timing; `fast` applies `ATAT2` + 100 ms; `normal` applies `ATAT1` + 200 ms. Clone compatibility must be measured; a faster profile can lose PIDs.

### Fixed in this version

- Hero PIDs are fixed: **RPM `0x0C`, speed `0x0D`, accelerator pedal `0x49`; displayed label remains `Throttle`.**
- The `Throttle` label is sourced only from accelerator pedal `0x49`. Optional throttle-position PIDs `0x11`, `0x45`, `0x47`, `0x4C` are registered but never displayed and are read only in full scope: `recordAllSensors=true` + CSV recording, or `smartSensorPolling=false`.
- `maxFastLanePIDs = 6`, total hero + secondary.
- Mode 01 requests are chunked into groups of at most **3 PIDs** because 4+ PIDs timed out on the tested clone.
- `.latency` hero/secondary reads can preempt already-queued `.bulk`, but cannot cancel in-flight `.bulk`.
- `.timeout`, `.notConnected`, cancellation, retry-only-missing-PIDs, `.latency`, read-only safety, and fail-closed command validation are not weakened.
- **Oil temperature has no independent knob.** `[ECM] Engine oil temperature` remains slow-lane and shares scheduled `22E001`. Other `22E001` PIDs can share its command group, so individual reads cannot always be separated.
- **Chunk size, hero identity, `maxFastLanePIDs`, ECU headers, profile `intervalTicks`, rendering cadence, and vehicle safety are not exposed.**
- `mcpResetTuning` does not reset `elmSpeedProfile`; use `set_speed_profile` separately.
- Numeric MCP parameters (`mcpInt`, `mcpDouble`) accept JSON integers, JSON floats, and numeric strings. JSON booleans / `CFBoolean` values are rejected. On the `c22313f` build, integer JSON was rejected by `mcpInt`; the source fix is local and not yet rebuilt.

## MCP examples

### Read current state

```json
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"carobd_get_tuning","arguments":{}}}
```

Through an MCP client, call `carobd_get_tuning` rather than posting raw JSON-RPC unless the client requires it.

### Stop app polling before raw checks

```json
{"action":"stop_polling"}
```

```json
{"action":"stop_recording"}
```

### Apply selected knobs

```json
{
  "values": {
    "pollingIntervalMs": 150,
    "heroSecondaryEveryCycles": 2,
    "fastBatchTimeoutScale": 1.0,
    "fastFallbackRequestTimeoutSeconds": 0.4,
    "slowTickMsOverride": 0,
    "slowRequestTimeoutSeconds": 0.8,
    "slowFallbackTimeoutSeconds": 0.4,
    "slowSecondaryLimit": 6,
    "customRequestTimeoutSeconds": 0.8,
    "demandedCustomTickInterval": 3,
    "coolantIntervalTicks": 3,
    "tier2Every": 3,
    "tier3Every": 15,
    "fastSlowTiering": true,
    "smartSensorPolling": true,
    "batchMode01": true,
    "singleFrameHint": true
  }
}
```

Send the `values` object to `carobd_set_tuning`. Values are clamped; they are not rejected merely for being out of range. `unknown_keys`, `invalid_keys`, `applied_keys`, and `ok` describe the result.

### Reset

Call **`carobd_reset_tuning`** with empty arguments `{}`. This calls app method `mcpResetTuning`.

### Export

Call **`carobd_export_tuning`**. Save returned `json`, or store `payload`, with `recommended_filename` (`carobd-scheduler-tuning.json`). The exported `appSettings` includes read-only `elmSpeedProfile`; restore it separately through `set_speed_profile`.

## Metrics returned

`carobd_get_tuning.metrics`, `carobd_export_tuning.payload.metricsAtExport`, and `mcpExportTuning.payload.metricsAtExport` can include:

- `fast_cycle_p50_ms`
- `fast_cycle_p95_ms`
- `fast_poll_cycle_ms`
- `slow_poll_cycle_ms`
- `priority_poll_ms`
- `priority_update_interval_ms`
- `snapshot_generation`
- `snapshot_stale_values`
- `snapshot_error_values`
- `snapshot_unavailable_values`
- `readout_publish_interval_ms`
- `readout_publish_dropped`

`carobd_get_tuning` also returns:

- `effective_batch_timeout_seconds`
- `effective_slow_tick_ms`
- `effective_slow_request_timeout_seconds`
- `effective_custom_request_timeout_seconds`
- `app_polling_active`
- `app_settings`
- `tuning`
- `bounds`

### Metric caveats

- `fast_cycle_p50_ms` / `fast_cycle_p95_ms` are recent **app scheduler cycles**, not guaranteed per-PID acquisition Hz.
- `fast_poll_cycle_ms`, `slow_poll_cycle_ms`, `priority_poll_ms`, and `priority_update_interval_ms` are last/recent summaries; read repeatedly only when polling is in a known state.
- Snapshot `stale`, `error`, and `unavailable` sets matter. A displayed value can retain last-known data while stale; an unpolled slow PID can age rather than be marked errored on a skipped cycle.
- Rendering is separately coalesced; readout diagnostics are not raw adapter timestamps.
- There is **no `reset_metrics` tool**. Metrics are accumulated by the running app. `reset_tuning` resets knobs, not metric history. Compare stable windows after warm-up or restart into a known-clean baseline; `stop_polling` alone does not erase history.
- Stop competing polling; run comparisons under identical supported PIDs, visible page/demand, smart-polling mode, recording state, profile, vehicle state, and adapter conditions. One knob at a time.

## Recommended optimization loop

Goal: improve realtime value freshness **without** degrading hero speed/RPM/throttle or starving slow lane.

1. **Quiesce.** `stop_polling`, verify `app_polling_active=false`, `stop_recording`; verify no in-flight/external scanner; set a known `smartSensorPolling`, `batchMode01`, `singleFrameHint`, speed profile, and visible page.
2. **Known baseline.** Keep shipped defaults. Warm up; collect a stable sample window; stop polling. Capture p50/p95, slow cycle, per-PID ages, snapshot error/stale/unavailable, readout drops. Save `carobd_export_tuning`.
3. **One variable at a time.** `stop_polling`; `carobd_set_tuning` one knob; verify `applied_keys`, `invalid_keys`, `unknown_keys`, and current `tuning`.
4. **Measure.** Start only OBDAgent polling; no external queries/probing; warm up; collect the same stable window under identical conditions; stop polling before reading independent checks.
5. **Compare.** Require hero p50/p95 and `STD_0C`, `STD_0D`, `STD_49` update periods not to regress. Check `STD_05`, oil temp, MAP/boost, load, accelerator pedal, slow PIDs, custom PIDs, `22E001`, `snapshot_*`, `slow_poll_cycle_ms`, `app_polling_active`, and `readout_publish_dropped`.
6. **Revert or keep.** If adapter timeouts, 4+ PID failures, slow starvation, or hero slowdown appear, revert the knob. Search gradually; don’t claim “perfect” without measured hardware evidence.
7. **Finalize.** `carobd_export_tuning`; save JSON. Re-run `carobd_set_tuning`, restore + repeat verification, then `mcpResetTuning` only if intentionally returning to defaults.

### Good first experiment order

1. `pollingIntervalMs`
2. `heroSecondaryEveryCycles`
3. `fastBatchTimeoutScale`
4. `fastFallbackRequestTimeoutSeconds`
5. `slowSecondaryLimit`
6. `slowTickMsOverride`
7. `coolantIntervalTicks`
8. `demandedCustomTickInterval`
9. `tier2Every` / `tier3Every`
10. Speed profile + batch/single-frame flags

Do **not** treat lowering `maxFastLanePIDs`, raising `chunkSize`, or removing hero PIDs as tuning knobs. In this app `maxFastLanePIDs` cannot be lowered to 4 through MCP.

## Persistence, permanent source, and Codemagic

### Runtime persistence

`SchedulerTuning` is stored in `AppSettings.schedulerTuning`. Settings are saved under UserDefaults key **`CarOBD.AppSettings.v1`**. `mcpSetTuning`, `mcpResetTuning`, and app `updateSettings` persist changes. Sanitized/defaults are applied when loading and when scheduler loops run.

On the **same installed app/device**, a Codemagic rebuild + reinstall can retain app data, but must not rely on that unless verified. Existing saved runtime values can override source defaults.

### Save selected values permanently

To make a tuning result independent of saved app state:

1. Export `carobd-scheduler-tuning.json`.
2. Map `schedulerTuning` fields into `SchedulerTuning.default` initializer values in `CarOBDiOS/Sources/CarOBDCore/Protocol/AppSettingsAndUnits.swift`.
3. Map `appSettings` fields (`pollingIntervalMs`, `tier2Every`, `tier3Every`, `fastSlowTiering`, `smartSensorPolling`, `batchMode01`, `singleFrameHint`, and separately `elmSpeedProfile`) into their app/source defaults only where appropriate.
4. Keep shipped clamps; run `sanitized()`.
5. Commit + push source; trigger **Codemagic**; reinstall a clean build; restore/re-measure. Do not overwrite unrelated saved user settings.

### Source references

- `CarOBDiOS/Sources/CarOBDCore/Protocol/AppSettingsAndUnits.swift` — `SchedulerTuning`, persisted `AppSettings`, clamps, backward-compatible decode.
- `CarOBDiOS/Sources/CarOBDApp/CarOBDApp.swift` — scheduler integration + MCP methods.
- `CarOBDiOS/Sources/CarOBDCore/MCP/MCPHttpServer.swift` — MCP schemas + router.
- `tools/carobd-mcp/server.js` — repo stdio bridge tools.
- `CarOBDiOS/Tests/CarOBDCoreTests/SchedulerTuningTests.swift` — clamp/default/persistence tests (not run in local verification).

## Safety boundaries

Runtime scheduler tuning changes only **how often read-only supported PIDs are requested**, batching/cadence, bounded timeouts, and slow-lane selection. It does not add:

- DTC clearing (`04`) or active test commands (`05`, `08`)
- ECU writes, actuators, coding, calibration, or service routines
- Arbitrary raw adapter-state commands
- Adapter header/filter mutation
- Removal of `OBDSafetyGuard`, strict read-only `mcpQueryOBD`, `.notConnected`, cancellation, or fail-closed validation

Vehicle speed/RPM throttle responsiveness can be compared, but **no tuning value should be promoted without a green Codemagic build + real hardware measurement.**

## Current verification

Implemented with static checks only. Required next:

```sh
cd CarOBDiOS
swift test
xcodegen generate
xcodebuild test ...   # app/Codemagic as configured
xcodebuild build ...  # unsigned release app on Codemagic
```

On rebuilt iPhone hardware, run a clean `stop_polling` baseline, verify `app_polling_active=false`, perform one-knob comparisons, restore/export, and only then commit measured chosen values for a subsequent Codemagic rebuild.

*Last updated: 2026-12-12.*
