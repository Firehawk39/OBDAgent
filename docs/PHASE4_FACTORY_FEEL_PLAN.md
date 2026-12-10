# Phase 4 — UI/UX "Factory Feel" Implementation Plan (v3, implemented)

> Derived from `docs/PLAN_FACTORY_GRADE.md` Phase 4. Read `docs/AI_HANDOFF.md` first.
> Deployment target is **iOS 15** (`CarOBDiOS/Package.swift`), which rules out
> `@Observable` and `.contentTransition(.numericText())`.
>
> **v2 decision — numeric text is intentionally NOT animated.** Numbers snap to
> the latest readout at the readout cadence and never roll/interpolate. Only
> geometry (arcs, needles, bars, sparklines) animates.
>
> **v3 — no power-saving frame tier.** Full display-rate rendering is kept.
> The render clock pauses only for lifecycle/visibility (offscreen page, app
> backgrounded) and snaps for Reduce Motion. There is no 30 Hz or thermal
> ladder; that would trade the product's feel for battery on the reference
> device.

---

## 0. The core principle: two planes

Factory scan tools feel fast because the **data plane** and the **render plane**
are independent:

```
                 ┌──────────────────────────── DATA PLANE (control) ───────────────────────────┐
poll lanes ─────►│ raw telemetry store  ──► readout coalescer (≤10 Hz, latest-wins, deadband) │──► Text/readouts
 (MainActor)     │  (full rate, never published)     └─ internal: trip, calc, CSV, MCP        │
                 └──────────────────────────────────────────────────────────────────────────────┘
                                                   │ target values
                 ┌──────────────────────────── RENDER PLANE (motion) ──────────────────────────┐
                 │  motion engine (spring/slew) ◄── frame clock (display-linked)               │──► Canvas geometry
                 │  stateless draw; no allocations; pauses when invisible/inactive             │
                 └──────────────────────────────────────────────────────────────────────────────┘
```

- **Data plane** is cheap, event-driven, and rate-capped. It updates text and
  feeds new *targets* to the motion engine.
- **Render plane** runs at display refresh rate (60/120 Hz) and only redraws
  geometry. It never allocates per frame, never touches the network/BLE, and
  pauses when not visible.
- **Text belongs to the data plane.** It is crisp and static between readouts.
  Geometry belongs to the render plane. This is deliberate: animating digits
  produces blur, layout churn, and is harder to read at a glance — exactly what
  a scan tool must avoid.

### 0.1 Implementation status (this branch)

| Piece | State |
|---|---|
| `ReadoutGate`, `ReadoutValue`, deadband, `RingBuffer` + tests | Implemented |
| Raw/published split in `OBDViewModel`, 10 Hz flush | Implemented |
| Non-published per-cycle diagnostics (no whole-dashboard invalidation) | Implemented |
| `SpringChannel` / `GaugeMath` / `GaugeMotionEngine` + tests | Implemented |
| Radial gauges on display-linked Canvas, offscreen/background pause | Implemented |
| `ConnectionStage` model + staged checklist UI | Implemented |
| Device build + SE1 performance measurement | **Blocked — no macOS toolchain here** |

---

## 1. Baseline before Phase 4 (verified in code)

| Area | Location | Observation |
|---|---|---|
| Live values | `CarOBDApp.swift` `@Published var liveValues` (~82) | Assigned raw in both poll lanes (~763, ~1069, ~1505) → whole dashboard invalidates per sample. |
| Histories | `rpmHistory`…`sensorHistories` (~126–132), `appendHistory` (~1267) | `append` + `removeFirst` every cycle; another full invalidation + O(n) shift. |
| Arcs | `AppTheme.swift` `WRRadialGaugeTile` | `.animation(.easeOut(duration: 0.15), value: progress)` (~273). Shorter than the inter-poll gap → animate, freeze, jump. |
| Text | same tile | Plain `Text(String(format:))`; snaps with the poll, not animated (good — we will keep that). |
| Bars | `WRGroupedBarTile` | `.animation(.easeOut(duration: 0.22), value: item.ratio)` (~462). |
| N-track | `DashboardView.swift` `nTrackCard` / `nTrackRPMCard` | `.animation(.easeOut(0.16/0.12))` (~320, ~388). |
| Charts | `CSLineChartCard` | Rebuilds paths from arrays; `smoothedValues` exists, no time interpolation. |
| Connect | `CarOBDApp.swift` `connect(using:)` (~381–497) | Single `statusText` mutated at 3 boundaries; no stage model/progress. |
| Clock | `DashboardView` (~200) | `TimelineView(.periodic(0.1))` only for the drive timer. |
| VM | `@MainActor final class OBDViewModel: ObservableObject` (~53) | All reads/writes on the main actor; publishes serially. |

