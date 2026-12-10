# OBDAgent ↔ Car Scanner Core-Parity Implementation Plan

## Objective

Use the recovered Car Scanner IPA behavior as an engineering specification and bring OBDAgent closer in core adapter operation: profile selection, request scheduling, ECU probing, PID decoding, diagnostics, freshness, calculated sensors, and records.

This plan does not copy proprietary executable code. It uses recovered schemas, protocol bytes, method contracts, database records, and observed behavior to implement compatible behavior in OBDAgent while preserving OBDAgent's fail-closed safety model.

## Scope lock: UI/UX frozen

For this implementation cycle, do not modify SwiftUI screens, navigation, themes, dashboard layouts, typography, colors, gestures, or interaction flows. Existing UI/UX remains the presentation shell. Core work may expose new state through existing models/MCP/test interfaces, but UI adoption is deferred to a later phase after adapter parity is validated.

## 1. What OBDAgent already has

### Adapter and transport layer

| Existing capability | Current implementation | Status |
| --- | --- | --- |
| BLE discovery and GATT transport | `BLEDiscoveryScanner`, `BLETransport` | Present |
| Wi-Fi ELM transport | `WiFiTransport` | Present |
| Deterministic demo/mock adapter | `MockTransport` | Present |
| Transport abstraction | `OBDTransport` | Present |
| ELM initialization | `ELM327Session.initialize` | Present |
| Adaptive speed profiles | `applySpeedProfile` | Present |
| Raw command path | `sendRaw` | Present, safety-gated |
| MCP remote access | `MCPHttpServer`, Node bridge | Present |
| MFi/external accessory transport | None | Missing |

### Protocol and decoding layer

| Existing capability | Current implementation | Status |
| --- | --- | --- |
| CAN 11-bit header mapping | `CAN11bitHelper` | Present |
| ISO-TP single/first/consecutive/flow-control parsing | `ISOTPAssembler` | Present |
| Standard Mode 01 PIDs | `PIDRegistry` | Present, reduced registry |
| Supported-PID bitmap parsing | `PIDRegistry.parseSupportedBitmask` | Present |
| Custom PID JSON loading | `CustomPIDLoader` | Present |
| Formula evaluation | `FormulaEvaluator` | Present |
| 112 unit codes | `CustomPIDLoader.unitLabel` / `UnitConverter` | Present |
| Standard DTC decoding | `DTCDecoder` | Present |
| Hyundai/Kia DTC lookup | bundled `dtcdb_hyundai_kia.json` | Present, small fixture |
| Mode 02 freeze frame | `ELM327Session.readFreezeFrameValues` | Present |
| Mode 06 tests | `ELM327Session.readMode06Tests` | Present |
| Mode 09 VIN/vehicle information | `readMode09VehicleInfo` | Present |
| Multi-ECU DTC reads | `readMultiECUDTCs` | Present |
| UDS `0x22` custom PID reads | `queryCustomPID(s)` | Present |
| Hyundai/Kia UDS services | `HyundaiKiaServiceEngine` | Present, narrow database |
| Seed/key families | `HyundaiKiaSeedKey` | Present for known families |

### Safety and persistence layer

| Existing capability | Current implementation | Status |
| --- | --- | --- |
| Fail-closed raw-command guard | `OBDSafetyGuard` | Present |
| Motion and voltage interlocks | `OBDSafetyGuard` | Present |
| Permanent destructive-command blocklist | `OBDSafetyGuard` | Present |
| Coding backup/restore store | `CodingBackupStore` | Present |
| Telemetry recording | `TelemetryRecorder` | Present |
| CSV/GPX export | `TelemetryAndTripEngine` | Present |
| Fuel log and maintenance store | `FuelLogStore`, `MaintenanceStore` | Present |
| GPS route/trip tracking | `GPSRouteManager`, `TripLogbookStore` | Present |

### UI and application layer

OBDAgent already contains a dashboard canvas, themes, diagnostics/tools views, settings, vehicle/fuel/care/trip tabs, live charts, MCP status, and Demo Mode. The recent polling-generation fix also protects reconnects, cycle atomicity, and chart freshness.

## 2. What the decompile shows Car Scanner has that OBDAgent should adopt

### Highest-value core behavior gaps

1. **Profile-driven session configuration**

   Car Scanner profiles contain adapter initialization, default headers, receive filters, protocol selection, tester-present behavior, Mode 01 prefixes, DTC sequences, ECU-info sequences, PID index ranges, and profile-specific tweaks. OBDAgent currently has these values distributed across code and narrow vehicle fixtures.

