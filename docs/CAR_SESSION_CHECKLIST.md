# Car Session Checklist — i20 N Line iMT (BI3)

> Run this when you have the car + ELM327 adapter + iPhone with the NEW build.
> All commands go through MCP: `curl -s -X POST http://<iphone-ip>:8765/mcp`
> or just tell Devin "run the car checklist" — it drives MCP for you.

## Before starting

- [ ] New app build installed (post-fix IPA from Codemagic/Xcode)
- [ ] Battery charged — last reading was **11.1V resting** (unhealthy; charge first if possible)
- [ ] Ignition ON, engine OFF for session tests; start engine for warm-data checks
- [ ] Note phone IP for MCP (`ipconfig getifaddr en0` on Mac, or check Wi-Fi settings)

## Phase 1 — Smoke test (2 min)

- [ ] Connect adapter → dashboard shows **all gauges live** (RPM/speed/load/coolant/MAP/throttle — not just oil temp + voltage)
- [ ] Note connect time — should be near-instant (PID cache)
- [ ] Pull adapter → app should say **disconnected** within ~2s and clear gauges (was: frozen forever)
- [ ] Reconnect → dashboard alive again without manual rescan
- [ ] Swipe left/right on Live page → pages change (Charts + Custom too)
- [ ] Tap tab bar icons → single tap switches (Cockpit/Track/Vehicle/Settings)

## Phase 1b — Factory-grade polling pipeline (NEW — verify this build)

The poll loop is now split into fast + slow lanes. Verify via MCP
(`carobd_get_diagnostics` / `carobd_get_logs`) or just watch gauges:

- [ ] **Fast cycle time**: `carobd_get_diagnostics` → `fast_poll_cycle_ms`
      should be **< 500ms** (was 4–8s when degraded). Also note
      `fast_cycle_p50_ms` / `fast_cycle_p95_ms` — p95 should stay < ~800ms.
- [ ] **Slow lane alive**: `slow_poll_cycle_ms` ~300ms+; custom sensors
      (oil temp, voltage, gear) still update — check Custom page.
- [ ] **Gauge smoothness**: RPM/speed/throttle should update several times
      per second, not step once per ~1s. Watch while idling.
- [ ] **Priority preemption**: open Charts page → charted sensors should
      visibly refresh faster than off-screen ones; leave → they settle back.
- [ ] **Degradation test** (the money shot): leave app connected 20–30 min,
      or gently interfere with the adapter. Fast gauges should keep updating
      even if custom sensors lag; `backoff=` appears in poll logs if the
      link strains. Watchdog should still reconnect on adapter pull.
- [ ] **`monitor_probe` (ATMA test)**: run
      `carobd_control_monitoring` action=`monitor_probe`, value=`5`.
      Report `line_count` + `can_headers` + a few `sample_lines`.
      - `line_count: 0` → clone ignores ATMA or bus is silent (expected)
      - Lines with `7E8`/`7E9` headers → bus broadcasts CAN traffic (interesting!)
      - Any `NO DATA`/garbage flood → clone's ATMA is junk, ignore it
- [ ] After probe: confirm gauges resumed normally (session resynced).

## Phase 2 — Fuel level hunt (5 min) — THE BIG ONE

Run via `carobd_query_obd` or direct AT session. Order = most promising first.

### 2a. ECM fuel DID (best shot — ECM responds through gateway)
```
ATSH 7E0
22E007
```
Expected: `62 E0 07 <lo> <hi>` — 16-bit LITTLE-endian ÷10 = liters.
If bytes look swapped, that's the endianness caveat — record raw hex either way.

### 2b. Cluster with extended session (the "tester needed" fix)
```
ATSH 7C6
1003          ← extended diagnostic session, THE missing step
22B002        ← fuel level/volume (÷2 = liters per Pelican)
22B001        ← cluster DID (odometer-related)
22B003 / 22B004 / 22B005 / 22B00C
```
If `1003` gets `50 03` then DIDs answer → **we cracked fuel level + odometer**.

### 2c. Gateway module
```
ATSH 770
22BC01 ... 22BC0A   (try a few)
```

### 2d. Response-header check
After any `7C6` query, also try receiving on `7CE` explicitly:
```
ATSH 7C6
ATCRA 7CE
22B002
```
(7C6→7CE is request+8; wrong filter = silently dropped replies.)

## Phase 3 — Warm-engine verification (drive or idle ~10 min)

- [ ] Coolant climbs toward ~90°C — watch for the −273°C phantom (should be gone)
- [ ] LTFT recheck warm — was +10.9% at cold idle; note if it settles <5%
- [ ] Commanded Equivalence Ratio — was pinned 2.0 engine-off; should read ~1.0 running
- [ ] Boost under acceleration — should rise positive psi (turbo check)
- [ ] Fuel trims STFT/LTFT both banks while driving
- [ ] Poll cycle time — `fast_poll_cycle_ms` should be ~150–400ms, p95 < 800ms (battery permitting); slow lane handles the rest separately

## Phase 4 — Report back

Tell Devin the raw hex results of Phase 2 — she'll decode, add working PIDs to
the BI3 catalog, and we'll know exactly which fuel path the car supports.

## Known limits (don't chase)

- Mode 01 `012F` fuel level → NO DATA on this ECU (lives on cluster only)
- `0110` MAF → unsupported (speed-density engine, uses MAP+IAT)
- `7C6` may need `1003` every session — if so, add to connect flow permanently