**Diagnosis:** the app does not lack render smoothness — SwiftUI already renders
implicit animations at display rate. It lacks (a) a stable, rate-capped readout
channel, (b) animation durations that bridge the poll gap, and (c) a rendering
path that avoids re-evaluating the entire dashboard while animating.

---

## 2. Design decisions (and why)

### D1 — Numeric text is static. Always.
- No `Animatable`, no `.contentTransition`, no rolling digits, no per-frame
  `Text` relayout.
- Text updates **atomically** from the coalesced snapshot at ≤10 Hz.
- Use `.monospacedDigit()` + fixed width + one preformatted string per value.
- Apply a **display deadband**: only replace a readout when its *formatted*
  value changes (e.g. `%.0f` rpm unchanged ⇒ no publish). This kills layout
  churn without losing information.
- Result: the eye reads a stable, sharp number; the gauge moves underneath it.
  This is what factory clusters do.

### D2 — One render clock, one motion engine, Canvas geometry.
- A single `TimelineView(.animation(minimumInterval: 1/60, paused: …))` (iOS 15
  API) drives a `Canvas` that draws animated geometry.
- A reference-type `GaugeMotionEngine` holds per-channel spring state. The
  timeline closure calls `engine.advance(now:)` (mutates a class, no SwiftUI
  invalidation) and draws from `engine.value(key)`.
- `Canvas` is GPU-backed and draws all arcs/needles/bars for a page in one pass,
  instead of 11 tile bodies evaluating per frame.
- Text and labels render as sibling SwiftUI views outside the `TimelineView`, so
  they are not touched by the frame clock.

### D3 — Critically damped springs + slew limits, not linear easing.
- Spring: `x'' = -k(x - target) - c·x'`; critically damped (`c = 2√k`) so no
  overshoot/oscillation on a scan tool.
- Slew limiter clamps units/second (e.g. rpm gauge max 12 000 rpm/s) so a stale
  value snapping back after a re-link moves believably, not with a whip.
- Fixed sub-steps (e.g. 1/240 s) for numerical stability on long frames.
- Snap when `|x - target| < ε` and `|v| < ε` to stop micro-jitter and save CPU.

### D4 — One-way data flow, no duplicated state.
- Poll lanes write a **raw** store. Nothing publishes from the raw store.
- The coalescer reads raw on a schedule and emits an immutable `ReadoutSnapshot`
  that views consume.
- The motion engine receives targets from that snapshot (or directly from raw
  when a new sample arrives) — it never mutates telemetry.
- MCP/trip/CSV/calculated-engine read the raw store synchronously; they are not
  rate-limited and never depend on the UI snapshot.

### D5 — Stale is a state, not zero.
Phase 2 preserves telemetry across re-link. Gauges must hold the last value and
show a stale affordance (dim + small badge) once older than the freshness
window. Never animate a missing PID to 0.

### D6 — Power and accessibility are first-class.
- Pause the render clock when the app is backgrounded (`scenePhase != .active`)
  or when the dashboard page is offscreen.
- Respect `UIAccessibility.isReduceMotionEnabled`: snap geometry to targets
  (still crisp text), no springs.
- Do **not** throttle the frame rate for Low Power or thermal state. Numeric
  text is static and history publication is capped, so idle cost is already
  near zero; motion must stay full-rate while visible.
- VoiceOver reads the latest readout string + unit; geometry is decorative.

### D7 — Deterministic connection state machine.
Stages are produced by a single coordinator with explicit transitions, not
scattered `statusText` assignments. Timeouts and cancellation are stage-aware.

---

## 3. Data plane implementation

### 3.1 Raw store + readout snapshot