2. **Packed profile database and codec**

   The recovered `ProfileDatabaseV8`, `ProfilePidsV8Codec`, `ProfileCatalogV8`, and packed `v8:` records provide a scalable way to load brands, fitments, ECUs, PIDs, and profile-specific behavior. OBDAgent currently loads small readable JSON fixtures.

3. **Profile-aware scheduler**

   Car Scanner has separate request producers, live-data models, scan tasks, supported-PID testing, and connection optimization settings. OBDAgent has tiered polling, but its scheduling model is not yet profile-driven or equivalent across all request types.

4. **Much broader sensor and calculated-PID catalog**

   The recovered classes include standard PIDs, Mode 22 PIDs, text-valued PIDs, calculated boost, fuel-rate, economy, power, GPS, distance, EV, and statistics families. OBDAgent implements the important Hyundai i20 calculations but not the full catalog.

5. **Broader ECU and diagnostic database**

   The extracted Hyundai/Kia files contain substantially more DTCs, service routines, coding definitions, smart-junction data, TPMS data, dashboard variants, and actuators than OBDAgent's current fixtures.

6. **Adapter compatibility matrix**

   Car Scanner exposes BLE, Wi-Fi, MFi/external accessory, adapter-specific initialization, timing, compatibility, terminal, and advanced optimization settings. OBDAgent lacks MFi and the full adapter-profile matrix.

7. **Record and import compatibility**

   Car Scanner declares BRC, CBZ, and CSV records and has record/profile import paths. OBDAgent has CSV/GPX and dashboard JSON support but not the full BRC/CBZ behavior.

## 3. Replacement map

The word “replace” means replace or extend the core behavior behind the existing OBDAgent interfaces. It does not mean deleting working transport, safety, UI, or MCP code.

| OBDAgent area | Keep | Replace/extend with recovered Car Scanner behavior |
| --- | --- | --- |
| `OBDTransport`, BLE, Wi-Fi, Mock | Yes | Add adapter capability profiles and transport-specific tuning |
| `ELM327Session` | Yes | Move initialization, headers, filters, timing, tester-present, and retry rules into profile data |
| `ISOTPAssembler` | Yes | Add profile-controlled flow-control and multi-frame timeout policies |
| `PIDRegistry` | Yes | Add profile-selected standard PID catalog and broader Mode 22/ECU PID registry |
| `CustomPIDLoader` | Yes | Add `v8:` packed profile codec, richer text/sentinel/bit modes, profile identity and support rules |
| `FormulaEvaluator` | Yes | Validate against recovered formulas; add missing formula semantics only where proven by fixtures/pseudocode |
| `DTCDecoder` | Yes | Replace small dictionaries with normalized, versioned database loaders |
| `HyundaiKiaServiceEngine` | Yes | Import the broader routine/coding/actuator schemas behind the existing safety gates |
| `OBDSafetyGuard` | Yes, unchanged as the final authority | Apply it to every imported write/service/actuator operation |
| `CarOBDApp` polling | Yes structurally | Replace ad-hoc scheduling decisions with a profile-aware request graph and freshness model |
| Telemetry/calculated sensors | Yes | Add recovered calculated-PID definitions and exact bucket/update semantics |
| Dashboard UI | Yes | Add profile/layout import and sensor availability states; do not copy proprietary UI code |
| CSV/GPX recorder | Yes | Add compatible CSV column identity and investigate BRC/CBZ only if format evidence is sufficient |
| MCP server | Yes | Expose profile, scheduler, freshness, ECU, and request-trace diagnostics |

## 4. Implementation phases

### Phase 0 — Baseline and regression lock

Before changing behavior:

- freeze current Demo Mode output as golden fixtures;
- record current initialization commands, request order, response parsing, polling cadence, and chart freshness;
- add a profile/session trace format containing timestamp, profile, transport, header, command, response, decoder, value, and freshness;
- keep all current safety tests and mock tests passing.

Deliverable: `CarOBDCore` parity baseline and a replayable trace corpus.

### Phase 1 — Introduce the profile-driven core

Add new model types without changing the transport API:

```text
VehicleProfile
AdapterProfile
ECUProfile
RequestDefinition
PIDDefinition
DiagnosticSequence
PollingPolicy
FreshnessPolicy
```

Move these decisions out of `ELM327Session` constants and into profile data:

- AT initialization sequence;
- protocol and default header;
- receive filters;
- flow-control header/data/mode;
- tester-present command and interval;
- Mode 01 batching rules;
- Mode 22 grouping rules;
- retry and timeout policy;
- ECU online/offline state policy.

