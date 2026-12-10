# CarOBD — "Factory Scan Tool" Optimization Plan

> Handoff doc for a fresh chat. Read `docs/AI_HANDOFF.md` and
> `docs/AUDIT_2026-10-18.md` FIRST — they contain the full bug list, root
> causes, and live-validation data. This file is the *forward plan*.

## Goal

Make CarOBD feel like a factory scan tool (Launch X431 / Autel-level
responsiveness) on the user's **current cheap ELM327 BLE clone** — and be
ready for a better adapter (Vgate iCar Pro 2S likely incoming) without
needing rewrites.

Vehicle: **Hyundai i20 N Line 1.0 T-GDI iMT (BI3)**. Pack: BI3 JSON (27
PIDs after DCT prune). All work in `CarOBDiOS/` (SwiftUI app) +
`CarOBDCore` (SwiftPM package).

## Phase 0 — Baseline & measurement (do first)

1. Add lightweight perf telemetry: log per-cycle `cycleMs`, per-request
   latency histogram, BLE RTT. Already have `cycle=NNNms` logs — extend
   to percentile tracking (p50/p95) surfaced in Diagnostics.
2. Reproduce the degraded state: leave app connected 30+ min, watch
   cycle time drift. Cheap clones degrade — measure before optimizing.
3. `swift test` in CarOBDCore must stay green; app target has NO CI
   compile — keep diffs reviewable.

## Phase 1 — Polling pipeline (biggest felt-speed win)

Current loop is sequential-ish per tick with tiering. Factory tools feel
fast because of **parallel lanes + prioritization**, not raw speed.

1. **Split fast lane from slow lane into two independent loops**:
   - Fast lane (every tick): RPM 0x0C, speed 0x0D, MAP 0x0B, throttle
     0x11, load 0x04, pedal 0x49 — target ≤300ms cycle
   - Slow lane: everything else on tier2/tier3 schedule — never blocks fast
2. **Adaptive interval**: if cycleMs > target for 3 cycles, temporarily
   widen interval (backpressure) instead of queueing forever; recover
   when link healthy. Prevents the 4–8s spiral.
3. **Request pipelining**: ELM327 supports `ATMA` monitor-all or queued
   headers — evaluate `ATMA`-style burst reads for the fast set vs
   per-PID request/response. Measure first; only adopt if clone honors it.
4. **Priority preemption**: user-opened chart/gauge page should bump its
   PID into fast lane for the session (sensor-demand system exists —
   verify it actually reprioritizes, not just filters).
5. **Kill dead requests fast**: per-request timeout should adapt —
   NO DATA responses are fast; timeouts are the killer. Cap timeout at
   ~250ms for fast PIDs on this adapter.

## Phase 2 — BLE/transport resilience

1. **Watchdog exists** (5 dead cycles → reconnect, 120s cooldown).
   Improve: exponential backoff on repeated failures; distinguish
   "adapter dead" vs "car OBD unplugged" (NO DATA vs transport error)
   — don't reconnect-loop when the port is simply empty.
2. **Response fragmentation**: clone BLE chunks responses — verify
   `didUpdateValueFor` reassembles `>`-terminated frames correctly under
   load; add buffer-overflow guard + resync on garbage.
3. **Keepalive discipline**: `sendTesterPresentIfDue` exists — ensure
   interval < ECU timeout (usually 2–3s) even when fast lane is busy.
4. **Reconnect UX**: on watchdog reconnect, show subtle "re-linking…"
   banner instead of silent freeze; restore last PID set instantly
   (cache exists) so gauges repaint immediately.

## Phase 3 — Data honesty & correctness

1. All derived `CALC_*` values must show `--`/No-data when inputs
   missing (fuel tile done — audit remaining tiles for same issue).
2. Stale-value removal exists per-cycle — extend to `calculatedValues`
   invalidation when a source PID drops.
3. **Unit audit**: pressure psi default + fuel km/L done; verify
   temperature/speed conversions end-to-end on a live drive.
4. Mode 06 sparse-frame parser — implement real Hyundai layout or
   hide the section until decoded (currently logs raw only).

## Phase 4 — UI/UX "factory feel"

1. **Gauge refresh decoupled from poll**: render at 30–60Hz from last
   values with interpolation/spring physics — factory gauges animate,
   they don't step. Cheap win, huge perceived speed.
2. Tab bar + swipe already fixed — verify on device.
3. Connect flow: show real progress stages (BLE→ELM init→PID cache→
   ECU probe→live) instead of one status string.
4. Reduce SwiftUI invalidation scope: `liveValues` dict updates
   re-render whole dashboard — consider per-tile observation or
   throttled publish (e.g., @Published coalesced to 10Hz).

## Phase 5 — Fuel/cluster unlock (research track)

Test sequence in `docs/CAR_SESSION_CHECKLIST.md` Phase 2:
- `22E007` on `7E0` (ECM fuel DID, LE ÷10 liters)
- `7C6` + `1003` extended session → `22B002`/`B001`/`B003`/`B005`/`B00C`
- Response header `7CE` (request+8) — verify app doesn't filter `7C7`
- `770` IGPM gateway DIDs `22BC01`–`BC0A`
If cluster answers: add DIDs to BI3 JSON, fix `22B002` formula (liters
not %), add session-unlock step to connect flow.

## Phase 6 — Validation gates

- [ ] `swift test` green in CarOBDCore
- [ ] App-target compile check (Xcode or Codemagic app build — currently
      only tests compile; FIX THIS GAP: add app build to CI or document
      manual xcodebuild step)
- [ ] Live MCP verification at car: all gauges fresh, cycle <500ms,
      disconnect instant, watchdog fires on adapter pull
- [ ] Update `docs/AI_HANDOFF.md` + audit doc after each phase

## Priority order (impact/effort)

1. Phase 1.1+1.2 — lane split + adaptive interval (biggest felt speed)
2. Phase 4.1 — animated gauges (perceived speed, cheap)
3. Phase 2.1 — watchdog dead-vs-unplugged distinction
4. Phase 3 — honesty sweep
5. Phase 5 — fuel unlock (needs car)
6. Phase 0 — instrumentation to prove each win

## Constraints

- Read-only safe mode is a feature — never add write paths casually
- Cheap-clone reality: optimize for lossy BLE, not ideal hardware
- Every change must degrade gracefully when adapter is flaky
- Keep `docs/AI_HANDOFF.md` current — next AI reads it first