Add a small, pure, testable layer to `CarOBDCore`:

`CarOBDiOS/Sources/CarOBDCore/Protocol/TelemetryReadout.swift`

```swift
/// Rate limiter for UI publication. Latest-wins, never queues.
public struct ReadoutGate: Sendable, Equatable {
    public let minInterval: TimeInterval        // 0.1 => 10 Hz
    public private(set) var lastEmit: Date?
    public private(set) var pending = false
    public private(set) var dropped = 0

    public init(minInterval: TimeInterval = 0.1)
    public mutating func markPending()
    public mutating func shouldEmit(at now: Date, force: Bool = false) -> Bool
    public mutating func didEmit(at now: Date)
    public mutating func reset()
}

/// Formats a value once so text never animates or re-formats per frame.
public struct ReadoutValue: Sendable, Equatable {
    public let raw: Double
    public let text: String
    public let unit: String
    public let updatedAt: Date
    public var isStale(now: Date, window: TimeInterval) -> Bool
}

/// Deadband: only emit when the rendered text would change.
public enum ReadoutDeadband {
    public static func changed(_ old: ReadoutValue?, _ new: ReadoutValue) -> Bool
}
```

`ReadoutValue.text` is produced by the existing formatters so unit handling stays
centralized. The view does **only** `Text(readout.text)`.

### 3.2 `OBDViewModel` changes (as implemented)

1. `liveValues` / `customValues` are the **raw** stores and are no longer
   `@Published`; internal consumers (trip, calculated engine, CSV, MCP,
   watchdog) read them at full rate.
2. `uiLiveValues` / `uiCustomValues` and the `ui*History` arrays are the
   **published** snapshot consumed by views.
3. `flushReadouts(force:)` is called at the end of both poll lanes and from the
   on-demand PID paths:
   - `ReadoutGate` allows one flush per 100 ms (latest-wins, nothing queued),
   - skipped flushes increment `readoutGate.dropped` for diagnostics,
   - assignments are made only when a value actually changed.
4. Per-cycle diagnostics (`lastPollCycleMs`, `lastSlowCycleMs`,
   `lastPriorityPollMs`, `lastPriorityUpdateIntervalMs`), `obdSnapshot`,
   `calculatedSnapshot`, `tripComputer`, `accelTimer`, `activeTrip` and
   `recordedSampleCount` are **non-published**. Views read them during the
   10 Hz flush, so they no longer invalidate the dashboard at link rate.
5. Histories stay fixed-capacity (60 points) and are copied to the `ui*`
   arrays only on flush. (A pure `RingBuffer` is available in Core and tested;
   the 60-point arrays were kept to avoid churn in existing consumers.)
6. `clearTelemetryState()` resets the gate and the UI mirrors.
7. `mcpGetDiagnostics` exposes `connection_stage`, `readout_publish_interval_ms`,
   `readout_publish_dropped`, and snapshot counts for on-device measurement.

> **Migration note:** the raw store keeps the historical name `liveValues` to
> avoid a 34-site rename; views were moved to `uiLiveValues` instead. Internal
> code must never read the `ui*` properties.

### 3.3 Why 10 Hz text is correct
- Human reading of a 4–5 digit number at 10 Hz is comfortable; >15 Hz adds no
  legibility and increases relayout/energy.
- The gauge arc still tells the high-frequency story at 60/120 Hz. Text is a
  precise "current value" readout, not an animation.
- If RPM feels laggy in testing, raise to 15 Hz — but never animate digits.

---

## 4. Render plane implementation

### 4.1 Motion engine (pure math in Core, class in app)

`CarOBDiOS/Sources/CarOBDCore/Protocol/GaugeMotion.swift` (pure, testable):

```swift
public struct SpringChannel: Sendable, Equatable {
    public var value: Double
    public var velocity: Double
    public var target: Double
    public let stiffness: Double
    public let damping: Double        // critically damped when damping == 2*sqrt(stiffness)

    public mutating func advance(dt: TimeInterval, maxSlew: Double? = nil)
    public mutating func snapIfSettled(epsilon: Double) -> Bool
}

public enum GaugeMath {
    public static func criticallyDamped(stiffness: Double) -> Double
    public static func clampSlew(dt: TimeInterval, from: Double, to: Double, maxSlew: Double) -> Double
}
```

