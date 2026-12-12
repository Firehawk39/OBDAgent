# Car Test — Next Phase Execution Runbook

**Trigger phrase:** `I am in my car`

**Prepared against:** `599fde3` + later Codemagic-built source
**Document status:** execution plan only; no live testing has run
**Default mode:** test the **already implemented runtime knobs**; no source changes or rebuilds during the car test

*Document updated 2026-12-12 by **OpenCode AI agent**; P0/P1/hero fast-lane work is attributed to **Trae**.*

## Activation rule

When the user says **`I am in my car`**, execute this runbook **only after confirming preflight**. If a required condition is missing, run only safe preflight checks, stop, and say exactly what is missing.

This is **parked, read-only diagnostic testing**. Do not tune while driving.

## Safety first

Required before execution:

- Vehicle **parked in a safe place**, parking brake applied
- No vehicle movement; do not ask the driver to drive during tuning
- No hazards, ignition/fire hazards, or other people in danger
- Ignition + engine state chosen only if safe; otherwise test adapter/UI scheduling without engine
- Realistic **parked idle** testing only unless separately authorized outside this runbook
- Do **not** test speed/throttle dynamics while parked; don’t claim driving responsiveness
- Do not clear DTCs, clear codes, activate tests, write ECU, use actuators, coding, calibration, or service routines
- Keep app in read-only/fail-closed safe mode
- Keep external scans, Car Scanner, other OBD tools, and other MCP clients disconnected

Speed/RPM/throttle scheduling can be measured at idle, but **actual speed response and realistic acceleration cannot be verified in a parked vehicle.** Do not infer that out.

## Prerequisites

All required before meaningful tuning:

1. **Repository source**
   - `git status` clean
   - current source committed/pushed if building from repo
   - Codemagic checks **green** for exact source commit
   - no failed `swift test`, app build, XcodeGen, or packaging
2. **Rebuilt iPhone app**
   - latest artifact containing `SchedulerTuning` + MCP + `stop_polling`
   - reinstalled
   - **not** an older IPA
   - app version/source commit recorded if available
3. **MCP**
   - iPhone + OBDAgent app open
   - Connect → **Local MCP Server** enabled
   - app shows reachable URL, normally `http://<iphone-ip>:8766/mcp`
   - repo bridge `node tools/carobd-mcp/server.js`, or equivalent MCP client
   - `CAROBD_MCP_URL=http://<iphone-ip>:8766/mcp`, or explicitly call `carobd_set_target`
   - `tools/list` succeeds
   - `carobd_get_status`, `carobd_get_tuning`, `carobd_get_diagnostics`, `carobd_get_logs`, `carobd_export_tuning`, `carobd_set_tuning`, `carobd_control_monitoring` available
4. **Adapter**
   - real ELM327 clone; **not** app demo mode
   - correct BLE/Wi-Fi connection + transport
   - protocol + headers + ECU discovery
   - supported PIDs checked
   - adapter otherwise idle
   - no hardware disconnects
5. **Known clean baseline**
   - shipped `mcpResetTuning`, **then verify `carobd_get_tuning`**, or save current `carobd_export_tuning`
   - `set_speed_profile` saved + restore value
   - `smartSensorPolling`, `batchMode01`, `singleFrameHint`, `fastSlowTiering`, recording state recorded
   - active app screen + selected live page recorded
   - displayed PIDs recorded
   - no previous trial left a knob applied
   - metric-history contamination acknowledged: **`reset_metrics` is not implemented**; `stop_polling` doesn’t reset p50/p95/history; `mcpResetTuning` resets knobs, not metrics. Restart app for truly clean aggregate baseline if practical; otherwise label results contaminated.
6. **User-specified scope**, if any
   - key screens/PIDs; default all currently displayed standard + custom + calculated values
   - which regressions are unacceptable
   - baseline profile `normal`, `fast`, `turbo`, or current

## Preflight MCP checks

Run in order.

### 1. Confirm repository state

```text
git rev-parse HEAD
git status --porcelain
git rev-parse origin/main
```

Don’t commit generated `local_data`, parser artifacts, app logs, or secrets.

### 2. Connect + list

```json
{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}
```

Call:

