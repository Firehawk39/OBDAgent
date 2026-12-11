# OBDAgent — Architecture & Engineering Report

This document summarizes the system architecture, protocol engineering, safety design, and testability patterns implemented in **OBDAgent**.

---

## 1. Design Goals & Constraints

1. **Legacy Hardware Support:** Target `iOS 15.0+` (`arm64`) with zero iOS 16+ API dependencies (using `Path`/`Shape` charts, `HStack`, `.system(..., design: .monospaced)`, and `UIActivityViewController`), enabling unsigned `.ipa` sideloading on older devices such as an iPhone SE (1st Gen).
2. **Low-Cost Adapter Resilience:** Handle timing quirks, buffer limits, and echo/linefeed inconsistencies common in inexpensive BLE/Wi-Fi ELM327 adapters.
3. **Zero-Dependency Portability:** Pure Swift (`Foundation`, `CoreBluetooth`, `Network`, `SwiftUI`, `CoreLocation`, `MapKit`) on iOS, and zero-dependency Node.js (`tools/carobd-mcp/server.js`) for the desktop MCP bridge.
4. **Deterministic Offline Testing:** Decouple all protocol, safety, and telemetry logic into `CarOBDCore` behind the `OBDTransport` protocol so all 20 unit tests in `CarOBDCoreTests` run in CI without a physical car or adapter.

---

## 2. Layered System Architecture

```mermaid
flowchart LR
    UI["CarOBDApp (SwiftUI + MapKit)"] --> VM["OBDViewModel"]
    VM --> Session["ELM327Session"]
    VM --> Calc["CalculatedSensorEngine"]
    VM --> Trips["TripLogbookStore + GPSRouteManager"]
    VM --> MCP["MCPHttpServer (POSIX sockets :8766)"]
    Session --> Guard["OBDSafetyGuard (Fail-Closed)"]
    Session --> ISOTP["ISOTPAssembler + FormulaEvaluator"]
    Session --> Transport["OBDTransport Protocol"]
    Transport --> BLE["BLETransport (CoreBluetooth)"]
    Transport --> WiFi["WiFiTransport (NWConnection)"]
    Transport --> Mock["MockTransport (CI / Offline)"]
    Bridge["tools/carobd-mcp/server.js (stdio)"] -->|HTTP JSON-RPC 2.0| MCP
```

### Module Responsibilities

| Layer | Key Files | Responsibility |
| :--- | :--- | :--- |
| **Transport** | `OBDTransport.swift`, `BLETransport.swift`, `WiFiTransport.swift`, `MockTransport.swift` | Async send/receive abstraction over CoreBluetooth GATT (`FFF0`/`FEE0`/`FFE0`/`18F0` + custom 128-bit UUIDs), TCP sockets (`NWConnection`), and deterministic mock responses. |
| **Protocol & Framing** | `ELM327Session.swift`, `ISOTPAssembler.swift`, `PIDRegistry.swift` | Adapter initialization, 6-in-1 Mode 01 CAN batching, `ATH1` multi-frame ISO-TP reassembly, and 35 SAE J1979 standard PIDs. |
| **Decoding & Parity** | `FormulaEvaluator.swift`, `CustomPIDLoader.swift`, `DTCDecoder.swift`, `TelemetryParityEngine.swift` | Expression/byte-slice PID decoding, 112 unit conversions, DTC lookup, Speed-Density calculated sensors, CSV codec, and dashboard JSON importer. |
| **Safety & Service** | `OBDSafetyGuard.swift`, `HyundaiKiaServiceEngine.swift`, `VehicleCatalogLoader.swift`, `CodingBackupStore.swift` | Fail-closed command validation, motion/voltage interlocks, UDS `0x27` seed-key challenge-response, and pre-write coding backups. |
| **Telemetry & Trips** | `TelemetryAndTripEngine.swift`, `TripLogbookStore.swift`, `GPSRouteManager.swift` | CSV + GPX 1.1 recording, 0–60/0–100 acceleration timer, and Point A-to-B trip persistence with geocoded routes. |
| **Embedded MCP** | `MCPHttpServer.swift`, `tools/carobd-mcp/server.js` | On-device HTTP/JSON-RPC 2.0 server (`POST /mcp`) + Node.js stdio bridge for AI-assisted diagnostics. |

