# Codemagic failures and fixes

This records every **CarOBDCoreTests / Codemagic failure reported in this session**,
what caused it, and the pushed correction. It does not claim that a later CI run
has passed. Branch: `main`. Workflow: `ios-unsigned-ipa`. Test scheme:
`CarOBDCoreTests`. Failure exit status reported by Codemagic: `65`.

Codemagic command:

```bash
cd CarOBDiOS
xcodebuild test \
  -project OBDAgent.xcodeproj \
  -scheme CarOBDCoreTests \
  -destination "platform=iOS Simulator,id=$SIM_UDID" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""
```

## 1. `WiFiTransport` explicit `self` compile error

**CI stage:** `Run CarOBDCore unit tests`; `SwiftCompile ... WiFiTransport.swift`.

**Reported diagnostic:**

```text
CarOBDiOS/Sources/CarOBDCore/Transport/WiFiTransport.swift:137:
error: call to method 'receiveOneChunk' in closure requires explicit use of
'self' to make capture semantics explicit
```

**Original code:**

```swift
group.addTask { try await receiveOneChunk(conn: conn) }
```

**Root cause:** escaping `@Sendable` `TaskGroup` child-task closures require
capture semantics to be explicit. No compilation on the local Windows machine
had previously checked this.

**Fix:**

```swift
group.addTask { try await self.receiveOneChunk(conn: conn) }
```

**Same commit hardening:** `connect()` replaces captured `var resumed` with the
existing `ResumeOnce` helper (`NSLock` + `claim()`). This preserves
single-resume and unexpected-disconnect behavior and removes `resumed` concurrent
capture warnings. Because CI had failed at compilation, runtime tests had not
yet reached a result at that point.

**Commit:** `9724b30 Fix WiFiTransport concurrency build errors`, pushed to
`origin/main`.

**File:** `CarOBDiOS/Sources/CarOBDCore/Transport/WiFiTransport.swift`.

## 2. `CarOBDCoreTests.testHyundaii20BC3FullPackAndMockSession`

**CI stage:** test execution. Core framework compilation had succeeded.

**Reported diagnostic:**

```text
CarOBDCoreTests/CarOBDCoreTests.swift:151:
Fatal error: Unexpectedly found nil while unwrapping an Optional value

Failing test:
CarOBDCoreTests.testHyundaii20BC3FullPackAndMockSession()
```

**Original test:**

```swift
let gear = pids.first { $0.name == "[TCM] [DCT] Current Gear" }!
XCTAssertEqual(values[gear.id], 3.0)
```

**Root cause:** the test required `[TCM] [DCT] Current Gear`, but no such PID
exists in `Hyundai_i20_1.0_Turbo_BI3_BC3.json`. The app had also removed its
only current-gear indicator because no verified read-only PID for the target
Hyundai i20 N Line iMT had been established. Keeping this stale test would force
an unsupported PID into a pack solely to satisfy it.

**Fix:** removed **only** this current-gear assertion and its two lines. The rest
of `testHyundaii20BC3FullPackAndMockSession` remains intact:

- `[ECM] Battery voltage`
- `[DASH] Fuel Level`
- DTCs
- freeze frame
- Mode 06

**Related app change:** `44f356e Remove unreliable current-gear indicator`:

- removed N-track `gearLabel`, `gearNum`, rendered gear, shift dots, and
  `Current Gear` polling;
- `nTrackRPMCard` no longer accepts gear parameters;
- speed, RPM, and other N-track content remain;
- original implementation + reasons + restoration checklist archived in
  `docs/archive/GEAR_INDICATOR_REMOVED.md`.

**Test commit:** `07bffd0 Fix ring-buffer last element and stale gear test`.

**No verified current-gear PID was added.** Internet research found hardware,
professional diagnostic channels, and OBDb *candidates*, but no verified
read-only iMT PID + command + response + scaling for `N/R/1...6`. See
`docs/archive/GEAR_INDICATOR_REMOVED.md`.

## 3. `RingBufferTests.testAppendAndOrder`

**CI stage:** test execution. This occurred in the same run after the test crash
above had caused XCTest to restart; in the restarted run this test also failed.

**Reported diagnostic:**

```text
RingBufferTests/RingBufferTests.swift:11:
error: XCTAssertEqual failed: ("nil") is not equal to ("Optional(2)")

Failing test:
RingBufferTests.testAppendAndOrder()
```

**Test:**

```swift
ring.append(1)
ring.append(2)
XCTAssertEqual(ring.values, [1, 2])
XCTAssertEqual(ring.last, 2)  // line 11
```

**Root cause:** `RingBuffer.last` read `(head - 1 + capacity) % capacity`.
Before the buffer wraps, `head == 0`, so `last` read unwritten slot
`capacity - 1` and returned `nil`. It only worked after wrapping.

**Fix:**

```swift
if count == capacity {
    // Wrapped FIFO: newest element is immediately before head.
    idx = (head + capacity - 1) % capacity
} else {
    // Not wrapped: newest element follows the already-appended elements.
    idx = head + count - 1
}
```

**Local verification:** a separate Swift 5.9 test package run in Docker executed
all `RingBufferTests`, including `testAppendAndOrder`,
`testWrapDropsOldest`, `testRemoveAll`, and `testCapacityFloor`:

```text
Executed 4 tests, with 0 failures
```

This was **not** a full iOS Xcode build; it verified the pure `RingBuffer`
implementation and its tests only.

**Commit:** `07bffd0 Fix ring-buffer last element and stale gear test`.

**File:** `CarOBDiOS/Sources/CarOBDCore/Protocol/RingBuffer.swift`.

## Warnings printed but not shown as test blockers

The CI output contains warnings, but not reported failures:

- `SendableClosureCaptures` in `BLETransport.swift` for captured `self` /
  non-Sendable `BLETransport`
- `ImplicitStrongCapture` in `BLETransport.swift`
- XCTest framework/link warnings that XCTest was built for a newer iOS version
  while linking for iOS-simulator 15.0
- `IDERunDestination ... Supported platforms ... is empty`
- App Intents metadata messages
- Swift 6 checking warnings, while this project builds Swift 5

These warnings are documented, not claimed to be harmless, and not claimed fixed.
The shown test blockers were the explicit `self`, stale current-gear test, and
`RingBuffer.last`. A Swift 6 migration / Sendable review would need separate
verification.

## Required verification

1. Check out/push latest `main`, containing commits `9724b30`, `44f356e`, and
   `07bffd0`, plus this document.
2. Rerun Codemagic `ios-unsigned-ipa` / `CarOBDCoreTests`.
3. If it fails, capture the first `error:` lines + 5 lines of context and final
   `Failing tests`, not only truncated output.
4. Only after `CarOBDCoreTests` is green can the Release `OBDAgent` app-target
   build results be assessed.
5. SE1 device verification remains separate from compilation + unit tests.