```text
carobd_set_target { "url": "http://<iphone-ip>:8766/mcp" }   // bridge-level, if needed
carobd_get_status {}
carobd_get_tuning {}
carobd_get_diagnostics {}
```

Save `local_data/mcp_capture/car_tuning_<timestamp>_preflight.json`.

### 3. Quiesce

```text
carobd_control_monitoring { "action": "stop_polling" }
carobd_control_monitoring { "action": "stop_recording" }
```

Confirm:

```text
app_polling_active == false
is_polling == false
is_polling_custom == false
is_recording_csv == false
```

Confirm no `scan_pids`, `probe_ecus`, `monitor_probe`, `carobd_query_obd`, `carobd_read_dtcs`, `mcpQueryOBD`, `pollAllCustomPIDsOnce`, `queryCustomPID`, `queryCustomPIDs`, or external scanner is in flight.

**Until `app_polling_active=false`, no raw timing check.** `app_polling_active` reports tracked app polling tasks; separately verify untracked one-shots + external traffic + adapter `>` prompt.

### 4. Save baseline

```text
carobd_export_tuning {}
carobd_get_tuning {}
```

Save raw output. Keep baseline tuning dictionary + `app_settings` + `elmSpeedProfile`. `carobd_export_tuning` doesn’t save metric history.

### 5. Restore known baseline

Use saved current baseline or shipped defaults:

```text
carobd_reset_tuning {}
```

**Do not reset if user wants preserve current custom tuning.** Restore saved `app_settings`, `schedulerTuning`, `applied_keys`, speed profile instead.

Apply through `carobd_set_tuning`, not direct storage. Verify `ok`, `applied_keys`, no `invalid_keys`, no `unknown_keys`, then read back `tuning` + `app_settings`.

Restore speed profile separately:

```text
carobd_control_monitoring { "action": "set_speed_profile", "value": "fast" }
```

Use saved `normal` / `fast` / `turbo`, not raw `ELMSpeedProfile` string.

## Test Track A — what can run in the car now

This uses only tools already implemented. No source changes. **No per-PID proof claim.**

### Fixed test conditions

Record:

```text
screen, selectedLivePage, displayedPIDs
vehicle parked / engine idle / ignition
RPM range / throttle testing limit
speed=0
temperature + voltage stable enough
adapter model / transport
app + source build
baseline profile + knobs
metric history contaminated or restarted clean
```

### Raw adapter floor checks

**App polling stopped + exclusive adapter.** Time each read-only query, capture response + error. Warm up first.

Required reads, if supported:

```text
010C      RPM
010D      speed
0111     →  checked historically; **`0x11` is log-only (full-recording scope) in the current registry; displayed `Throttle` uses `0x49`.**
010C0D11  RPM + speed + throttle
```

Careful test, knowing tested clone says 4+ time out:

```text
010C0D1149   4 PIDs — expect timeout/failure on tested clone; don't treat as app failure if reproduced
```

Custom read only if supported + safe:

```text
22E001    Hyundai/Kia `22E001`, read-only; 0.61s 8-frame UDS measured historically
```

Confirm `.notConnected`, timeout, `NO DATA`, negative response, decode error, partial response. Never send `04`, `05`, `08`, write commands, or adapter-state commands.

Raw parked results cannot establish realistic speed/acceleration response.

### App scheduler test

Required measurement shape per trial:

```text
1. stop_polling + stop_recording; verify quiet
2. save current knobs
3. apply exactly one changed knob
4. verify applied + saved + no unknown/invalid keys
5. start_polling
6. warmup_seconds = 5
7. measure_seconds = 20   (at least 3 repetitions for accepted candidates; slow PIDs need longer horizon)
8. stop_polling; verify app_polling_active=false
9. read carobd_get_tuning + carobd_get_diagnostics + carobd_get_live_pids + bounded carobd_get_logs
10. restore baseline + verify
```

Do **not** run my independent MCP query/probe while app polling. `carobd_get_tuning` reads scheduler output, not raw adapter injection. Keep app + conditions identical.

