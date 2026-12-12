# MCP Empirical Optimization Plan

*Document updated 2026-12-12 by **OpenCode AI agent**; P0/P1/hero fast-lane work is attributed to **Trae**.*

## Objective

Maximize realistic **live-data freshness and display speed for every currently displayed app value**, without introducing:

- lost reads
- errors or unsupported/unavailable values
- stale or falsely fresh data
- hero slowdown
- slow-lane starvation
- custom/PID regressions
- readout drops
- adapter/session failures
- rendering backlog
- changes outside read-only safeguards

The target is not merely the shortest `fast_cycle_p50`. It is a constrained, measured optimum across **hero + secondary + slow + custom + calculated + rendered** values, with no hidden tradeoffs.

## Honest current status

### Implemented in source

- Persisted `SchedulerTuning`
- MCP `carobd_get_tuning`
- MCP `carobd_set_tuning`
- MCP `carobd_reset_tuning`
- MCP `carobd_export_tuning`
- Clamped runtime knobs + shipped defaults
- `carobd_control_monitoring start_polling / stop_polling`
- `stop_polling` cancels dashboard, slow, legacy standard, legacy custom tasks
- `app_polling_active`, `is_polling`, `is_polling_custom`
- `carobd_control_monitoring stop_recording`
- `carobd_query_obd`, read-only guarded
- `carobd_get_logs`, including session trace
- `carobd_get_diagnostics`
- Aggregate `fast_cycle_p50`, `fast_cycle_p95`, slow/fast cycle times
- `snapshot_stale_values`, `snapshot_error_values`, `snapshot_unavailable_values`
- Readout `readout_publish_interval_ms`, `readout_publish_dropped`
- `SensorValue.updatedAt` internally
- Fixed hero `[RPM 0x0C, speed 0x0D, accelerator pedal 0x49]`; displayed label `Throttle`; optional throttle-position PIDs `0x11/0x45/0x47/0x4C` are log-only (`recordAllSensors`) and never displayed
- Max fast lane **6**, Mode 01 chunk size **3**, `.latency` vs `.bulk`
- Retry-only-missing, `.timeout`, `.notConnected`, cancellation, fail-closed read-only safeguards
- Full runtime knob list + protocol in `docs/MCP_SCHEDULER_TUNING.md`

### Not implemented

- `reset_metrics`
- Per-PID `updatedAt`, `age_ms`, acquisition intervals, render intervals
- Per-PID p50/p95/max + sample/error counts
- Per-request latency, queue wait, in-flight wait, response time, timeout/retry breakdown
- Per-PID `renderedAt`, source→render latency, render intervals
- Effective currently polled PID list + currently displayed PID list
- Fast/slow/custom `polled_this_cycle`, `requested`, `returned`, `missing`
- Metric snapshot + restore
- Tuning snapshot + restore
- Repeated-trial orchestration
- Warm-up + measurement windows
- Automatic knob sweep
- Baseline / A / B / restore scheduling
- Objective scoring + hard constraints
- Pareto frontier + robust winner selection
- Condition verification + abort thresholds
- Regression comparison + rollback
- Raw per-trial artifact export

### Not verified

- `swift test`
- Xcode app-target build
- Codemagic success for `955b0c8` or later
- Rebuilt iPhone app
- Reachable MCP server
- Real ELM327 clone + real vehicle data
- Any measured after-fix improvement
- Any claim that current/shipped knobs are optimal

## Current MCP knobs

Available through `carobd_set_tuning.values`:

```text
pollingIntervalMs
heroSecondaryEveryCycles
fastBatchTimeoutScale
fastFallbackRequestTimeoutSeconds
slowTickMsOverride
slowRequestTimeoutSeconds
slowFallbackTimeoutSeconds
slowSecondaryLimit
customRequestTimeoutSeconds
demandedCustomTickInterval
coolantIntervalTicks
tier2Every
tier3Every
fastSlowTiering
smartSensorPolling
batchMode01
singleFrameHint
```