- Unit tested: no overshoot, monotonic approach, fixed-step stability, slew
  clamp, settle/snap.
- App wraps channels in `GaugeMotionEngine` (a plain `final class`, MainActor)
  keyed by `GaugeKey` (`.rpm`, `.speed`, `.boost`, `.throttle`, `.load`, …).

### 4.2 Rendering structure (as implemented, iOS 15)

The shipped structure is **per-tile Canvas**, which is the safe middle ground
between "animate every tile body" and a full-page Canvas rewrite:

```swift
TimelineView(.animation(minimumInterval: 1.0 / 60.0,
                        paused: !isActive || scenePhase != .active)) { context in
    Canvas { ctx, size in
        if reduceMotion { motion.snap(to: progress) }
        else { motion.advance(to: context.date) }
        drawGaugeArc(ctx: &ctx, size: size, ...)
    }
}
```

- The tile's text/labels are **outside** the timeline closure, so they are not
  re-evaluated on the frame clock. Only the small Canvas closure runs per frame.
- Numeric values arrive from the 10 Hz `ui*` snapshot.
- `isActive` is `selectedPage == 0` for the live grid; the paging TabView keeps
  adjacent pages alive, so this is required to stop offscreen clocks.
- `scenePhase != .active` pauses all clocks when the app backgrounds.
- `drawGaugeArc` uses `Path.addArc` (no per-frame polyline allocation) and a
  flat accent stroke instead of a per-frame `AngularGradient`.
- A full-page single Canvas remains a possible optimization if Instruments on
  the SE1 shows the seven small canvases are material; it is not required for
  correctness and was not worth the rewrite risk without an app-target CI build.

> **Why not just lengthen `.animation`?** It re-evaluates each tile's `body` per
> frame while animating. The per-tile Canvas keeps that work to the arc path.

### 4.3 Where each animation lives

| Visual | Motion source | Notes |
|---|---|---|
| Radial arc sweep | `SpringChannel` progress 0…1 | Spring, no overshoot |
| Needle angle | `SpringChannel` angle | Slew-limited |
| Bar fill | `SpringChannel` ratio | Clamp 0…1 |
| Sparkline | Direct draw of history + light `easeOut` on append | No per-frame spring |
| Numeric text | **None — static** | Snapped from readout snapshot |
| Stale badge | Opacity fade only, ≤0.2 s | No looping animation |

### 4.4 Details that make it feel "factory"
- **Anticipation is banned.** Critically damped means the needle never
  overshoots. Overshoot reads as fake/arcade.
- **Velocity carries across samples.** A new target changes acceleration;
  it does not restart from zero.
- **Slew limits** prevent a re-link snap-back from flinging the needle.
- **No motion on text.** Digits do not scale, blur, or bounce.
- **Stale = stillness + dim**, so a frozen gauge is unambiguous.

---

## 5. Connection state machine (4.3)

### 5.1 Model

```swift
enum ConnectionStage: Equatable {
    case idle
    case bluetoothScan
    case bluetoothConnecting
    case elmInit
    case pidCacheHit
    case pidScan(progress: Double)
    case ecuProbe
    case vinFetch
    case live
    case relinking(attempt: Int)
    case failed(stage: String, message: String)

    var title: String { … }
    var progress: Double { … }       // 0…1, deterministic
    var isInProgress: Bool { … }
}
```

- A `ConnectionCoordinator` (app target) owns transitions and enforces:
  forward-only transitions, per-stage timeouts (BLE 15 s, ELM init 5 s, PID scan
  20 s, ECU probe 15 s), and cancellation via a generation token.
- `OBDViewModel` publishes `@Published var connectionStage`; `isConnecting` is
  derived (`stage.isInProgress`), not a second source of truth.
- `statusText` becomes a computed/diagnostic mirror so MCP and logs keep working.

### 5.2 UI

- `ConnectionStageView` in the connection card / `AdapterQuickSheet`:
  - Checklist: **Bluetooth → ELM init → PIDs → ECUs → Live**
  - done ✓ / current spinner / future dim
  - thin `ProgressView(value:)` using `stage.progress`
  - one-line detail; expand for adapter identity / PID count / ECU count