Because `reset_metrics` isn’t available, **within-window p50/p95 cannot be isolated from accumulated app history**. Report aggregate readings as `accumulated`, not per-window proof. Use **repeated restarted-clean A/B** only if app can restart; otherwise run relative trend + reject inability to score cleanly. Never claim global optimization from contaminated samples.

### Baseline / candidate trial matrix

Run baseline interleaved `A → candidate → A`, one knob at a time. Revert any candidate that causes regression.

#### Candidate 1 — `heroSecondaryEveryCycles`

```text
baseline 2
values   1, 3, 4, 6, 8   (clamped 1…12)
```
Check hero freshness vs. secondary + slow + custom; `1` sends rest every cycle, higher frees hero but slows secondary.

#### Candidate 2 — `pollingIntervalMs`

```text
baseline 150
values   50, 75, 100, 150, 200, 300, 500   (clamped 50…1500)
```
Check actual `fast_cycle`, rendering, backoff, errors. Can’t beat hardware floor.

#### Candidate 3 — `fastBatchTimeoutScale`

```text
baseline 1.0
values   0.5, 0.75, 1.0, 1.25, 1.5   (clamped 0.5…1.5)
```
Check timeout + retry explosion + lost PIDs; too short can hurt freshness.

#### Candidate 4 — `fastFallbackRequestTimeoutSeconds`

```text
baseline 0.4
values   0.15, 0.25, 0.4, 0.6, 0.8, 1.2   (clamped 0.15…1.5)
```
Check partial recovery + retry cost + `.notConnected` + lost hero/secondary.

#### Candidate 5 — `slowSecondaryLimit`

```text
baseline 6
values   1, 3, 4, 5, 6   (clamped 1…6; note `4` here means slow-lane total 4, not forbidden Mode01 4-PID requests)
```
Check hero protection vs. secondary + slow refresh + per-PID starvation.

#### Candidate 6 — `slowTickMsOverride`

```text
baseline 0 (auto)
values   300, 500, 750, 1000, 1500, 3000, 5000   (`0`, or clamped 300…5000)
```
Check slow/custom freshness + hero contention + in-flight blocking; don’t infer per-PID intervals.

#### Candidate 7 — slow + custom timeouts

```text
slowRequestTimeoutSeconds      baseline 0.8; values 0.3…2.0
slowFallbackTimeoutSeconds     baseline 0.4; values 0.1…1.0
customRequestTimeoutSeconds    baseline 0.8; values 0.3…2.0
```
One knob per trial. Check slow/custom retention + error + hero regression.

#### Candidate 8 — scheduling intervals

```text
demandedCustomTickInterval   baseline 3;   values 1, 2, 3, 5, 8
coolantIntervalTicks         baseline 3;   values 1, 3, 5, 10
tier2Every                   baseline 3;   values 1, 2, 3, 5, 8
tier3Every                   baseline 15;  values 3, 10, 15, 30
```
Remember profile `intervalTicks` imposes minimum; shared command groups use shortest member. Use sufficiently long measurement horizons.

#### Candidate 9 — flags + profile

```text
batchMode01       baseline true;   false
singleFrameHint   baseline true;   false
smartSensorPolling baseline true;  false   // increases load; check regression
fastSlowTiering   baseline true;   false   // increases load; check regression
set_speed_profile normal | fast | turbo
```

Do **not** lower `maxFastLanePIDs`, raise `chunkSize`, or remove hero PIDs.

### Required checks per trial

#### Hero

```text
STD_0C RPM
STD_0D speed
STD_49 // displayed `Throttle`; source accelerator pedal `0x49`, former `STD_11` log-only
```
At parked idle, check `STD_0D=0` isn’t misread as loss; `STD_0C` + `STD_49` can still be checked. `speed=0` means no actual speed responsiveness. Check `freshness`, snapshot status, rendering update, `fast_cycle_p50`, `fast_cycle_p95`, `priority_update_interval_ms`, `readout_publish_dropped`, error counts in logs.

#### All displayed

For every visible key `STD_`, `CUST_`, `CALC_`, and text PID:

```text
fresh / stale / error / unavailable
value + rendering updating
snapshot status + logs
```

Cannot calculate per-PID p50/p95 + `updatedAt`, acquisition intervals, render intervals, or acquisition→render age **from current MCP output**. Report those as unmeasured, not zero. Session trace can help where per-request timestamps exist; it can’t fill every missing metric.