Separate `carobd_control_monitoring`:

```text
set_speed_profile normal|fast|turbo
```

Fixed unless a separate source change + rebuild + retest is authorized:

```text
hero PIDs
maxFastLanePIDs = 6
mode01 chunkSize = 3
.latency / .bulk ordering
retry rules
safety rules
```

Oil temperature has no independent knob; `[ECM] Engine oil temperature` shares scheduled `22E001`. Coolant `STD_05` has `coolantIntervalTicks`. `mcpResetTuning` resets knobs, not metric history. `mcpResetTuning` does not reset `elmSpeedProfile`; use `set_speed_profile`.

## Required raw-timing precondition

Before **every** raw check, trial, baseline, or knob change:

1. `stop_polling`
2. Verify `app_polling_active == false`
3. Verify `is_polling == false`, `is_polling_custom == false`
4. `stop_recording`, verify `is_recording_csv == false`
5. No `scan_pids`, `probe_ecus`, `monitor_probe`, `carobd_query_obd`, `carobd_read_dtcs`
6. No `pollAllCustomPIDsOnce`, `queryCustomPID`, `queryCustomPIDs`, `mcpQueryOBD`, other MCP clients, external Car Scanner, diagnostic scanner, or phone user activity
7. Wait for in-flight work to finish/cancel; cancellation cannot reverse a CAN transaction already at the adapter
8. Confirm adapter received `>` and isn’t scanning/monitoring
9. Confirm no other process uses the same adapter

Only then begin. **All timing tests must have exclusive adapter access.**

For app-generated scheduler measurements, start only OBDAgent polling after external polling is silent; keep all other traffic silent. Stop app polling before reading independent raw checks or starting another trial.

## Physical / architecture limits

The app cannot make every value simultaneously instantaneous.

### Adapter / acquisition

- Single serialized ELM327 command channel
- One adapter transaction in flight at a time
- Clean single PID measured ~**0.15–0.19 s**
- Clean 3-PID measured ~**0.20–0.22 s**
- 4+ PID requests time out on tested clone
- `chunkSize=3`
- 3-PID responses aren’t necessarily one ISO-TP frame
- 12 PIDs require four 3-PID batches; measured ~**0.72 s** in isolation
- `maxFastLanePIDs=6`
- `.latency` preempts queued `.bulk`, not in-flight
- Slow in-flight reads can delay hero; scheduling can reduce likelihood, not cancel safe in-flight work
- Actual ELM response, ECU response, CAN bus, transport, adapter FIFO, headers/ISO-TP, timeout, retry, and request overhead contribute
- `queryCustomPIDs` / `22E001` can hold adapter
- Supported PIDs vary by ECU
- Actual rate depends on active PIDs + slow work + rendering + app overhead

### Scheduler

- Hero 3-PID frame every cycle
- Remaining fast + demanded every `heroSecondaryEveryCycles`
- Slow/custom separate `.bulk`
- `pollingIntervalMs` is sleep requested, not hard real-time period
- `cycleMs` + remaining sleep + `backoffMs`
- Auto backpressure can widen interval
- Slow tick `slowTickMs`, minus slow-cycle work
- Profile `intervalTicks`, `tier2Every`, `tier3Every`, `demandedCustomTickInterval`, `coolantIntervalTicks`
- `pollInterval` uses max configured + profile minimum
- Shared command groups use shortest member interval; individual shared PIDs can’t always have independent schedules
- `smartSensorPolling`, `isRecordingCSV`, `nil` demand, active page/demand, core always-on PIDs, `offlineECUHeaders`, `supportedStandardPIDs`
- `fastSlowTiering` changes intervals but doesn’t create adapter bandwidth

### Display

