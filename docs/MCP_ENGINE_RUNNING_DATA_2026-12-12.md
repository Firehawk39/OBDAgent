# Engine-running data collected — OBDAgent parked test

**Date:** 2026-12-12  
**Author:** `OpenCode AI agent`  
**App source build:** `c22313f69b69ae1858af3aa77e7f1b2da539b3ac`  
**MCP:** `http://192.168.1.4:8766/mcp`  
**Vehicle pack:** `Hyundai_i20_1.0_Turbo_BI3`  
**Adapter:** real ELM327 v2.1 + app-reported vehicle data while connected  
**Conditions:** user-confirmed parked + safe; engine started; no movement; parked idle, not realistic driving  
**Related full report:** `docs/MCP_CAR_TEST_REPORT_2026-12-12.md`  
**Related earlier raw artifact:** `local_data/mcp_capture/car_tuning_2026-12-12T07-08-26-827Z_raw.json`

## Scope correction

The raw per-PID p50/p95 checks in `car_tuning_2026-12-12T07-08-26-827Z_raw.json` were collected **parked; engine-state wasn’t independently verified at that first raw check**. The engine-running observations recorded here are **separate**. Conditions changed + metric history contaminated, so numbers are not a scheduler A/B or optimization proof.

## Vehicle safeguards

- Parked in safe location; no movement
- `Vehicle Speed=0`
- Engine idle
- No steering / acceleration / speed testing
- No DTC clear, active test, ECU write, actuator, coding, calibration, or vehicle control
- Only read-only MCP + read-only OBD `010C`, `carobd_get_*`, `carobd_set_tuning`, `stop_polling`, `stop_recording`
- No other OBD scanner intentionally used; external scanner contention not independently verified

## Raw app snapshot printed while app polling stopped

`carobd_get_live_pids` output:

```text
Vehicle Speed     = 0
Engine RPM        = 0
Throttle Position = 15.686274509803921
```

**This wasn’t proof of current engine-off or engine-on values.** App polling was stopped; these were app-exposed last/snapshot values. The app’s `mcpGetLivePids` source exposes current `liveValues` + `customValues`, not a guaranteed raw live query. **Speed `0` + parked + engine idle corroborate no movement; `Engine RPM=0` snapshot doesn’t disprove engine-on because current raw `010C` was then checked.** No per-PID rendered age was available.

## Raw engine-on check: `010C`

Command:

```text
010C   →   read-only RPM request
```

Actual response:

```text
7E804410C1202\r\r>
```

Frame contents:

```text
7E8       ECU response header
04        four response bytes
41        positive response to Mode 01
0C        PID RPM
12 02     RPM payload A B
```

CAN response `7E8`, response `41 0C`, payload `A=0x12`, `B=0x02`.

OBD-II RPM formula:

```text
RPM = ((A × 256) + B) / 4
    = ((0x12 × 256) + 0x02) / 4
    = ((18 × 256) + 2) / 4
    = (4608 + 2) / 4
    = 4610 / 4
    = 1152.5 rpm
```

**Recorded raw engine-on reading:** **RPM ≈ 1152.5**, speed `0`, parked idle. No further raw engine-on PIDs, no per-PID rate, no render timing, no fuel consumption or fuel-used before/after. 

**Fuel loss cannot be quantified**; app `Fuel used`, average consumption, or vehicle average fields printed in disconnected/snapshot checks aren’t reliable before/after evidence. No vehicle fuel reading was collected.

## Accumulated app scheduler snapshot while engine-on test was attempted

The app scheduler had **accumulated + contaminated history**. `app_polling_active=false` because app polling was stopped; `stop_recording`; not a clean per-window trial. No `reset_metrics`. No valid before/after claim.

Available accumulated fields returned in a `mcpSetTuning` response:

| Field | Value |
|---|---:|
| `fast_cycle_p50_ms` | 1659 |
| `fast_cycle_p95_ms` | 3294 |
| `fast_poll_cycle_ms` | 302 |
| `priority_poll_ms` | 281 |
| `priority_update_interval_ms` | 914 |
| `readout_publish_interval_ms` | 391 |
| `readout_publish_dropped` | 110 |
| `slow_poll_cycle_ms` | 59 |
| `snapshot_generation` | 9 |
| `snapshot_error_values` | `[]` |
| `snapshot_unavailable_values` | not shown empty in truncated output; no complete list recorded |
| `snapshot_stale_values` | present; complete list not captured |