Acceptance gate: existing Hyundai i20 profile produces the same commands and values as before.

### Phase 2 — Implement the packed profile/PID codec

Implement a safe Swift reader for the recovered `v8:` schema:

- catalog and shard loading;
- outer profile record fields;
- compact PID keys;
- `CMD`, `HDR`, `NM`, `SNM`, `UN`, `SBI`, `DL`, `MUL`, `DIV`, `OFS`, `SIG`, `BIT`, `RBS`, `RL`, `TP`, `FR`, `BCM`, `ACM`, and `TVV`;
- byte-set and formula modes;
- profile identity and fitment filtering;
- validation and fallback when a record is malformed.

Do not bundle every brand first. Start with Hyundai/Kia and the current i20 profile, then add other brands behind a separate resource target.

Acceptance gate: recovered fixture records decode to the same values as current readable fixtures and known protocol captures.

### Phase 3 — Replace polling with a request graph

Create a scheduler that models Car Scanner's behavior explicitly:

```text
profile → ECU availability → request groups → transport queue
        → response assembler → decoder → snapshot commit
        → calculated sensors/charts/recorder/MCP
```

Required behavior:

- fast/slow/custom/diagnostic tiers;
- one in-flight adapter transaction per transport;
- request grouping by header/command;
- skip unsupported/offline ECUs;
- per-value timestamp and freshness;
- immutable snapshot commits per priority/request group, so fast values become visible before slower groups finish;
- retry/backoff by request class;
- cancellation and generation guards on disconnect/reconnect;
- tester-present scheduling for profiles that require it.

Acceptance gate: deterministic replay produces stable order, no duplicate polling, no stale-value overwrite, and measured cycle latency.

### Phase 4 — Expand Hyundai/Kia parity

Normalize and import the extracted Hyundai/Kia databases:

- DTC descriptions;
- BCM and smart-junction definitions;
- dashboard variants;
- TPMS;
- parking brake;
- service routines;
- actuator definitions;
- coding templates and prerequisites.

Map them to existing `VehicleCatalogLoader`, `HyundaiKiaServiceEngine`, and `CodingBackupStore`. Every write remains blocked by `OBDSafetyGuard`, stationary checks, voltage checks, and explicit user confirmation.

Acceptance gate: read-only routines and diagnostics work from replayed traces; write paths remain fail-closed in tests.

### Phase 5 — Calculated sensors, records, and core-state parity

Add recovered calculated sensor definitions behind the existing telemetry engine:

- boost and RPM x1000;
- instant/average fuel rate and economy;
- power and torque-derived values;
- GPS speed/altitude/distance;
- Trip/10-second/Today/Week/Total buckets;
- EV calculations where vehicle data exists.

Then add only core/data behavior:

- explicit unavailable/stale/error state in the snapshot model;
- compatible CSV identity and ordering;
- record import/export only after format fixtures are verified;
- MCP and test visibility for the new state.

Do not change dashboard layouts, views, navigation, themes, or user interaction in this phase. The current UI may continue consuming the existing snapshot surface.

Acceptance gate: dashboard, chart, recorder, and MCP all consume the same immutable snapshot.

### Phase 6 — Adapter compatibility and runtime validation

Add adapter capability metadata and, only when hardware is available:

- BLE adapter variants;
- Wi-Fi adapter variants;
- MFi/external accessory transport;
- adapter-specific initialization and timing;
- packet loss, reconnect, prompt, and negative-response behavior.

Run Car Scanner and OBDAgent side-by-side with the same authorized adapter and compare:

- command bytes and order;
- headers and filters;
- response timing;
- decoded values;
- unavailable/stale transitions;
- DTC and ECU state;
- records and calculated sensors.

## 5. Recommended implementation order

1. Profile/session model and trace format.
2. Packed `v8:` profile/PID reader.
3. Profile-aware polling/request graph.
4. Snapshot freshness and error-state model.
5. Hyundai/Kia database expansion.
6. Calculated sensor catalog parity.
7. Record/MCP parity without UI changes.
8. Additional adapter transports and real-device validation.
9. Deferred UI/UX integration only after the core parity gates pass.

This order improves the adapter core first. UI expansion before the profile/scheduler work would reproduce screens without reproducing the behavior that drives them.

## 6. Safety and legal boundaries