- Latest-wins `ReadoutGate`, currently **≤10 Hz**
- Skipped readout flushes dropped, never queued
- Numeric readouts un-animated
- Visual arcs/needles/bars use render-only spring smoothing
- Actual visible update can’t exceed acquired + published source update
- Rendering rate ≠ acquisition rate
- Sampling `freshness` ≠ actual physical value changed
- Fullscreen / hidden views affect demand
- UI readout cadence currently fixed unless source changed

### Hardware / test conditions

Same results require same vehicle, ignition, engine, speed/RPM/throttle region, adapter, protocol, app build, phone, iOS, battery, BLE/Wi-Fi quality, vehicle pack, supported PIDs, active page, rendering mode, settings, adapter profile, slow-lane load, temperature, and realistic steady/live driving conditions. Cannot promote demo/mock data.

## Instrumentation required

### `SchedulerTelemetry` recorder

Add a recorder feeding MCP; preserve existing logs. Store bounded ring buffers. Store timestamps using monotonic clock for intervals; wall-clock only for reports. Reset explicitly.

#### Per-PID metrics

For keys `STD_`, `CUST_`, `CALC_`, plus text/custom keys:

```text
key, name, unit, source_type
value, raw_value, converted_value, status
supported, displayed, demanded, polled_this_cycle, requested, returned, missing
scheduled_tier, interval_ticks, command_group
value_updated_at, acquired_at, rendered_at, updatedAt alias
last_acquired_at, last_rendered_at, last_attempted_at, last_success_at, last_error_at
age_ms_at_render, source_to_render_ms
acquisition_interval_ms p50 / p95 / max
render_interval_ms p50 / p95 / max
age_ms_at_read p50 / p95 / max
sample_count, render_count, error_count, timeout_count, stale_count, unavailable_count
retry_count, missing_retry_count, no_data_count, negative_response_count, decode_error_count
last_error, last_outcome
sample_value_changed_at, value_change_interval_ms p50 / p95 / max
```

#### Request metrics

```text
request_id, session_generation, lane, command, header, pids_or_custom_ids
command_group, batch_size, chunk_size
requested_at, queued_at, in_flight_at, responded_at, rendered_at
queue_wait_ms, in_flight_ms, adapter_response_ms, app_processing_ms
request_duration_ms, scheduler_interval_ms
timeout_ms, retries, retry_pids, retry_reason
priority .latency / .bulk
outcome success / partial / no_data / timeout / negative / decode_error / not_connected / cancelled
pids_returned, pids_missing, pids_errored
```

#### Scheduler snapshot

```text
cycleIndex, slowTick
fastCycleMs p50 / p95 / max
slowCycleMs p50 / p95 / max
heroToPoll, restToPoll, polledThisCycle
secondaryStandardToPoll, customToPoll, textChanges
always_on, core, demanded, displayed
fastLaneRequestIDs, slowLaneRequestIDs
applied_scheduler_tuning
batchTimeout, adaptiveBaseBatchTimeout, adaptiveP95, fallbackTimeout
pollingIntervalMs, backoffMs, strainedStreak, calmStreak
slowTickMs, tier2Every, tier3Every
app_polling_active, is_recording_csv, smartSensorPolling
app_tab, selectedLivePage, visiblePIDs
renderPublishDropped, renderPublishIntervalMs
snapshot_stale_values, snapshot_error_values, snapshot_unavailable_values
```

### MCP tools to add

1. **`carobd_get_per_pid_metrics`**
   - optional `keys`, `reset_after_read`, `window_seconds`
   - output per-PID records + freshness + `updatedAt`
2. **`carobd_get_request_metrics`**
   - optional lane, command, key, outcome
   - output bounded recent + aggregate request timings
3. **`carobd_get_active_pids`**
   - output `displayed`, `demanded`, `hero`, `rest`, `slow`, `custom`, `core`, `effective`, `supported`
4. **`carobd_reset_metrics`**
   - clear aggregate + per-PID + request history without changing tuning or sensor values
