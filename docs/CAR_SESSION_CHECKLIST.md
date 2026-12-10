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
- [ ] Poll cycle time — check logs; should be ~500ms not 4–8s (battery permitting)

## Phase 4 — Report back

Tell Devin the raw hex results of Phase 2 — she'll decode, add working PIDs to
the BI3 catalog, and we'll know exactly which fuel path the car supports.

## Known limits (don't chase)

- Mode 01 `012F` fuel level → NO DATA on this ECU (lives on cluster only)
- `0110` MAF → unsupported (speed-density engine, uses MAP+IAT)
- `7C6` may need `1003` every session — if so, add to connect flow permanently