- Cached PID path shows `PIDs (cached)` and skips the scan row quickly — the
  user sees why it is instant.
- Map `.relinking` onto the existing Phase 2 re-link banner; do not render two.
- Stage transitions are not animated except a 0.15 s checkmark/spinner swap;
  no count-up number animations.

### 5.3 Instrumentation
- Log `stage`, `enteredAt`, `durationMs` per stage.
- Surface the slowest last-connect stage in Diagnostics to catch regressions
  (e.g. PID scan creeping up).

---

## 6. Build order

| Order | Work | Effort | Risk | Notes |
|---|---|---|---|---|
| 1 | `ReadoutGate`, `ReadoutValue`, deadband, ring buffer — Core + tests | S/M | Low | Pure, CI-testable |
| 2 | Raw store + `flushReadouts` in `OBDViewModel` (3.2) | M | Medium | Mechanical 34-ref audit |
| 3 | Migrate histories to rings; publish slices on flush | S | Low | Removes O(n) + churn |
| 4 | `SpringChannel`/`GaugeMath` — Core + tests | S | Low | Pure math |
| 5 | `GaugeMotionEngine` + `GaugePageLayer` Canvas for page 0 | M | Medium | Highest visual win |
| 6 | Page 1 N-track canvas + stale affordance | M | Medium | |
| 7 | (Optional) page 0/1 `Canvas` consolidation, sparkline polish | M | Low | |
| 8 | `ConnectionStage` + coordinator + staged UI | M | Low | |
| 9 | Verify tab/swipe on device (4.2) | S | Low | No code expected |
| 10 | Optional structural split (`DashboardTelemetry` object, `EquatableView`) | L | Medium | Only if Instruments shows need |

### 6.1 Short-term fallback (if the Canvas path slips)
Lengthen existing `.animation` durations to ~0.32 s and use springs. This alone
improves feel and is a one-line-per-gauge change. It is **not** the target
architecture, but it is a safe intermediate that the Canvas work supersedes.

---

## 7. Testing & acceptance

### Unit tests (`CarOBDCoreTests`, runs in CI)
- `ReadoutGate`: immediate first emit; drops inside interval and counts; `force`
  emits; `reset` clears; monotonic dates.
- `ReadoutDeadband`: unchanged formatted text ⇒ no emit; changed ⇒ emit.
- `SpringChannel`: no overshoot; settles; snap threshold; large `dt` stable;
  `maxSlew` respected.
- Ring buffer: capacity, wrap-around, order preserved.

### CI app compile + Core tests
- Codemagic `ios-unsigned-ipa` runs `CarOBDCoreTests` + Release `OBDAgent`
  app build. See `codemagic.yaml`. It does not install to an SE1 or run
  Instruments.

### On-device manual checks (SE1 / iPad)
- Instruments → SwiftUI/Time Profiler: main-thread publish events ≤10 Hz;
  no per-frame allocations; frame hitches <1% during a drive.
- `Self._printChanges()` in DEBUG on `DashboardView`: value changes only on
  readout flush, not per frame.
- `Canvas` draw time per frame budgeted (e.g. <2 ms on target device).

### On-device
- 30+ min drive: gauges track smoothly; text sharp and only changes at readout
  cadence; no freeze-then-jump at 0.3–1 s cycles.
- Re-link: values hold + stale badge, then resume smoothly without a whip.
- Reduce Motion ON: geometry snaps, text unchanged.
- Background: render clock pauses; battery delta measured.
- Connect: every stage visible; cached path labeled; failures name the stage.
- Tab bar / page swipe: iPhone + iPad, portrait + landscape, page 3 inner
  scroll, double-tap fullscreen.

### Definition of done
- [x] Numeric text never animates (text lives outside the render clock).
- [x] Readout publication capped at ≤10 Hz; raw consumers unaffected.
- [x] Geometry renders on a display clock without re-evaluating tile bodies.
- [x] Springs critically damped; slew clamp available on large jumps.
- [ ] Stale state visible per gauge; missing ≠ zero. (Re-link banner exists;
      per-gauge stale badge is still open.)
- [x] Staged connect + diagnostics. Per-stage *timeouts* remain in the
      transport/session layers; the stage model itself is in place.