#### Slow + custom

Check `STD_05`, oil `[ECM] Engine oil temperature`, other visible slow PIDs, `22E001`, `22E00A`, `22E00D`, `22E009`, `22E002`, `CUST_`, `CALC_`, slow cycle + starvation. Coolant/oil refresh slower; don’t require instant. Coolant `STD_05` schedule differs from oil temp.

#### Scheduler + adapter

```text
fast_poll_cycle_ms
slow_poll_cycle_ms
fast_cycle_p50_ms
fast_cycle_p95_ms
slow + custom errors
snapshot_stale_values added
snapshot_error_values added
snapshot_unavailable_values added
readout_publish_dropped added
app_polling_active end state
```

Reject `.notConnected`, adapter disconnect, timeouts/retries explosion, `NO DATA`, negative response, decode error, `snapshot_*` growth, readout drops, conditions changed, unapplied knob, contaminated baseline.

### Hard constraints + verdict

Reject any trial with:

- Hero regression
- Any currently displayed PID regression
- Slow-lane starvation
- New stale/error/unavailable readings
- Readout/render loss
- Adapter/session failure
- Conditions not matching baseline
- Unapplied/invalid/unknown knob
- Contamination

Otherwise compare currently measurable p50/p95 + snapshot + slow + readout + logs. Since per-PID metrics aren’t available, verdict must be **“promising on aggregate; not proven per-PID”**, not “best possible.”

A trial can be rejected. `carobd_set_tuning` clamping doesn’t make a value safe; verify applied value + measured result. No trial permanently changes source unless separate Codemagic phase is authorized.

## Output artifact

Save raw trials + report to:

```text
local_data/mcp_capture/car_tuning_<timestamp>.json
local_data/mcp_capture/car_tuning_<timestamp>.md
```

Do not commit `local_data`. Report:

```text
timestamp, conditions, app + adapter + vehicle + protocol
source commit + Codemagic artifact
baseline + saved restore
every knob + applied value + readback
repetitions + warmup + measurement duration
all currently available metrics + deltas
fresh/stale/error/unavailable + logs
which checks were unmeasured
candidate + baseline + restore reproducibility
hard rejects + regressions
confidence + contamination
recommendation + permanent source patch + rollback
```

### Required final restoration

1. `stop_polling`
2. `stop_recording`
3. Restore baseline knobs + `applied` verification
4. Restore speed profile
5. Verify `app_polling_active=false`
6. Verify no scan/monitor/query still running
7. `carobd_export_tuning`

If a candidate has not passed **repeated restored-clean comparisons + no regressions + real per-PID checks**, restore baseline; don’t call it best possible.

## Test Track B — implement full automatic methodology first (not in-car source work)

Only if user chooses **implement next phase** before the car test:

1. `reset_metrics`
2. Per-PID + request instrumentation
3. `updatedAt`, age + acquisition + render + p50/p95 + error metrics
4. Currently displayed + effective PIDs
5. Snapshot + restore
6. `carobd_run_tuning_trial`
7. `carobd_run_tuning_experiment`
8. Scoring + Pareto + rollback + repeated condition checks

Then Codemagic + rebuild + reinstall + **repeat this runbook**. Requires source verification, app rebuild, adapter, vehicle, realistic test scenario, per-PID baseline + accepted trial outputs. Cannot implement a rebuild + test it in-car without those.

## Next verification source instructions

```sh
cd CarOBDiOS
swift test
xcodegen generate
```

App + Codemagic build must also run. On rebuilt hardware:

```text
stop_polling → verify app_polling_active=false
stop_recording
capture baseline
run trials
stop_polling
export
restore
```

## What cannot be claimed in parked idle testing

- Real speed response
- Acceleration + throttle dynamics
- Steady highway + realistic driving freshness
- Per-PID global optimization
- “Best possible” for all app values
- Source permanence or Codemagic success
- No deficit across untested screens + sensors

**On trigger `I am in my car`, begin with preflight. Ask only for a missing required item. Stop safely if vehicle isn’t parked or conditions aren’t safe.**
