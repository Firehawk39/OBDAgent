# Vehicle & OBD-II Hardware Profile

> **Privacy Note:** VIN, LAN IP addresses, and personal/network identifiers have been redacted from this document.

*Document updated 2026-12-12 by **OpenCode AI agent**; P0/P1/hero fast-lane work is attributed to **Trae**.*

---

## 1. Vehicle Summary
- **Model**: Hyundai i20 1.0 T-GDI (BI3 / BC3)
- **VIN**: `[REDACTED]`
- **Vehicle Pack**: `Hyundai_i20_1.0_Turbo_BI3_BC3`
- **OBD-II Protocol**: ISO 15765-4 CAN (11-bit, 500 kbps — `ATSP6`, pins 6 & 14)

---

## 2. OBD-II Adapter Profile
- **Reported Firmware**: `ELM327 v2.1` *(generic clone firmware)*
- **Active Timing Profile**: `Fast` (`ATAT2` + `100ms` timeout, `batchMode01=true`)
- **Observed Poll Cycle Latency**: `~884 ms` on broadcast `7DF` (due to clone turnaround ~40–80ms/cmd and `7E9` negative-response fallbacks)
- **Known Adapter Behavior**:
  - Drops or truncates multi-ECU responses when `7E9` (TCM) replies faster than `7E8` (ECM) on broadcast `7DF`.
  - Targeting `7E0` directly avoids `7E9` shadowing and enables batch Mode 01 (`01xx...`) reads.
- **Recommended Upgrades (Read-Only Telemetry on iOS)**:
  - **Budget**: Vgate iCar Pro BLE 4.0 (auto-sleep, reliable iOS BLE)
  - **Performance**: OBDLink CX (BLE) or OBDLink MX+ (fastest ISO-TP turnaround)

---

## 3. ECU Coverage (Probed via UDS / OBD-II)

| Header | Response | Module | Status | OEM Part Number |
| :--- | :--- | :--- | :--- | :--- |
| `7E0` | `7E8` | **ECM** (`ECM-EngineControl`) | **Online** | `3910304BV0` |
| `7E1` | `7E9` | **TCM / iMT Clutch** | **Online** | `95441-26AG0` |
| `7D1` | — | ABS / ESC / VSM | No response | — |
| `7C6` | — | Cluster (IPC) | No response | — |
| `7A0` | — | BCM / SJB / TPMS | No response | — |
| `7D4` | — | MDPS (Power Steering) | No response | — |
| `7B3` | — | FATC (Climate Control) | No response | — |

*(Modules with no response on standard pins 6 & 14 are typically behind a Central Gateway or on a separate vehicle CAN bus.)*

---

## 4. Complete Supported OBD-II PIDs

### ECM (`7E0` → `7E8`) — 39 Mode 01 PIDs
- **Block `01–20` (`0100` → `BE3EA813`, 17 PIDs):**
  - `01` Monitor status since DTCs cleared
  - `03` Fuel system status
  - `04` Calculated engine load
  - `05` Engine coolant temperature
  - `06` Short term fuel trim — Bank 1
  - `07` Long term fuel trim — Bank 1
  - `0B` Intake manifold absolute pressure (MAP)
  - `0C` Engine speed (RPM)
  - `0D` Vehicle speed
  - `0E` Timing advance
  - `0F` Intake air temperature (IAT)
  - `11` Throttle position
  - `13` Oxygen sensors present
  - `15` Oxygen Sensor 2
  - `1C` OBD standard
  - `1F` Run time since engine start
  - `20` PIDs supported `[21–40]`
- **Block `21–40` (`0120` → `A005B011`, 9 PIDs):**
  - `21` Distance traveled with MIL on
  - `23` Fuel rail gauge pressure (GDI high-pressure rail)
  - `2E` Commanded evaporative purge
  - `30` Warm-ups since codes cleared
  - `31` Distance traveled since codes cleared
  - `33` Absolute barometric pressure
  - `34` Oxygen Sensor 1 (equivalence ratio & current)
  - `3C` Catalyst temperature (Bank 1, Sensor 1)
  - `40` PIDs supported `[41–60]`
- **Block `41–60` (`0140` → `FED08C00`, 13 PIDs):**
  - `41` Monitor status this drive cycle
  - `42` Control module voltage
  - `43` Absolute load value
  - `44` Commanded air-fuel equivalence ratio ($\lambda$)
  - `45` Relative throttle position
  - `46` Ambient air temperature
  - `47` Absolute throttle position B
  - `49` Accelerator pedal position D
  - `4A` Accelerator pedal position E
  - `4C` Commanded throttle actuator
  - `51` Fuel type
  - `55` Short term secondary O2 sensor trim
  - `56` Long term secondary O2 sensor trim

> **ECU support is not app read scope.** This list is what the ECM reports as supported. The app only reads PIDs it registers and schedules. As of 2026-12-12, `Throttle` is displayed from accelerator pedal `0x49`; optional throttle-position PIDs `0x11`, `0x45`, `0x47`, and `0x4C` are registered but are read only in full scope (`recordAllSensors=true` while CSV recording, or `smartSensorPolling=false`) and are never displayed.

### ECM (`7E0` → `7E8`) — Mode 09 (`0900` → `55400000`)
- `02` VIN (`[REDACTED]`)
- `04` Calibration ID (`[REDACTED]`)
- `06` Calibration Verification Numbers (CVN)
- `08` In-use Performance Tracking
- `0A` ECU Name (`ECM-EngineControl`)

### TCM / iMT Clutch (`7E1` → `7E9`)
- **Mode 01** (`0100`→`80100001`, `0120`→`00018001`, `0140`→`80000000`): `01, 0C, 20, 30, 31, 40, 41`
- **Mode 09** (`0900`→`14400000`): `04` (Cal ID), `06` (CVN), `0A` (ECU Name)

---

## 5. Applied Fixes & Workarounds (In OBDAgent)
- **Unblocked All 39 ECM Mode 01 PIDs & Live RPM (`ELM327Session.swift`)**:
  - *Problem*: Broadcasting on `7DF` caused `7E9` (TCM) to reply first with `7F 01 12` or its 7-PID bitmap, shadowing `7E8` (ECM) and breaking `batchMode01` + live RPM (`010C`) updates.
  - *Fix Applied*: Updated `scanSupportedMode01PIDs()` to query `7E0` directly (then merge `7E1`, with `7DF` fallback) and restore `7DF`; updated `queryMode01Batch()` and `querySingleMode01()` to default to `header: "7E0"`.
- **Latency Reduction**:
  - Targeting `7E0` avoids `7E9` negative-response fallbacks so `batchMode01` can read up to 6 PIDs per CAN frame instead of falling back to single-PID round-trips.
  - Switching `elmSpeedProfile` to `Turbo` (`ATST0C`) further reduces timeout wait per frame.

---

## 6. Unsupported / Special Notes
- **Standard Odometer (`01A6`)**: Not supported (`7E9 03 7F 01 12`). Cluster (`7C6`) does not respond over this adapter, so the app's odometer tile uses manual/fuel-log entry (or defaults to `15000` km).

---

## 7. Observed Live Baseline
- **DTCs / MIL**: `0` DTCs, MIL `OFF`
- **Battery Voltage**: `11.72 V` (engine off) / `14.65 V` (engine idling)
- **Idle RPM**: `~1153.5 rpm`
- **Calculated Engine Load (Idle)**: `20.0%`
- **Coolant Temp (Warm-up)**: `39 °C`
- **Intake Manifold Pressure (Idle)**: `33 kPa`
