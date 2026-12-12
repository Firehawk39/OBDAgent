# OBDAgent parked raw-data test report

**Date:** 2026-12-12  
**Author:** `OpenCode AI agent`  
**Test scope:** parked, read-only raw adapter checks + quiescence verification  
**App source commit:** `c22313f69b69ae1858af3aa77e7f1b2da539b3ac`  
**Codemagic:** `OBDAgent iOS 15+ Unsigned IPA (iPhone SE Baseline)` — completed / success  
**MCP:** `http://192.168.1.4:8766/mcp`  
**Adapter:** `ELM327 v2.1`, real OBD, `ATDPN=6` class protocol not rechecked in this test; app reported protocol-capable connection  
**Vehicle pack:** `Hyundai_i20_1.0_Turbo_BI3`  
**Vehicle:** user-confirmed parked + safe + no movement; parking brake inferred requested, not independently inspected  
**Vehicle/engine dynamic state:** parked idle readings; engine state not otherwise verified; speed `0`  
**Raw JSON artifact:** `local_data/mcp_capture/car_tuning_2026-12-12T07-08-26-827Z_raw.json`

## Conditions

- App polling stopped
- Recording stopped
- `app_polling_active=false`
- `is_polling=false`
- `is_polling_custom=false`
- `is_recording_csv=false`
- No app scheduler knobs changed
- No scans, probes, monitor, external scanner, raw vehicle write, DTC clear, active test, actuator, coding, or calibration
- No external adapter queries by me while app scheduler polling; raw checks were run only while app polling stopped
- User-requested parked + safe testing
- Conditions are **parked idle**, not realistic speed/acceleration
- App scheduler metric history was **contaminated**; no `reset_metrics`; no valid per-window app p50/p95

## MCP verification

`initialize`, `tools/list`, `carobd_get_status`, `carobd_get_tuning`, `carobd_get_live_pids`, `carobd_set_tuning`, `carobd_reset_tuning`, `carobd_export_tuning`, `carobd_control_monitoring`, `carobd_get_diagnostics`, `carobd_get_logs`, `carobd_run_health_check` available.

Connected: **39 supported PIDs**, **2 ECUs**, **DTC count 0 at preflight**.

**Root cause fixed in `c22313f`:** `MCPHttpServer` could `close(fd)` before async response writing. Connection handling now awaits response construction + writing + only then closes. Tailscale references + `utun` preference removed.

## Supported PIDs checked

| Feature | PID / command | Supported | Result |
|---|---|---:|---|
| RPM | `0x0C` / `010C` | yes | valid |
| Speed | `0x0D` / `010D` | yes | valid; `0` parked |
| Throttle | `0x11` / `0111` | yes | valid |
| Coolant | `0x05` / `0105` | yes | valid |
| Engine load | `0x04` / `0104` | yes | valid |
| Intake pressure | `0x0B` / `010B` | yes | valid |
| Accelerator pedal D | `0x49` / `0149` | yes | valid; **not lambda** |
| Commanded equivalence ratio | `0x44` / `0144` | yes | valid |
| `[ECM] Engine oil temperature` | `22E001` | yes | valid |
| `[ECM] Battery voltage` | `22E001` | supported app-side; not isolated raw test | not independently verified here |

## Single-PID reads

Repeated **5× per command**, successful valid responses only. `elapsed_ms` includes MCP HTTP + app + adapter + ECU + response overhead. p50/p95 computed over successful samples; **all samples were successful**.

| Command | Check | p50 ms | p95 ms | min ms | max ms |
|---|---|---:|---:|---:|---:|
| `010C` | RPM | 181.783 | 183.978 | 152.899 | 183.978 |
| `010D` | speed | 170.229 | 225.976 | 148.790 | 225.976 |
| `0111` | throttle | 185.692 | 199.213 | 149.995 | 199.213 |
| `0105` | coolant temp | 150.294 | 151.963 | 147.757 | 151.963 |
| `0104` | engine load | 166.574 | 249.641 | 144.543 | 249.641 |
| `010B` | intake manifold pressure | 184.877 | 246.589 | 149.046 | 246.589 |
| `0149` | accelerator pedal D | 151.741 | 219.074 | 145.917 | 219.074 |
| `0144` | commanded equivalence ratio | 203.078 | 336.426 | 179.259 | 336.426 |
| `22E001` | `[ECM] Engine oil temperature` | 417.214 | 433.619 | 382.978 | 433.619 |

