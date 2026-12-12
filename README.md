# OBDAgent — Native iOS OBD-II Telemetry, Diagnostics & On-Device MCP Agent

[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138.svg?style=flat&logo=swift&logoColor=white)](https://swift.org)
[![iOS 15.0+](https://img.shields.io/badge/iOS-15.0%2B-007AFF.svg?style=flat&logo=apple&logoColor=white)](https://developer.apple.com/ios/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**OBDAgent** is a lightweight, native Swift/SwiftUI iOS diagnostic and telemetry application built for **2022+ Hyundai/Kia CAN-bus vehicles** (targeted at the Hyundai i20 N Line 1.0 T-GDI iMT) over **BLE and Wi-Fi ELM327 adapters**, featuring an **embedded HTTP/JSON-RPC 2.0 Model Context Protocol (MCP) server** for live AI-assisted vehicle diagnostics.

Designed from the ground up for **iOS 15.0+ (`arm64`)** compatibility, zero third-party SDK bloat, fail-closed ECU write safety, and full offline unit testability via `MockTransport`.

*Documentation updated 2026-12-13 by **OpenCode** (iPhone SE 1st Gen performance & resource optimization suite); P0/P1/hero fast-lane work is attributed to **Trae**.*

---

## Key Engineering Highlights

- **Multi-ECU ISO-TP & ELM327 Protocol Engine (`CarOBDCore`):**
  - Resilient ELM327 initialization (`ATZ`, `ATE0`, `ATL0`, `ATS0`, `ATH1`, `ATAL`, `ATCAF1`, `ATSP6` with `ATSP0` fallback) and adaptive timing profiles (`ATAT1`/`ATAT2`, `ATST32`/`ATST19`/`ATST0C`).
  - **Chunked Mode 01 CAN Batching** (`queryMode01Batch`, max 3 PIDs per request — 4+ timed out on the tested ELM327 clone) and header/command grouping for custom UDS (`0x22`) PIDs to minimize bus round-trips on low-cost adapters.
  - **ISO 15765-2 (ISO-TP) Multi-Frame Reassembly** (`ISOTPAssembler`) with `ATH1` CAN flow-control (`ATFCSH`, `ATFCSD300000`, `ATFCSM1`) across 7 ECUs (`7E0` ECM, `7E1` TCM, `7D1` ABS/ESC, `7C6` Cluster, `7A0` BCM/TPMS, `7D4` MDPS, `7B3` FATC).
  - **35 SAE J1979 Standard Mode 01 PIDs** (`PIDRegistry`) + **Custom Formula Evaluator** (`FormulaEvaluator`) supporting `A..Z`/`AA..FZ` byte variables, bitwise ops, conditionals (`if(...)`, `And(...)`), byte-slice/endianness/signedness decoding, and 112 unit mappings.
  - **Displayed-only polling by default** (`smartSensorPolling=true`) with a separate **Record All Sensors** switch: when recording, every registered supported PID is logged, including optional throttle-position PIDs `0x11/0x45/0x47/0x4C`. The displayed `Throttle` label is always sourced from accelerator pedal `0x49`.
- **Fail-Closed ECU Safety Architecture (`OBDSafetyGuard`):**
  - `safeReadOnlyMode` enabled by default across session, UI, and MCP layers.
  - Motion interlock (`<= 1.0 km/h`) and battery voltage interlock (`>= 11.8 V`) before any diagnostic write/actuator command.
  - Permanent blocklist on destructive UDS/adapter commands (`11`, `28`, `34`, `35`, `36`, `37`, `3D`, `85`, `1002`, `ATPP`, `ATBRD`, `ATIB`, `ATBI`) and automatic pre-write coding backup (`CodingBackupStore`).
- **Telemetry, Calculated Sensors & GPS Trip Logbook:**
  - `CalculatedSensorEngine`: Speed-Density fuel rate, calculated boost, instant power, economizer, and persistent `Trip` / `10s` / `Today` / `Week` / `Total` fuel-distance accumulators.
  - **Drag-and-Drop 8pt-Snap Dashboard Canvas** with 6 themes, HUD mirror mode, live poll-cycle latency (`ms`), CSV/GPX 1.1 export, and JSON layout/CSV log import.
  - **Point A-to-B GPS Trip Logbook** (`TripLogbookStore` + `GPSRouteManager`) using `CoreLocation` and `MapKit` (`MKPolyline`, geocoded start/end pins, idle vs. driving time, harsh braking/acceleration events).
- **Embedded On-Device MCP Server & Stdio Bridge:**
  - `MCPHttpServer` runs a POSIX-socket HTTP/JSON-RPC 2.0 endpoint (`POST /mcp` on port `8766`, bound to all available interfaces) exposing live PIDs, DTCs, health checks, logs, read-only OBD queries, and clamped runtime scheduler tuning (`carobd_get_tuning`, `carobd_set_tuning`, `carobd_reset_tuning`, `carobd_export_tuning`).
  - Zero-dependency Node.js stdio bridge (`tools/carobd-mcp/server.js`) connects desktop AI clients directly to the iPhone over LAN.

---

## Repository Structure

```text
OBDAgent/
├── CarOBDiOS/
│   ├── Package.swift                 # Swift Package Manager manifest (CarOBDCore + Tests)
│   ├── project.yml                   # XcodeGen project definition (iOS 15.0+, arm64)
│   ├── Sources/
│   │   ├── CarOBDCore/
│   │   │   ├── Protocol/             # ELM327Session, ISOTPAssembler, OBDSafetyGuard, TelemetryParityEngine, etc.
│   │   │   ├── Transport/            # OBDTransport protocol, BLETransport, WiFiTransport, MockTransport
│   │   │   ├── MCP/                  # Embedded NWListener HTTP/JSON-RPC 2.0 MCP server
│   │   │   └── Resources/            # Sample DTC/PID/routine JSON fixtures for CI & testing
│   │   └── CarOBDApp/                # SwiftUI views, OBDViewModel, CoreLocation/MapKit trip manager
│   └── Tests/CarOBDCoreTests/        # 20 unit tests covering protocol, safety, telemetry & MCP
├── tools/carobd-mcp/                 # Zero-dependency Node.js stdio-to-HTTP MCP bridge
├── docs/
│   ├── ARCHITECTURE.md               # Engineering & systems architecture report
│   └── OBD_PROTOCOL_SPEC.md          # ELM327, ISO-TP, BLE GATT & resource schema spec
├── codemagic.yaml                    # CI/CD: XcodeGen -> XCTest -> Unsigned Release .ipa
├── LICENSE                           # MIT License
└── README.md
```

---

## Build, Test & CI

### Run Unit Tests (macOS / Xcode or Codemagic CI)
```bash
cd CarOBDiOS
xcodegen generate
xcodebuild test \
  -project OBDAgent.xcodeproj \
  -scheme CarOBDCoreTests \
  -destination "platform=iOS Simulator,name=iPhone 15" \
  CODE_SIGNING_ALLOWED=NO
```
Or via Swift Package Manager on macOS:
```bash
cd CarOBDiOS
swift test
```

### Custom Vehicle Data
Sample JSON fixtures are bundled in `CarOBDiOS/Sources/CarOBDCore/Resources/` so unit tests and CI run cleanly out of the box. For personal vehicle builds, you can place full DTC, custom PID, or service routine JSON files matching the schemas in [`docs/OBD_PROTOCOL_SPEC.md`](docs/OBD_PROTOCOL_SPEC.md) into `CarOBDiOS/Sources/CarOBDCore/Resources/`.

### Live MCP Bridge Usage
```bash
# Point the Node.js stdio bridge at your iPhone's LAN IP (shown in the app's Connect tab)
CAROBD_MCP_URL=http://192.168.1.42:8766/mcp node tools/carobd-mcp/server.js
```

---

## Documentation
- **[OBDAgent ↔ Car Scanner Core-Parity Plan](docs/OBDAGENT_CARSCANNER_PARITY_IMPLEMENTATION_PLAN.md)** — Current core inventory, replacement map, phased adapter-parity plan, safety gates, and frozen UI/UX scope.
- **[IPA Decompilation Execution Record](docs/IPA_DECOMPILATION_EXECUTION_RECORD.md)** — Timestamped Codex execution log, toolchain provenance, AOT/native results, complete ARM64 inventory, generated artifacts, and limitations.
- **[Car Scanner IPA Reverse-Engineering Record](docs/CARSCANNER_IPA_REVERSE_ENGINEERING.md)** — Extracted IPA structure, Ghidra/REA findings, feature map, byte-level OBD/UDS schematics, profile databases, and CarOBD parity notes.
- **[Architecture & Engineering Report](docs/ARCHITECTURE.md)** — Detailed breakdown of protocol optimization, safety interlocks, transport abstraction, and embedded MCP design.
- **[ELM327 Protocol & Transport Spec](docs/OBD_PROTOCOL_SPEC.md)** — BLE GATT UUIDs, AT command sequences, ISO-TP framing, and resource schemas.

---

## Disclaimer
This project is a personal/educational automotive diagnostic and telemetry tool. It is **not** affiliated with, endorsed by, or associated with Hyundai Motor Company, Kia Corporation, or any third-party OBD-II application vendor. Always keep `Safe Read-Only Mode` enabled unless you understand the vehicle-specific risks of UDS diagnostic routines, and never interact with the app while driving.

## License
Released under the [MIT License](LICENSE).