- [ ] Tab/swipe verified on device.
- [ ] `swift test` green; manual app build; SE1 performance numbers recorded.

---

## 8. Risks & mitigations

| Risk | Mitigation |
|---|---|
| 34 `liveValues` refactor breaks internal consumers | mechanical rename to `currentValues`; force flush on connect/disconnect; `swift test` + full build |
| Canvas rewrite grows large | ship fallback 6.1 first; convert page-by-page; keep tiles as layout shells |
| Spring state mutating inside `TimelineView` | hold engine as a reference type; mutate only inside the closure; no `@Published` per frame |
| iOS 15 API gaps | `TimelineView`/`Canvas` exist in iOS 15; no Observation/ContentTransition |
| Text feels "dead" | geometry carries motion; text is precise and stable by design — this is the requirement |
| Motion sickness / accessibility | Reduce Motion snaps; no overshoot; no looping badges |
| Battery/frame cost | pause offscreen/background; static text; 10 Hz snapshots; no idle animation |
| Two banners (connect vs relink) | single banner: `.relinking` maps to Phase 2 banner |
| App target CI scope | Codemagic builds `OBDAgent` + `CarOBDCoreTests`; add SE1 device tests separately if needed |

---

## 9. Device budget: iPhone SE (1st gen) — the real floor

The iPhone SE (1st gen) (`iPhone8,4`) is the **oldest device this app can run
on**: A9 (2× ~1.85 GHz), 2 GB RAM, 4-inch 640×1136 @2×, **60 Hz**, and iOS 15 is
its last supported OS. Because the package targets iOS 15, **SE1 is the
reference device for Phase 4**, not an afterthought. Design to it; newer phones
inherit the headroom.

### 9.1 Where the cost actually is
- The A9's GPU can trivially fill 640×1136 (≈0.73 MP) at 60 Hz. **GPU fill rate
  is not the bottleneck.**
- The bottleneck is **CPU + main-thread work**: SwiftUI view diffing/layout,
  per-frame body evaluation, `String(format:)`, `Path` rebuilds, and dictionary
  copies. This is exactly what the two-plane design removes.
- BLE + GPS + SwiftUI on 2 GB RAM means **memory pressure and energy** are the
  other constraints, not raw frame rate.

### 9.2 Budgets (SE1, Release build, real device)

| Metric | Target | Hard limit |
|---|---|---|
| Sustained frame rate | 60 fps while geometry is moving | ≥55 fps |
| Frame time (CPU) | ≤8 ms | ≤14 ms |
| Main-thread publish events | ≤10 Hz | ≤15 Hz |
| Canvas draw time | ≤2 ms/frame | ≤4 ms |
| Per-frame heap allocations | 0 in draw loop | 0 |
| App resident memory (dashboard) | ≤80 MB | ≤120 MB |
| Energy | no wakeups when dashboard hidden/settled | — |
| Text updates | ≤10 Hz, no animation | — |

### 9.3 What in v2 is SE1-safe vs needs care

| Element | SE1 verdict | Rule |
|---|---|---|
| Static numeric text @10 Hz | ✅ ideal | Deadband + monospaced digits; never per-frame |
| `Canvas` + single `TimelineView` | ✅ ideal | One Canvas per **visible** page; batch ticks into one `Path` |
| Critically damped springs | ✅ cheap | Precompute coefficients; per-frame math is ~11 channels |
| Ring-buffer histories | ✅ | Fixed capacity; no `removeFirst` |
| `AngularGradient` per gauge | ⚠️ | Build gradients **once** into a static table, not in the draw closure |
| Custom fonts + shadows/blur | ⚠️/❌ | No `.blur`/`.shadow` on animated layers; keep flat fills |
| `TimelineView(.animation)` always-on | ⚠️ | Pause only when offscreen/background; no power-saving frame cap |
| Sparklines redrawn per frame | ⚠️ | Draw only on readout flush, not on the 60 Hz clock |
| Whole-page `@EnvironmentObject` reads inside clock | ❌ | Read targets outside the closure; the closure only touches the engine |
| Maps/routes on the dashboard path | ❌ | Keep GPS/map work off the gauge page |