5. **`carobd_capture_baseline`**
   - verify quiescence + save knob snapshot + reset metrics + return baseline ID
6. **`carobd_snapshot_tuning`**
   - save `SchedulerTuning`, related `AppSettings`, `elmSpeedProfile`, perhaps metric snapshot
7. **`carobd_restore_tuning`**
   - restore snapshot by baseline ID + verify applied values
8. **`carobd_run_tuning_trial`**
   - run one knob / values patch + warm-up + measure + stop + restore + report
9. **`carobd_run_tuning_experiment`**
   - `mode: baseline | single_knob_sweep | ab_test | multi_knob | pareto`
   - `knob`, `values`, `baseline`, `repetitions`, `warmup_seconds`, `measure_seconds`
   - `objective`, `constraints`, `restore_baseline`, `dry_run`, `label`
   - output per-trial metrics + score + rejected reasons + winner + raw JSON artifact
10. **`carobd_score_tuning`**
    - score an already-captured measurement against explicit objective + constraints

### Existing `carobd_export_tuning`

Extend export, not replace it, to include:

- selected runtime + permanent source knobs
- baseline/final measured comparison
- per-PID before/after
- trial artifacts
- environment + conditions
- app version + adapter + vehicle + protocol
- git commit + Codemagic artifact ID

## Optimization objective

### Hard constraints

Reject any trial that causes or worsens:

- `.notConnected`, transport failure, cancellation, adapter reset
- new `.error`, `.unavailable`, `.stale`
- hero `STD_0C`, `STD_0D`, `STD_49` loss
- hero p50/p95 regression
- per-displayed-PID p95 age regression
- per-displayed-PID acquisition period regression
- slow-lane starvation
- slow PID + custom PID regression
- `22E001`, coolant `STD_05`, oil temp regression
- `snapshot_*` growth
- readout drop growth
- unknown/invalid MCP keys
- any trial value not applied
- any test where `app_polling_active` wasn’t verified stopped before starting
- any trial with contamination or changed test conditions
- any new adapter timeout, retry explosion, `NO DATA`, negative response, decode error
- any trial violating read-only safety

Set explicit regression tolerance; don’t silently trade one value’s loss for another’s gain.

### Primary minimization, among valid trials

```text
worst_displayed_pid_age_p95
+ worst_displayed_pid_acquisition_period_p95
+ hero_age_p95
+ hero_acquisition_period_p95
+ render_source_to_render_p95
+ readout_publish_dropped_delta
```

Consider `fast_cycle_p50/p95`, `slow_poll_cycle_ms`, `priority_update_interval_ms`, `render_publish_interval_ms`, and `app_polling_active` diagnostics.

A weighted score can be added only with explicit per-PID weights. First produce a **Pareto frontier** across hero vs. secondary vs. slow vs. custom vs. rendering. Choose a robust knee, not the single fastest hero result. Reject winners that aren’t reproducible across repeated A/B baseline trials or shift under adapter contention.

### Separate sampling freshness from actual value change

`updatedAt` proves a new reading was acquired, not that the vehicle physically changed. Track `value_changed_at`, `value_change_interval`, and raw vs. converted value. Don’t claim “fresh” if sampling was recent but no physical change occurred. Optimize realistic live data, not synthetic churn.

## Trial values

### First safe sweeps

1. `pollingIntervalMs`
   - e.g. `50, 75, 100, 150, 200, 300, 500, 800, 1000, 1500`
   - final constrained by actual floor; can’t create adapter capacity
2. `heroSecondaryEveryCycles`
   - `1, 2, 3, 4, 6, 8`
   - check hero vs. secondary tradeoff
3. `fastBatchTimeoutScale`
   - `0.5, 0.75, 1.0, 1.25, 1.5`
4. `fastFallbackRequestTimeoutSeconds`
   - `0.15, 0.25, 0.4, 0.6, 0.8, 1.2`