## Batch boundary — app commands + corrected checks

### Original checks, 3 repetitions where shown

| Command | PIDs | Result | p50 ms | p95 ms | Notes |
|---|---:|---:|---:|---:|---|
| `010C0D` | 2 | 3/3 | 176.434 | 178.976 | RPM + speed |
| `010C0D11` | 3 | 3/3 | 247.978 | 249.553 | hero `[RPM, speed, throttle]` |
| `010C0D0B` | 3 | 3/3 | 262.631 | 539.102 | RPM + speed + intake pressure; slow outlier |
| `010C0D05` | 3 | corrected success | see corrected test | see corrected test | RPM + speed + coolant; my first `010C0D05` test was incorrectly listed under 4+ before correction |
| `010C0D1149` | 4 | 0/3 | — | — | timeout |
| `010C0D0B11` | 4 | 0/3 | — | — | timeout |
| `010C0D0B1154` | 4 | 0/3 | — | — | timeout |

### Corrected **4+ PID** checks, one repetition each

| Command | PIDs | Result | elapsed ms | Notes |
|---|---:|---:|---:|---|
| `010C0D0511` | 4 | timeout | 2152.873 | no `4+` support |
| `010C0D0B05` | 4 | timeout | 2113.750 | no `4+` support |
| `010C0D0B0511` | 5 | timeout | 2132.835 | no `4+` support |
| `010C0D0B05111F` | 6 | timeout | 2104.433 | no `4+` support |
| `010C0D1149` | 4 | timeout earlier | ~2100+ | no `4+` support |
| `010C0D0B11` | 4 | timeout earlier | ~2100+ | no `4+` support |
| `010C0D0B1154` | 4 | timeout earlier | ~2100+ | no `4+` support |

### Corrected **4 independent 3-PID batches**, one repetition each

Repository labels `010C0D05`, `010F3311`, `010B0442`, `01490449` as its `4 × 3-PID` list. Corrected checks verify all four commands succeed; combined total + independently rechecked unique-12 composition were **not** recorded in this corrected run. These are individual durations.

| Command | PIDs | Result | elapsed ms |
|---|---:|---:|---:|
| `010C0D05` | `0x0C`, `0x0D`, `0x05` | success | 327.645 |
| `010F3311` | `0x0F`, `0x33`, `0x11` | success | 586.880 |
| `010B0442` | `0x0B`, `0x04`, `0x42` | success | 350.574 |
| `01490449` | `0x49`, `0x04`, `0x49` | success | 250.570 |

**Verified command contents:** `01490449` = Mode 01 + PIDs `0x49`, `0x04`, `0x49`. Its successful response contains `0x41`, `0x49`, `0x04`, `0x49`. `0x49` is **Accelerator Pedal Pos D**, `0x04` is **Engine Load**; `0x44` is separately supported **Commanded Equivalence Ratio**, not `0x49`. No exact unique-12 claim is made from this corrected test.

### Four-batch source checklist from repository

```text
010C0D05
010F3311
010B0442
01490449
```

All four succeeded in corrected checks. Do not substitute `010C0D11` for `010C0D05`. `0149` is accelerator pedal D; `0x44` is commanded equivalence ratio; they are separate.

### Correct accelerator/lambda note

- `0x49` = **Accelerator Pedal Pos D** in `PIDRegistry`
- `0x44` = **Commanded Equivalence Ratio** / commanded lambda `1.999...` in live output
- `SessionProfile` comments calling `0x49` O2/lambda are inaccurate

## Snapshot / rendering / scheduler results

### Snapshot after raw checks + `stop_polling`