---

## 3. Key Technical Deep-Dives

### A. Bus Latency Optimization for ELM327 Clones
Polling 40+ PIDs sequentially over BLE/ELM327 can easily exceed 1–2 seconds per cycle. `ELM327Session` reduces bus overhead through four mechanisms:
1. **Auto-Discovery on Connect:** Probes supported Mode 01 PIDs (`0100`, `0120`, `0140`) and active CAN ECUs (`7E0`–`7E1`, `7D1`, `7C6`, `7A0`, `7D4`, `7B3`) once on connect, automatically skipping offline modules (e.g., `7E1` TCM on manual/iMT vehicles).
2. **6-in-1 Mode 01 CAN Batching:** Packs up to 6 standard PIDs into a single CAN request (`010C0D05...`) with automatic fallback to single-frame hints (`01xx1`) or individual queries if an adapter rejects multi-PID frames.
3. **Custom PID Request Grouping:** Groups UDS `0x22` PIDs sharing the same CAN header and command into one bus transaction.
4. **Tiered Polling & Adaptive Timing:** High-frequency sensors (RPM, boost, speed, throttle) poll in the fast tier, while temperatures, trims, and voltages poll in the slow tier, paired with selectable `ATST32` / `ATST19` / `ATST0C` timing profiles.

### B. Fail-Closed Safety Architecture (`OBDSafetyGuard`)
Because OBD-II adapters can issue arbitrary CAN/UDS frames, `OBDSafetyGuard` enforces defense-in-depth at both the session (`ELM327Session.sendRaw`) and UI/MCP layers:
- **Read-Only Default:** `safeReadOnlyMode` defaults to `true`, blocking `04` (Clear DTCs), `10`/`27`/`28`/`2F`/`30`/`31`/`3E` (UDS write/control services), and raw non-diagnostic commands.
- **Physical Interlocks:** Even when read-only mode is explicitly disabled by the user, write/actuator operations require **vehicle speed <= 1.0 km/h** and **battery voltage >= 11.8 V**.
- **Permanent Blocklist:** Flash/memory/reset/EEPROM commands (`11`, `28`, `34`–`37`, `3D`, `85`, `1002`, `ATPP`, `ATBRD`, `ATIB`, `ATBI`) are unconditionally rejected.
- **Pre-Write Backup:** `CodingBackupStore` snapshots existing ECU coding bytes before any routine writes new values.

### C. On-Device MCP Server (`MCPHttpServer`)
`MCPHttpServer` embeds a POSIX-socket HTTP/JSON-RPC 2.0 server directly inside the iOS app (`POST /mcp` on port `8766`, bound to all interfaces including VPN tunnels). It exposes read-only diagnostic tools (`carobd_get_status`, `carobd_get_live_pids`, `carobd_read_dtcs`, `carobd_query_obd`, `carobd_get_diagnostics`, `carobd_get_logs`, `carobd_run_health_check`, `carobd_control_monitoring`) so an AI agent on the same LAN can inspect live telemetry and fault codes while remaining strictly bounded by `OBDSafetyGuard`.

---

## 4. Verification & CI/CD

- **Unit Test Suite (`CarOBDCoreTests`):** 20 `XCTest` cases covering Mode 01/03 decoding, `FormulaEvaluator` (including conditionals and `A..FZ` variables), `ISOTPAssembler` multi-frame reassembly, 112 unit conversions, `OBDSafetyGuard` interlocks and blocklists, `MCPRouter` JSON-RPC handling, `CalculatedSensorEngine`, `TelemetryCSVCodec`, `CodingBackupStore`, and `ActiveTripTracker`.
- **CI Pipeline (`codemagic.yaml`):** Runs on `mac_mini_m2` — generates `OBDAgent.xcodeproj` via `xcodegen`, executes `xcodebuild test -scheme CarOBDCoreTests` on the iOS Simulator, and builds/packages an unsigned `arm64` Release `.ipa` (`OBDAgent-unsigned.ipa`).