- Keep OBDAgent's safety guard stricter than the recovered app where appropriate.
- Do not import or execute destructive routines merely because they appear in the recovered database.
- Require vehicle-specific validation before enabling any write or actuator operation.
- Use recovered schemas and observable behavior as compatibility references; do not redistribute proprietary binaries or claim recovered pseudocode is original source.
- Keep all analysis artifacts separate from production resources until their provenance, schema, and safety impact are reviewed.

## 7. Definition of done

Core parity is complete when, for a supported vehicle/profile and adapter:

- initialization and request order match the reference traces;
- supported PIDs and ECU availability converge the same way;
- values, units, signedness, text variants, and freshness match;
- diagnostics and read-only services match;
- calculated sensors and trip buckets match;
- dashboard/chart/record/MCP consumers use the same snapshot;
- reconnect, timeout, negative response, and offline ECU behavior match;
- all write operations remain safety-gated and tested.

## 8. Execution status (last updated by Codex on 2026-12-10 14:01 IST)

The implementation pass completed the locally actionable core work below. “Complete” here means the code path is present; the Definition of Done still requires replay and device validation.

**Authorship and timing:** The profile/trace/codec/scheduler/snapshot foundation and the related protocol, telemetry, safety, and MCP changes in this pass were made by Codex in this conversation on 2026-12-10. The workspace did not record per-file edit times for that earlier work. The later live-polling responsiveness changes are separately timestamped at 14:01 IST in `common.md`.

| Area | Status | Notes |
| --- | --- | --- |
| Profile/session model and trace format | Implemented | Adapter, vehicle, ECU, polling, freshness, request schedule, diagnostic sequence, bounded trace, and trace replay models are present. |
| Packed v8 reader | Implemented as a loader; integration remains | Reads observed outer records and compact PID fields, with malformed-row isolation. Recovered profile catalog/shard JSON exists under `tools/extracted_db`; it has not yet been narrowed to the selected i20/iMT profile, added to the app resource bundle, and validated against current readable PID fixtures. |
| Request graph and snapshot freshness | Implemented; performance validation pending | Codex (this session) changed `CarOBDApp.swift` and `ELM327Session.swift`: Mode 01 discovery targets the engine ECU first; live polling starts before full ECU/VIN discovery; fast values publish before lower-priority reads; at most six due non-fast standard PIDs and one custom command group are polled per cycle. Connection-generation guards prevent an old discovery task from overwriting a newer connection. Separate priority response, update interval, and full-cycle timings are exposed through diagnostics. `git diff --check` passed; no Swift/Xcode build ran, and no i20 hardware latency comparison was possible because the connected app had no active adapter session. Runtime poll logs are sampled, not emitted for every cycle. |
| Hyundai/Kia data expansion | Loader support implemented; app bundle incomplete | Broader extracted data is available under `tools/extracted_db/hyundai_kia` and includes DTC, service, actuator, TPMS, parking-brake, dashboard-variant, BCM, and smart-junction files. These datasets have not yet all been normalized, vehicle-checked, safety-reviewed, and included in app resources; current bundled JSON files are still small fixtures. |
| Calculated sensors and recorder | Partially implemented | Existing telemetry calculations were extended and recorder column order is stable. Full Car Scanner bucket semantics have not been established from an executable trace fixture. |
| Record compatibility | Header inspection only | BRC v2 marker/header and ZIP signature are recognized. Payload decoding and CBZ import remain deferred because the record payload schema is not independently verified. |
| Adapter compatibility and runtime validation | Pending external validation | BLE/Wi-Fi/mock profiles are represented. MFi transport, a physical adapter, and side-by-side Car Scanner captures are unavailable in this workspace. |
| Regression/build gate | Not run | This Windows workspace has no Swift/Xcode toolchain available. No tests or build were run in this pass. |

### Remaining inputs for full parity

1. Convert the available extracted Hyundai/Kia databases and profile shards into a vehicle-specific, fitment-checked app resource set; validate decoded PID fixtures against the existing readable pack. Other brands remain intentionally out of scope.
2. Provide verified BRC and CBZ record samples or the record schema needed to validate payload decoding and archive import.
3. Run the Swift package/app build and existing regression suite on a host with the required Apple toolchain, then fix any compiler or regression findings.
4. Capture replayable traces and perform the same-adapter comparison on the supported i20 and ELM327 hardware. MFi is outside the current target unless the product scope changes.

Until those gates pass, this is an implemented core foundation and not a claim of full Car Scanner parity. Keep the UI/UX scope lock in force. The extracted source databases are present; their absence from the app bundle must not be described as unavailable source data.