- `snapshot_error_values=[]`
- `snapshot_unavailable_values=[]`
- `snapshot_stale_values` contains sensors not refreshed since polling stopped; **stale after stop doesn’t imply acquisition failure**
- App `snapshot_generation=2` at preflight; no per-window rendering verification
- No render per-PID `renderedAt`, source→render age, render interval, drop attribution
- Numeric readouts un-animated; arcs/needles/bars render-only spring; acquisition rate cannot be inferred from rendering
- UI readout limit currently `ReadoutGate.minInterval=0.1s`; acquisition + rendering were not separately measured

### Scheduler accumulated metrics are not valid per-window evidence

Current app history includes earlier app + raw testing. Values such as `fast_cycle_p50`, `fast_cycle_p95`, `readout_publish_dropped`, `snapshot_*`, `priority_update_interval_ms`, and `slow_poll_cycle_ms` **cannot establish a scheduler knob improvement per trial**. No `reset_metrics`. No `carobd_run_tuning_experiment`. No per-PID fractional-second `updatedAt`, acquisition intervals, error counts, or render timestamps.

**No scheduler A/B trials were run.** No knob changed. No claim “best possible” can be made from this raw phase.

## Remaining required tests

1. Reset metric history or restart into known-clean baseline
2. Repeated **A/B/A** per knob; one knob at time; restore + verify
3. Per-PID acquisition age + interval p50/p95
4. Render/source→render age + render interval + readout drop attribution
5. All displayed standard + custom + calculated PIDs
6. Slow-lane + `22E001` + custom + knock/GPF checks
7. Per-request timeout + retry + partial + no-data + not-connected breakdown
8. Per-window hero + secondary + slow + custom scoring
9. Screen-by-screen active demand checks
10. Parked idle raw + realistic steady/live driving **only when safe + separately authorized**
11. Final chosen value repeated restore + regression + Codemagic rebuild + reinstall + retest

## Conclusion

**Raw parked adapter checks + MCP + Codemagic + transport verification passed.** Physical/adapter results are consistent with ~**0.15–0.19s per PID**, ~**0.20–0.22s per 3-PID**, **4+ PID timeout**, and slower `22E001`. `22E001` measured **~0.417s p50** parked idle in this run. **Coolant + oil are valid but slower; nothing shows they are instantaneous.**

Best currently supported conclusion: hero `[RPM, speed, throttle]` every cycle + secondary every 2 + slow coolant/oil + `chunkSize=3` remains reasonable, but **not proven perfectly optimized**. Keep app polling stopped unless intentionally running a clean trial.

---

## Post-car recovery + MCP numeric checks (same day)

**App MCP reachable after OBD disconnected.** No vehicle-dependent checks. **Stopped polling + recording**; verified `app_polling_active=false`, `is_polling=false`, `is_polling_custom=false`, `is_recording_csv=false`.

### Currently installed `c22313f` reproduction

- `heroSecondaryEveryCycles` JSON number `1` → `invalid_keys`, value remains `2`
- `heroSecondaryEveryCycles` numeric string `"1"` → applied `1`
- restore numeric string `"2"` → verified `heroSecondaryEveryCycles=2`
- `fastBatchTimeoutScale` JSON number `0.9` → applied `0.9`
- `fastBatchTimeoutScale` numeric string `"0.9"` → applied `0.9`
- restore numeric string `"1"` → verified `fastBatchTimeoutScale=1`
- `mcpDouble` accepts numeric JSON on currently installed build; **integer `mcpInt` does not**
- Final verified scheduler: `heroSecondaryEveryCycles=2`, `fastBatchTimeoutScale=1`, `pollingIntervalMs=150`, `app_polling_active=false`, saved=true

### Source patch saved locally, **not committed/pushed/rebuilt**

`CarOBDiOS/Sources/CarOBDApp/CarOBDApp.swift` `mcpInt` + `mcpDouble`:

- `NSNumber` integer + floating values
- actual Boolean exclusion using `CFBooleanGetTypeID`
- finite checks
- rounded `Int(exactly:)`
- numeric-string compatibility

**Currently installed `c22313f` numeric-string workaround remains required.** Source-only checks passed; no `swift test`, Xcode rebuild, or Codemagic verification for patch. No scheduler trial ran after car disconnect. App knobs tested were restored.