**These are accumulated app-run values, not per-window optimization results.** No per-PID acquisition + render p50/p95 + age values available. No per-request timeout + retry breakdown available.

## Scheduler test attempted

Only knob:

```text
heroSecondaryEveryCycles
```

Recorded sequence attempted on currently installed `c22313f`:

1. `stop_polling`, `stop_recording`, verify `app_polling_active=false`
2. Save currently read `original=2`
3. Read `heroSecondaryEveryCycles=2`
4. Try numeric JSON integer `1`
   - `applied_keys=[]`
   - `invalid_keys=["heroSecondaryEveryCycles"]`
   - `unknown_keys=[]`
   - value remains `2`
5. Retry numeric string `"1"`
   - `applied_keys=["heroSecondaryEveryCycles"]`
   - `invalid_keys=[]`
   - `unknown_keys=[]`
   - value reads `1`
6. Restore numeric string `"2"`
   - `applied_keys=["heroSecondaryEveryCycles"]`
   - value reads `2`
7. Attempt repeated scheduler trial:
   ```text
   baseline 2  →  candidate 1  →  baseline 2
   ```
   - intended warm-up + measurement; exact `heroSecondaryEveryCycles=4` trial was not run in short retry; an earlier attempt referenced it but produced no output
   - **no per-trial output**
   - connection `SocketError: other side closed`, `ConnectTimeoutError`, `Connect Timeout Error`, `SocketError: other side closed`, or fetch failed
   - app can’t verify whether polling / knob state changed by timestamp
8. Once app responds while no longer in car + OBD disconnected, restore + verify `heroSecondaryEveryCycles=2`, `fastBatchTimeoutScale=1`, `pollingIntervalMs=150`, `app_polling_active=false`, `is_recording_csv=false`, etc.

**Only knob `heroSecondaryEveryCycles` had a verified temporary `1` + restored `2`. No other scheduler knob changed. `fastBatchTimeoutScale` test wasn’t run while engine-on.**

### Other knob test recorded after car disconnect

- `fastBatchTimeoutScale=0.9` numeric JSON + numeric string accepted + readback
- restore `fastBatchTimeoutScale=1`
- `mcpDouble` numeric JSON accepted on currently installed `c22313f`
- `fastBatchTimeoutScale=1`, `heroSecondaryEveryCycles=2`, `pollingIntervalMs=150` verified
- `connected=false`
- `app_polling_active=false`, `is_polling=false`, `is_polling_custom=false`, `is_recording_csv=false`

## MCP / source findings from engine-on period

- Pushed `c22313f` MCP transport was responding before engine test
- MCP `tools/list`, `carobd_get_status`, `carobd_get_tuning`, `carobd_get_live_pids`, `carobd_set_tuning`, etc. verified while connected
- Currently installed `c22313f` requires **numeric-string values for integer MCP knobs**; JSON numeric integer values return `invalid_keys`
- Numeric-string workaround verified + restored
- `mcpDouble` numeric JSON accepted on installed `c22313f`
- Local source patch added for `mcpInt` + `mcpDouble`, but **not committed/pushed/rebuilt/tested**
- **No measured scheduler knob improvement**; no proof “best possible”

## Unmeasured

- Real per-PID acquisition intervals + render intervals + source→render age
- p50/p95 + max per PID + render per PID
- Per-request queue + in-flight + response + retry + timeout + no-data + not-connected + partial details
- Slow-lane + custom + oil + coolant + GPF + knock + misfire per-window results
- Rendering + readout attribution per PID
- Screen-by-screen currently displayed + polled PIDs
- Repeated clean A/B + restore + regression + scoring + Pareto
- Realistic steady / acceleration / live-driving testing
- Source-only patch verification + Codemagic rebuild + reinstall + test
- Actual fuel used / saved + app vehicle average recovery

## Conclusion

Engine-running data obtained: **one valid raw `010C` reading of ~1152.5 RPM at parked idle**, speed `0`, app snapshot checks, an attempted `heroSecondaryEveryCycles` test with no results due connection loss, and accumulated contaminated app metrics. **Nothing from this engine-on period establishes which knob improves app speed or real-time data, and no claim is made that fuel waste can be recovered.** Keep app polling stopped; restore verified baseline `heroSecondaryEveryCycles=2`, `fastBatchTimeoutScale=1`, `pollingIntervalMs=150`, when MCP returns.