### 9.4 Adaptive quality (visibility + accessibility only)

There is deliberately no Low Power / thermal resolution ladder. The only
quality switches are:

1. Reduce Motion → geometry snaps; text unchanged.
2. `scenePhase != .active` or page offscreen → `paused: true`, clock stopped.
3. Everything else → full display rate.

This keeps behaviour predictable and avoids a "slow mode" that users would
perceive as the app degrading.

### 9.5 Implementation specifics for A9

- **Cache static geometry per size:** tick marks, bezel rings, track arcs. Build
  a `StaticGaugeGeometry` once on `onAppear`/size change; the frame loop reuses
  it. Batch all 25 ticks per gauge into a single `Path` with subpaths → one draw.
- **Allocate nothing in `drawGauges`:** no `String(format:)`, no array literals,
  no `Gradient(...)`, no closures that capture. Use precomputed `Float`/`Double`
  tables and `inout` reuse buffers.
- **Stop when hidden:** the visible-page Canvas is the only per-frame work. It
  pauses when the page goes offscreen or the app backgrounds. Do not add a
  frame-rate tier: the numeric text and histories are already static between
  10 Hz flushes, so the remaining cost is a handful of arcs.
- **Opaque canvas:** use `Canvas(opaque: true, …)` on the solid dark/light
  background; avoid unnecessary alpha blending.
- **`rendersAsynchronously`:** test it on the SE1. It can help heavy scenes but
  adds latency/memory; for ~11 simple gauges synchronous is usually better.
- **Avoid `drawingGroup()`:** Canvas is already GPU-backed; rasterizing the
  page again costs memory on a 2 GB device.
- **Memory hygiene:** cap histories (60), cap route points, drop caches on
  `didReceiveMemoryWarning`; log `os_proc_available_memory()` in diagnostics.
- **Release build only for measurement:** Debug SwiftUI is dramatically slower
  on A9. Never judge performance from a Debug build or the simulator.

### 9.6 Measurement protocol (must run on a real SE1)

1. Build **Release**, run on device, connect to a real adapter or a replay/demo
   stream.
2. Instruments:
   - **Time Profiler** — main-thread hot spots, confirm no `String(format:)` or
     allocation in the clock/draw path.
   - **Core Animation / Hangs** — hitch ratio and frame stalls while all gauges
     move.
   - **Allocations/Leaks** — steady-state memory over 30 min.
   - **Energy Log** — dashboard idle vs driving.
3. Add `os_signpost` around `flushReadouts` and `GaugeMotionEngine.advance`;
   assert publish interval ≥100 ms and `advance` ≤2 ms.
4. `Self._printChanges()` (DEBUG only, one screen) to confirm the dashboard body
   does not re-evaluate on the frame clock.
5. Regression gate: a 30-minute drive must keep ≥55 fps and stay under the
   memory ceiling; record the numbers in `docs/AI_HANDOFF.md`.

### 9.7 SE1-specific risks

| Risk | Mitigation |
|---|---|
| 60 Hz SwiftUI tree churn overheats/throttles A9 | Canvas-only clock per gauge tile, static text, offscreen pause (no frame cap) |
| 2 GB RAM pressure (maps, routes, fonts, snapshot copies) | fixed-capacity histories, route caps, memory-warning trimming, avoid duplicate dict copies |
| Aging battery + BLE + GPS | render pause offscreen/background, no idle animation |
| Oversized gradients/shadows | flat fills; gradients precomputed |
| Simulator looks fine, device stutters | always validate on a physical SE1 in Release |
| `TimelineView` closure captures `@EnvironmentObject` | pass a plain engine reference; no env reads in the frame closure |

**Bottom line:** the v2 architecture is deliberately SE1-shaped — one Canvas,
one clock per visible gauge, static text, precomputed geometry, visibility
pause. If a choice makes the SE1 slower (per-frame formatting, per-tile full
body animations, whole-page invalidation), it is rejected regardless of how
good it looks on a modern iPhone.

---

## 10. Out of scope

- Polling cadence/scheduling (Phase 1) and transport resilience (Phase 2).
- Data-honesty/unit sweep (Phase 3) and fuel/cluster unlock (Phase 5).
- Any write/actuator paths — the app remains read-only.