5. `slowTickMsOverride`
   - `0` auto + `300, 500, 750, 1000, 1500, 3000`
6. `slowSecondaryLimit`
   - `1, 2, 3, 4, 5, 6`
7. `slowRequestTimeoutSeconds`, `slowFallbackTimeoutSeconds`, `customRequestTimeoutSeconds`
8. `demandedCustomTickInterval`
9. `coolantIntervalTicks`
10. `tier2Every`, `tier3Every`
11. `smartSensorPolling`, `recordAllSensors`, `fastSlowTiering`, `batchMode01`, `singleFrameHint`
12. `set_speed_profile normal / fast / turbo`

Do not lower `maxFastLanePIDs`; `4` is not a harmless trial on this app. Don’t reduce hero `[RPM, speed, accelerator-pedal Throttle 0x49]`. Slow tier must be measured over its actual longer intervals.

### Requires separate source experiment + rebuild + test

- `maxFastLanePIDs`, e.g. test safe higher totals only if evidence justifies; no need to test `4`
- `mode01 chunkSize`; test `4` only against measured `4+` timeout finding; don’t assume
- Hero PID alternatives: accelerator pedal `0x49`, intake pressure `0x0B`, engine load `0x04`, O2/commanded lambda `0x44`, etc.; only if product requirements permit
- Adaptive base min/max/initial/multiplier (`0.6`, `2.0`, `0.8`, `2×p95`)
- Slow in-flight scheduling / don’t schedule `.bulk` while hero due
- `.latency` / `.bulk` fairness
- `ReadoutGate.minInterval`, currently `0.1s`
- `GaugeMotionEngine` spring stiffness/damping; visual smoothing isn’t numeric freshness
- Per-PID individual shared-command scheduling
- Freshness lifetimes
- UI demand expansion / rendering changes

## Reproducible experiment protocol

### Phase 0 — Prerequisites

1. Codemagic green for exact source commit.
2. Rebuild + reinstall iPhone app.
3. Enable Local MCP.
4. Set `CAROBD_MCP_URL=http://<iphone-ip>:8766/mcp`.
5. Connect real ELM327 clone; verify protocol, headers, adapter model/firmware.
6. Confirm supported PIDs, ECU discovery, real (not demo/mock) vehicle data.
7. Confirm stable adapter + vehicle conditions.
8. Record app version, iPhone/iOS, source commit, settings, active page, adapter profile, protocol, VIN/vehicle pack if permitted.
9. Save `carobd_get_tuning`, `carobd_export_tuning`, speed profile, relevant `AppSettings`.

### Phase 1 — Baseline physical floor

With **`stop_polling`, `stop_recording`, exclusive adapter access**, verify quiescence. Measure clean raw adapter floor separately only when safe/read-only:

- one supported PID repeated
- 3 supported PIDs repeated
- tested `4+` supported PIDs repeated to verify timeout finding
- maximum six fast-lane PIDs in chunks
- slow `22E001` in isolation
- each slow custom command group in isolation
- same PID + 3-PID + slow contention

Do not infer app scheduler optimum from isolated adapter measurements.

### Phase 2 — Clean app baseline

1. Restore known shipped knobs or saved baseline.
2. Choose `smartSensorPolling`, recording, active page, speed profile.
3. `stop_polling`, `stop_recording`, verify `app_polling_active=false`.
4. `reset_metrics`, when implemented; until then restart app or report contaminated history.
5. Start only OBDAgent polling.
6. Warm up stable baseline.
7. Collect repeated measurement windows.
8. Stop polling.
9. Capture per-PID + request + scheduler + snapshot + render metrics.
10. Repeat baseline to measure noise + drift; restore baseline between repetitions.

### Phase 3 — One knob at a time

For each knob:

1. `stop_polling`, verify quiescence.
2. Save baseline + reset metrics.
3. Apply only one patch through `carobd_set_tuning`.
4. Verify `applied_keys`, `unknown_keys`, `invalid_keys`, `ok`, `saved`.
5. Read back full `tuning`.
6. Start polling; no external queries.
7. Warm up.
8. Measure the same windows + conditions.
9. Stop polling.
10. Evaluate constraints + objective.
11. Restore baseline; verify restore.
12. Repeat accepted candidates against baseline in A/B order.

### Phase 4 — Pareto + multi-knob

1. Run targeted multi-knob search only after one-knob bottlenecks are known.
2. Preserve repeated rejected trials + reasons.
3. Generate Pareto frontier.
4. Pick robust winner, not luckiest trial.
5. Run repeated worst-case tests: slow `22E001`, `22E00A`, `22E00D`, `22E009`, `22E002`, full custom page, chart page, fullscreen, cockpit, high render load, low RPM/idle + high-speed/realistic conditions where safe.
6. Run restore baseline + chosen candidate + restore + chosen repeated comparisons.
7. `stop_polling`, verify quiet, `stop_recording`.
8. Export `carobd-scheduler-tuning.json` + raw trial results.
9. Restore best known or chosen baseline if not proceeding.

### Phase 5 — Permanent source + Codemagic + clean retest

1. Apply only evidence-backed chosen values as source defaults + docs + test expectations.
2. Run `swift test`, app build, XcodeGen, Codemagic.
3. Rebuild + reinstall clean artifact.
4. Restore known app state; verify chosen values after restart.
5. Repeat clean baseline + chosen + restore reproducibility tests.
6. Commit + push only after verification; do not claim “best possible” from source-only checks.

## Scoring worksheet per trial

```text
trial_id, label, knob_patch, baseline_id
applied?, saved?, unknown/invalid keys?
repetitions, warmup, measure_seconds
conditions, contamination_notes
app_polling_before_stop?, app_polling_active_during_trial?, external_traffic?
app_tab, visiblePIDs, demandedPIDs, effectivePIDs
render_settings, speed_profile, smart_polling, recording
fast_cycle_p50/p95/max
slow_cycle_p50/p95/max
hero acquisition + age + render p50/p95/max
all-displayed acquisition + age + render p50/p95/max
worst-displayed acquisition + age + render p50/p95/max
slow/custom regressions
snapshot_stale/error/unavailable added
readout_publish_dropped added
adapter timeouts/retries/errors added
app_polling_active_end, restored_baseline
hard_constraint_failures[]
objective_score, pareto_notes, confidence
```

## Immediate plan with what exists today

Until missing tools are implemented, use current `carobd_get_tuning` + `carobd_set_tuning` + `carobd_export_tuning` + `carobd_control_monitoring` + `carobd_get_logs`, but **do not claim perfect optimization**. Session trace can supply request timestamps where available; scheduler p50/p95 are insufficient per-PID proof.

### Next concrete implementation sequence

1. **Verify current Codemagic + rebuild + MCP + real adapter.**
2. **Add `reset_metrics`.**
3. **Expose per-PID `updatedAt`, `age`, acquisition + render intervals, sample/error counts, currently displayed/polled PIDs.**
4. **Instrument session request queue + response + retry timing + outcomes.**
5. **Add snapshot/restore for knobs + metrics.**
6. **Add `carobd_run_tuning_trial`, reusing `stop_polling`, verify quiescence, `reset_metrics`, `mcpSetTuning`, `start_polling`, warm-up, measure, `stop_polling`, collect, restore.**
7. **Add one-knob sweep + repeated baseline + scoring + rejected constraints.**
8. **Run actual experiments; generate raw JSON + measured recommendation.**
9. **Commit chosen evidence-backed source defaults + docs; Codemagic; clean rebuild; repeat; export.**

No source knob should be permanently changed merely because it can now be changed at runtime. **Only measured, reproducible, constraint-satisfying improvements count.**
