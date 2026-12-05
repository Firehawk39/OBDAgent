# OBDAgent — ELM327 Protocol & Transport Specification

Technical specification for `CarOBDCore`'s BLE/Wi-Fi transport layer, ELM327 initialization, and ISO 15765-2 (ISO-TP) multi-ECU framing.

---

## 1. iOS Permissions & Background Modes (`Info.plist`)

- **`NSBluetoothAlwaysUsageDescription`**: Required for BLE ELM327 adapter discovery & background connection.
- **`NSLocalNetworkUsageDescription`**: Required for Wi-Fi TCP ELM327 adapters.
- **`NSLocationWhenInUseUsageDescription` / `NSLocationAlwaysAndWhenInUseUsageDescription`**: Optional GPS speed, GPX route export, and Point A-to-B trip logging.
- **`UIBackgroundModes`**: `bluetooth-central`, `location`.

---

## 2. Adapter Transport Layer

### BLE GATT UUIDs
| Profile | Service UUID | Characteristic UUIDs |
| :--- | :--- | :--- |
| Standard ELM327 BLE (`FFF0`) | `0000fff0-0000-1000-8000-00805f9b34fb` | `fff1` (Notify/Read), `fff2` (Write) |
| Alternative (`FEE0`) | `0000fee0-0000-1000-8000-00805f9b34fb` | `fee1`, `fee2` |
| Standard 16-bit pattern | `0000{XXXX}-0000-1000-8000-00805f9b34fb` | e.g., `FFE0`/`FFE1`, `18F0`/`2AF0`/`2AF1` |
| Custom 128-bit adapter | `e47c8027-cca1-4e3b-981f-bdc47abeb5b5` | `1cce1ea8-bd34-4813-a00a-c76e028fadcb`, `cacc07ff-ffff-4c48-8fae-a9ef71b75e26` |

### Wi-Fi TCP
- Standard `NWConnection` TCP socket (typically `192.168.0.10:35000`, configurable host/port, 8s connect timeout).

---

## 3. ELM327 AT Command Set

### Initialization Sequence
1. `ATZ` — Reset adapter
2. `ATE0` — Echo off
3. `ATL0` — Linefeeds off
4. `ATS0` — Spaces off (compact hex responses)
5. `ATH1` — Headers on (required for multi-ECU / ISO-TP framing)
6. `ATAL` — Allow long (>7 byte) messages
7. `ATCAF1` — CAN automatic formatting on
8. `ATAT1` — Adaptive timing auto1 (`ATAT0`/`ATAT2` also supported)
9. `ATSP6` — ISO 15765-4 CAN (11-bit, 500 kbps) with `ATSP0` auto-detect fallback

### CAN / ISO-TP Commands
- **Headers & Filtering:** `ATSH` (e.g., `ATSH7E0`), `ATCRA` (e.g., `ATCRA7E8`), `ATCF`, `ATCM`, `ATCEA`
- **Flow Control:** `ATFCSH` (`ATFCSH7E0`), `ATFCSD` (`ATFCSD300000`), `ATFCSM1`, `ATCAF0`/`1`
- **Adaptive Timing & Timeout:** `ATAT1`/`ATAT2`, `ATST32` (200 ms), `ATST19` (100 ms), `ATST0C` (48 ms)

---

## 4. Bundled Resource Schemas (`CarOBDCore/Resources/`)

- `dtcdb_obdii.json`: Key-value map of generic SAE J2012 DTCs (`"P0133": "Description"`).
- `dtcdb_hyundai_kia.json`: Key-value map of manufacturer-specific DTCs.
- `CustomPIDs/*.json`: Array of custom PID definitions (`Header`, `Command`, `Name`, `Formula`, `Units`, `SBI`, `DL`, `MUL`, `DIV`, `OFS`, `SIG`, `BIT`, `RBS`, `RL`, `TP`).
- `hyundai_kia_service_routines.json` & `hyundai_kia_actuators.json`: Diagnostic routine and actuator test schemas.

> Sample fixtures are included in the repository for unit testing and CI. Users can drop their own full vehicle PID/DTC JSON packs into `CarOBDiOS/Sources/CarOBDCore/Resources/` for local builds.
