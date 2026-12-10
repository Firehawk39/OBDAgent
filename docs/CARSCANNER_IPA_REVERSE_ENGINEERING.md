# Car Scanner IPA Reverse-Engineering Record

## Purpose

This document records the reverse engineering performed on the Car Scanner iOS IPAs supplied with this workspace and the parts reimplemented in `CarOBDiOS`.

It is an engineering reconstruction, not the original Car Scanner source code. The managed assemblies in the newer IPA contain metadata and resources, but their method bodies were reduced to tiny AOT stubs. The executable behavior is therefore reconstructed from:

- extracted IPA structure and `Info.plist` metadata;
- Ghidra/REA inspection of the arm64 Mach-O and AOT data;
- extracted profile, PID, DTC, service, and actuator databases;
- resource names and UI assets;
- observed protocol traffic and live MCP sessions;
- the current Swift implementation and its offline tests.

The labels below describe evidence strength:

| Label | Meaning |
| --- | --- |
| **Verified** | Directly present in an extracted file, database, plist, byte layout, or observed response. |
| **Reimplemented** | Implemented in `CarOBDiOS` from extracted data or protocol evidence. |
| **Observed** | Seen during a live Car Scanner/CarOBD session, mock session, or captured response. |
| **Inferred** | Strongly indicated by names, schemas, binary references, or behavior, but not recoverable as original source. |
| **Unknown** | The stripped AOT binary or unavailable runtime state prevents a byte-exact claim. |

## 1. Source Artifacts

### Newer MAUI IPA

The main artifact is the Car Scanner MAUI build represented by:

```text
car-scanner-elm-obd2-v2.2.53-IPAOMTK.COM.ipa
extracted/Payload/CarScannerMaui.iOS.app/
```

Verified bundle facts:

| Item | Value |
| --- | --- |
| Display name | `Car Scanner` |
| Bundle identifier | `ovz.Car-Scanner` |
| Version | `2.2.53` |
| Minimum iOS | `13.0` |
| Executable | `CarScannerMaui.iOS` |
| Architecture | arm64 |
| Device families | iPhone and iPad (`1`, `2`) |
| Main executable size | 98,294,944 bytes |
| Managed `CarScannerMaui.dll` | 35,503,104 bytes |
| Managed `CarScannerMaui.iOS.dll` | 121,856 bytes |
| MAUI AOT data | 2,121,120 bytes |
| iOS AOT data | 71,480 bytes |
| shared AOT instances | 4,154,664 bytes |

The complete IPA file in the workspace is 78,469,190 bytes. The extracted app bundle contains 194 PNG assets, 116 AOT data files, 115 managed DLLs, 5 dylibs, fonts, nibs, plists, and the arm64 executable.

Artifact fingerprints recorded during this pass:

| Artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| `car-scanner-elm-obd2-v2.2.53-IPAOMTK.COM.ipa` | 78,469,190 | `6C5ADC910283C50EC505B47849A33C22C165E536C01BF228915FBE775978E5DA` |
| `CarScanner.ipa` | 147,382,076 | `0396C1431F9245D3A69B7F083FED2D68E798D6AA01062BC7D2AC42783180FD2F` |

The hashes identify the exact local inputs used for this record; they are not claims about an official App Store build or about the provenance of the IPA files.

### Older Xamarin IPA

The older comparison artifact is:

```text
CarScanner.ipa
extracted_old/Payload/CarScannerXamarinForms.iOS.app/
```

Verified facts from its `Info.plist`:

- Car Scanner `1.95.0`;
- minimum iOS `10.0`;
- executable `CarScannerXamarinForms.iOS`;
- iPhone/iPad support;
- `external-accessory` and `bluetooth-central` background modes;
- `com.obdlink` external accessory protocol;
- Wi-Fi/local-network access and CSV/document integration.

The project log records 91 older plain-JSON `.csp` custom PID packs. The newer MAUI artifact stores a much larger, packed profile database.

## 2. IPA and Mach-O Schematic

The outer IPA is a ZIP container. The relevant hierarchy is:

```text
CarScanner*.ipa
└── Payload/
    └── CarScannerMaui.iOS.app/
        ├── Info.plist
        ├── CarScannerMaui.iOS          # native arm64 Mach-O
        ├── CarScannerMaui.dll          # managed metadata/resources
        ├── CarScannerMaui.iOS.dll      # managed iOS metadata
        ├── *.aotdata.arm64             # native AOT metadata/tables
        ├── *.json / packed resources
        ├── *.png / *.ttf / *.car
        ├── Frameworks/
        └── _CodeSignature/
```

The managed DLLs are not a normal source recovery target. Ghidra/REA inspection found that the IL method bodies are predominantly one-byte `ret` stubs. Type names, method names, resource strings, metadata, and references remain useful, while executable logic is in the native arm64 image and its AOT data. A method listing alone therefore does not reproduce the implementation.

“Byte-level” in this document means that a wire field, file field, frame byte, database key, or recovered binary fact is written with its exact observed representation. It does not mean that stripped native AOT code has been magically converted back into the original C#/Swift source. Where an internal algorithm was not directly recoverable, the evidence label is **Inferred** or **Unknown** rather than **Verified**.

The MAUI dependency set shows the original product architecture:

- `Plugin.BLE` and `Plugin.BLE.Abstractions` for Bluetooth LE;
- `SQLite-net` and SQLitePCL for local persistent data;
- `Newtonsoft.Json` for profile and record serialization;
- `Microsoft.Maui.*`, `SkiaSharp`, and `HarfBuzzSharp` for UI and drawing;
- `Syncfusion.Maui.Toolkit` for controls;
- `Microsoft.Maui.Maps` for maps;
- AdMob, billing, and analytics packages;
- BouncyCastle and standard .NET networking/security libraries.

The supplied newer IPA also contains injected packaging artifacts (`AnalyticsPlus.dylib`, `libsubstrate.dylib`, `sideloadFixerLol.dylib`, `SupportHide-Analytics.dylib`, and `SupportWelcome-Analytics.dylib`). They are not part of the CarOBD reimplementation.

## 3. App Capabilities Recovered from the IPA

The resource names expose the product's functional surface. These are the bells and whistles represented by the original UI and data stack.

### Connection and transport

- ELM327 Bluetooth LE adapters;
- MFi/external accessory adapters (`com.obdlink`, `com.vgatemall` in the newer plist);
- Wi-Fi TCP ELM327 adapters;
- adapter connection profiles and manual connection settings;
- background Bluetooth-central and external-accessory operation;
- adapter terminal and raw command screens;
- ELM327 adapter status, voltage, protocol, and timing configuration.

### Live data and dashboards

- four main dashboard entry assets (`main_dashboard1` through `main_dashboard4`);
- custom dashboards and dashboard mirroring;
- layouts from one large tile through dense grids (`dash_just1`, `dash_just2`, `dash_1_6`, `dash_4x6`, `dash_6x5`, `dash_8small`, `dash_custom`, and many variants);
- live sensor list and chart pages;
- custom sensor selection and dashboard editing;
- multiple units, colors, fonts, gauges, numeric tiles, and graph styles;
- race/performance views and timing-related assets;
- GPS and speed information.

### Diagnostics and tests

- DTC read, decoding, and clearing;
- freeze-frame values;
- emission/readiness and Mode 06 test results;
- ECU information and vehicle identity;
- terminal/raw OBD commands;
- coding/service pages;
- actuator tests;
- backup and restore pages;
- vehicle profile and custom coding pages.

### Records, reports, and integrations

- CSV and Car Scanner record files;
- BRC and CBZ document types;
- reports and data export;
- fuel tracking and consumption calculations;
- maps and GPS route information;
- vehicle/garage management;
- external route-planning integration assets (`setv3_abrp`);
- in-app purchase and premium feature surfaces.

The corresponding extracted asset families include `main_car`, `main_charts`, `main_coding`, `main_cpu2`, `main_dtc`, `main_exhaust`, `main_freezeframe`, `main_gas`, `main_list2`, `main_mode6`, `main_race`, `main_records`, `main_settings`, and `main_terminal`, plus settings assets for connection, profile, dashboard, fuel, interface, units, sensors, coding, backup, restore, reports, and vehicle options.

## 4. Runtime Schematic

The recovered operational model is:

```mermaid
flowchart LR
    UI[MAUI pages and dashboards] --> VM[session/profile state]
    VM --> Scheduler[poll and diagnostic scheduling]
    Scheduler --> Transport[BLE / MFi / Wi-Fi ELM transport]
    Transport --> ELM[ELM327 command and prompt parser]
    ELM --> CAN[11-bit CAN and ISO-TP assembler]
    CAN --> Decode[standard PID / custom PID / DTC decoder]
    Decode --> Snapshot[typed sensor snapshot]
    Snapshot --> UI
    Snapshot --> Charts[charts and calculated sensors]
    Snapshot --> Record[CSV / BRC / CBZ records]
    Snapshot --> Trip[GPS, fuel, and trip statistics]
    Database[vehicle profiles, PIDs, DTCs, routines] --> Decode
    Database --> UI
```

The important behavior is stateful. The adapter header, CAN receive filter, flow-control header, protocol, timing profile, vehicle profile, sensor list, unit settings, and dashboard layout all participate in a live session. Reproducing a PID list without reproducing this state machine does not reproduce Car Scanner behavior.

## 5. `Info.plist` Capability Map

The newer MAUI plist verifies the following platform behavior:

| Key or group | Meaning |
| --- | --- |
| `NSBluetoothAlwaysUsageDescription` / `NSBluetoothPeripheralUsageDescription` | BLE adapter discovery, connection, and background operation |
| `NSLocalNetworkUsageDescription` | Wi-Fi adapter access |
| `NSLocationWhenInUseUsageDescription`, `NSLocationAlwaysAndWhenInUseUsageDescription` | GPS speed, route, and Wi-Fi/network-related location behavior |
| `UIBackgroundModes` | `external-accessory`, `bluetooth-central` |
| `UISupportedExternalAccessoryProtocols` | `com.obdlink`, `com.vgatemall` |
| `UISupportsDocumentBrowser` / document types | BRC, CBZ, CSV, and text import/export |
| `UIDeviceFamily` | iPhone and iPad |
| `UIAppFonts` | LCD2, CursedTimer, OpenSans, and MAUI material fonts |
| `UIApplicationSceneManifest` | normal app scene plus CarPlay scene configuration |
| `NSAppTransportSecurity` | local networking and arbitrary-load exceptions |

These capabilities explain why the original app remains active during a drive, discovers external accessories, records GPS data, imports records, and presents a large number of vehicle/profile screens.

## 6. Extracted Profile Database

### Catalog and shards

`tools/extracted_db/profiles_cat.json` is a version-8 catalog with four shards and 189 brand entries. The four extracted profile shards contain 1,333 records total:

| File | Records | Bytes |
| --- | ---: | ---: |
| `profiles_db_0.json` | 333 | 13,928,683 |
| `profiles_db_1.json` | 334 | 13,908,133 |
| `profiles_db_2.json` | 333 | 13,912,205 |
| `profiles_db_3.json` | 333 | 13,888,429 |

The project intentionally removed these broad multi-brand resources from the shipping CarOBD target so it could stay focused on the Hyundai i20 BC3/BI3.

### Packed profile record

A profile shard record has this verified outer shape:

```json
{
  "a": ["008c650421504ec986aa1e67660517ba"],
  "p": "v8:[{...packed PID objects...}]",
  "pi": 15240000
}
```

The fields are:

| Field | Meaning |
| --- | --- |
| `a` | asset/profile lookup identifiers |
| `p` | versioned packed profile string; `v8:` precedes a JSON array |
| `pi` | profile identifier |

Inside `p`, the original short keys include `CMD`, `HDR`, `NM`, `SNM`, `UN`, `SBI`, `DL`, `MUL`, `DIV`, `OFS`, `SIG`, `BIT`, `RBS`, `RL`, `TP`, `FR`, `BCM`, `ACM`, and `TVV`. CarOBD expands the important fields into readable Swift `CustomPIDDefinition` properties.

## 7. Hyundai/Kia Extracted Databases

The extracted Hyundai/Kia data is broader than the small fixture files bundled in the current Swift target.

| Extracted file | Entries | Function |
| --- | ---: | --- |
| `Hyundai_Kia.db.json` | 435 | Hyundai/Kia DTC descriptions |
| `db.ru.json` | 1,073 | translated descriptions/labels |
| `kiabcm.db.json` | 18 | BCM coding/read-write definitions |
| `kiadashboardvariant.db.json` | 17 | cluster/dashboard variant data |
| `kiaservice.db.json` | 3 | service data |
| `kiasmartjunction.db.json` | 54 | smart junction definitions |
| `kiatpms.db.json` | 2 | TPMS definitions |
| `hyundaiparkingbrake.db.json` | 3 | parking-brake data |
| `kiaengine2124actuators.db.json` | 49 | engine actuator definitions |
| `kiaenginelowactuators.db.json` | 61 | low-level engine actuator definitions |

The current CarOBD resources are intentionally smaller CI fixtures: six generic DTC entries, four Hyundai/Kia DTC entries, one service-routine array, and one actuator array. This distinction matters when comparing feature counts: extracted-source counts are not the same as currently bundled counts.

## 8. Byte-Level ELM327 and CAN Format

### Command line format

The adapter-facing wire stream is ASCII. Every command is terminated by carriage return (`0x0D`); ELM327 replies end with the prompt character `>`.

```text
TX bytes:  30 31 30 43 0D       ASCII "010C\r"
RX bytes:  34 31 30 43 31 41 46 38 0D 3E
           ASCII "41 0C 1A F8\r>"
```

Common AT commands recovered from the session and protocol resources:

```text
ATZ       reset adapter
ATE0      echo off
ATL0      linefeeds off
ATS0      spaces off
ATH1      CAN headers on
ATAL      allow long messages
ATCAF1    automatic CAN formatting
ATAT1/2   adaptive timing
ATST32/19/0C  timeout values
ATSP6     ISO 15765-4 CAN, 11-bit, 500 kbps
ATSHxxxx  transmit CAN header
ATCRAxxxx receive filter
ATFCSHxxxx / ATFCSD300000 / ATFCSM1  ISO-TP flow control
```

### CAN header and response mapping

The Hyundai/Kia and generic OBD traffic uses 11-bit CAN identifiers:

| Request header | Typical response | ECU role |
| --- | --- | --- |
| `7DF` | `7E8`..`7EF` | broadcast OBD request |
| `7E0` | `7E8` | ECM |
| `7E1` | `7E9` | TCM/iMT or transmission |
| `7D1` | `7D9` | ABS/ESC |
| `7C6` | `7CE` | cluster/IPC |
| `7A0` | `7A8` | BCM/SJB/TPMS |
| `7D4` | commonly `7DC` | MDPS |
| `7B3` | commonly `7BB` | FATC |

### Standard OBD single-frame layout

With `ATH1`, an ELM line contains a CAN header followed by the PCI length byte and payload. The payload is padded to the CAN data width.

```text
7E8 04 41 0C 1A F8 AA AA AA
│   │  │  │  └──── data bytes for PID 0C
│   │  │  └────── PID echo
│   │  └───────── positive Mode 01 response (0x40 + 0x01 = 0x41)
│   └──────────── ISO-TP single-frame payload length = 4
└──────────────── CAN response header
```

The decoded RPM is:

```text
RPM = ((A * 256) + B) / 4
     = ((0x1A * 256) + 0xF8) / 4
     = 1726 rpm
```

### ISO-TP frame bytes

For an ISO-TP payload larger than seven data bytes:

| Frame | First nibble | Remaining PCI bits | Data layout |
| --- | --- | --- | --- |
| Single Frame | `0` | payload length | `0L data...` |
| First Frame | `1` | 12-bit total length | `1H LL data...` |
| Consecutive Frame | `2` | 4-bit sequence | `2S data...` |
| Flow Control | `3` | status, block size, separation time | `30 BS STmin` |

For an ELM targeted request, the original flow-control sequence is represented by:

```text
ATFCSH7E0
ATFCSD300000
ATFCSM1
```

The CarOBD `ISOTPAssembler` reassembles first and consecutive frames, validates sequence order, strips the PCI bytes, and returns the service/PID payload.

### Negative response bytes

UDS negative responses use:

```text
7F <requested service> <negative response code>
```

Examples observed in the vehicle work:

```text
7F 01 12   sub-function not supported
7F 22 31   request out of range
```

These responses are not valid sensor values. They must be retained as a request state/error, rather than silently presented as a stale numeric reading.

## 9. Standard OBD Service Schematics

### Mode 01 live data

Request format:

```text
01 <PID>
```

Positive response:

```text
41 <PID> <data bytes>
```

Important byte formulas recovered and reimplemented:

| PID | Bytes | Formula |
| --- | ---: | --- |
| `04` load | 1 | `A * 100 / 255` |
| `05` coolant | 1 | `A - 40` °C |
| `0B` MAP | 1 | `A` kPa |
| `0C` RPM | 2 | `((A << 8) + B) / 4` |
| `0D` speed | 1 | `A` km/h |
| `0E` timing | 1 | `A / 2 - 64` ° |
| `0F` IAT | 1 | `A - 40` °C |
| `10` MAF | 2 | `((A << 8) + B) / 100` g/s |
| `11` throttle | 1 | `A * 100 / 255` |
| `15` O2 voltage | 2 | `A / 200` V in the recovered registry |
| `1F` runtime | 2 | `(A << 8) + B` seconds |
| `21` distance with MIL | 2 | `(A << 8) + B` km |
| `23` fuel-rail gauge | 2 | `((A << 8) + B) * 10` kPa |
| `2F` fuel level | 1 | `A * 100 / 255` % |
| `31` distance since clear | 2 | `(A << 8) + B` km |
| `33` barometric pressure | 1 | `A` kPa |
| `42` module voltage | 2 | `((A << 8) + B) / 1000` V |
| `45`, `47`, `49`, `4A`, `4C` throttle/pedal | 1 | `A * 100 / 255` % |

### Mode 01 supported-PID bitmaps

Requests `0100`, `0120`, and `0140` return four data bytes. For a base PID `B`, bit `7` of the first byte represents `B+1`, bit `0` represents `B+8`, and so on:

```text
pid = base + byteIndex * 8 + bitIndex + 1
bit test = data[byteIndex] & (1 << (7 - bitIndex))
```

The verified ECM bitmap used in the vehicle notes is:

```text
0100 -> 41 00 BE 3E A8 13
0120 -> 41 20 A0 05 B0 11
0140 -> 41 40 FE D0 8C 00
```

`CarOBDCore/PIDRegistry.swift` contains 35 registered standard definitions. The live vehicle notes describe 39 ECM PIDs because the source profile also includes additional supported entries beyond the reduced registry.

### Mode 02 freeze frame

Request format:

```text
02 <PID> <frame number>
```

Positive response begins with `42`. The decoder strips the service/PID/frame echo before applying the same PID formulas.

### Mode 03 DTCs

Request:

```text
03
```

Positive response begins with `43`, followed by two bytes per DTC. The high two bits encode the DTC family; the remaining nibbles form the code. CarOBD maps decoded codes through generic and Hyundai/Kia dictionaries.

### Mode 06 monitoring tests

Requests include `0601`, `0602`, `0621`, `0631`, and `0641`. Positive response begins with `46`. Recovered record layout:

```text
MID TID UaSid VALUE_H VALUE_L MIN_H MIN_L MAX_H MAX_L
```

The implementation reads nine-byte records and marks a test passed when `min <= value <= max`.

### Mode 09 vehicle information

Requests:

```text
0902  VIN
0904  calibration ID
0906  calibration verification number
090A  ECU name
```

Positive response begins with `49`, followed by the information PID, item count, and ASCII chunks. The original app treats the chunks as an ordered string result.

## 10. Hyundai/Kia UDS Schematics

### ReadDataByIdentifier (`0x22`)

Request:

```text
22 <DID high> <DID low>
```

Positive response:

```text
62 <DID high> <DID low> <payload bytes>
```

The custom PID definition identifies how to read the payload after the three-byte `62 DID_H DID_L` echo is removed. Example:

```text
Request:  22 E0 01
Response: 62 E0 01 [payload...]
Decode:   apply SBI/DL/RBS/SIG/MUL/DIV/OFS to payload
```

### ReadDTCInformation (`0x19`)

The recovered multi-ECU DTC probe uses:

```text
19 02 09
```

Positive response begins with `59 02`. CarOBD sends it to each configured ECU header and decodes the returned status and DTC bytes.

### Diagnostic sessions, security, routines, and actuators

The extracted service databases show the following control sequence families:

```text
10 03       extended diagnostic session
27 01       security seed request
27 02 ...   key send
31 ...      routine control
2F ...      input/output control / actuator
2E ...      write data by identifier
```

The extracted Hyundai/Kia routines include seed-key families such as the four-byte `KiaUMCRDI27` LFSR and eight-byte `KiaBCM27` generator. The CarOBD implementation has a `HyundaiKiaServiceEngine` and `CodingBackupStore`, but its safety guard permanently blocks firmware/memory/reset operations and requires stationary/voltage interlocks for allowed control operations.

The original database also carries per-routine metadata such as request/response headers, request DID, response DID, read/write service, byte offsets, lengths, multipliers, signedness, pre-read, pre-write, and post-write commands. These fields are the control equivalent of the custom PID schema.

## 11. Custom PID Byte Decoder

The Car Scanner profile schema supports two layers: a byte decoder and a formula decoder.

### Byte-set mode

For a stripped payload `P`:

```text
start       = SBI or 0
length      = DL or 1, capped at 4
raw         = big-endian integer P[start .. start+length)
             or little-endian when RBS is true
signed      = signed integer when SIG is true
value       = raw * MUL / DIV + OFS
```

The signed widths are one, two, three, and four bytes. Three-byte and four-byte sign extension is performed from bit 23 or bit 31 respectively.

`RL` is a minimum payload length guard. `BIT` selects a bit-value mode where the selected bit is returned as `0` or `1`. `TP` identifies the original decoder mode, but a non-empty `Formula` takes precedence in the CarOBD loader.

### Formula mode

The recovered evaluator accepts 182 byte variables:

```text
A..Z   -> byte indexes 0..25
AA..FZ -> byte indexes 26..181
```

Supported operators include arithmetic, comparison, logical and bitwise operators, shifts, and exponentiation. Supported functions include:

```text
if(condition, trueValue, falseValue)
And(a,b) Or(a,b) Xor(a,b)
Shr(a,b) Shl(a,b)
GetBit(value, oneBasedBit)
Signed(byte) ShortSigned(hi,lo)
Int16(hi,lo) Int24(a,b,c) Int32(a,b,c,d)
Float32(a,b,c,d)
```

Example recovered profile formula:

```text
if(A=7;-1;A)
```

This maps a transmission sentinel value of `7` to `-1` while retaining other gear values.

### Unit enumeration

The profile database uses numeric unit codes. The reimplemented mapping covers all 112 codes (`0...111`), including speed, pressure, voltage, temperatures, fuel rates, distance, consumption, force, power, electrical units, and imperial variants. Key codes include:

| Code | Unit | Code | Unit |
| ---: | --- | ---: | --- |
| 1 | km/h | 2 | mph |
| 3 | km | 5 | kPa |
| 6 | rpm | 8 | g/s |
| 10 | V | 12 | L/h |
| 14 | % | 15 | °C |
| 16 | °F | 22 | L/100km |
| 23 | MPG | 47 | psi |
| 48 | bar | 50 | km/L |
| 69 | hPa | 74 | MPa |
| 99 | MPGe | 109 | mg/km |
| 110 | mg/s | 111 | g/h |

## 12. Dashboard and Data Model

The original app is more than a list of decoded numbers. A sensor has at least:

```text
profile identity
ECU/request header
command or PID
response bytes
decode definition
unit and formatting
support/availability state
timestamp and freshness
dashboard placement
recording name
vehicle/profile scope
```

The recovered dashboard assets show predefined grid templates and a custom layout. A faithful implementation must keep the sensor identity separate from the current numeric value so that a failed read can be displayed as unavailable/stale rather than silently reusing an old value.

Calculated sensors recovered in the CarOBD parity work include:

- calculated boost from MAP minus barometric pressure;
- RPM x1000;
- MAF or speed-density instant fuel rate;
- instant km/L and fuel economizer;
- fuel-derived instant power;
- acceleration in g;
- average speed;
- Trip, rolling 10-second, Today, Week, and Total fuel/distance buckets;
- fuel cost and used fuel totals.

## 13. Record and File Behavior

The newer plist declares these document types:

| Extension/type | Meaning |
| --- | --- |
| `.brc` / `com.ovz.carscanner.brc` | Car Scanner data record |
| `.cbz` / `com.ovz.carscanner.cbz` | Car Scanner compressed/profile data |
| `.csv` / `com.ovz.carscanner.csv` | CSV telemetry record |

The CarOBD reimplementation supports CSV and GPX output plus dashboard JSON import. Its `TelemetryRecorder` stores timestamped sensor snapshots and route points. The parity codec uses Car Scanner-style headers of the form:

```text
Timestamp,Sensor Name (unit),Sensor Name 2 (unit),...
```

## 14. What CarOBD Reimplemented

| Original surface | CarOBD implementation |
| --- | --- |
| ELM327 command transport | `OBDTransport`, `BLETransport`, `WiFiTransport`, `MockTransport` |
| AT initialization and timing | `ELM327Session.initialize`, `applySpeedProfile` |
| CAN/ISO-TP framing | `ISOTPAssembler`, `ELM327Session` |
| Standard PID registry | `PIDRegistry.swift` |
| Custom PID schema | `CustomPIDLoader.swift`, `FormulaEvaluator.swift` |
| DTC lookup | `DTCDecoder.swift` and bundled JSON fixtures |
| Hyundai/Kia service routines | `HyundaiKiaServiceEngine.swift` |
| Actuator definitions | `VehicleCatalogLoader.swift` and bundled JSON fixtures |
| Safety gates | `OBDSafetyGuard.swift`, coding backups |
| Calculated sensors | `TelemetryAndTripEngine.swift`, `TelemetryParityEngine.swift` |
| CSV/dashboard import | `TelemetryParityEngine.swift` |
| GPS/trip logbook | `GPSRouteManager.swift`, `TripLogbookStore.swift` |
| Dashboard UI | `ContentView.swift`, `DashboardView.swift`, `DashboardCanvasAndThemes.swift` |
| MCP/remote inspection | `MCPHttpServer.swift`, `tools/carobd-mcp/server.js` |

The current target intentionally narrows the multi-brand database to Hyundai i20 BC3/BI3 resources. It also omits MFi Classic Bluetooth implementation and the original app's commercial services, ads, billing, and proprietary UI framework.

## 15. Verified CarOBD Demo Behavior

The active CarOBD Demo Mode uses `MockTransport(dynamicSimulation: true)`. The observed mock session verified:

- ELM initialization returns `ELM327 v1.5`;
- auto-discovery runs VIN, standard PID scan, and ECU probes;
- the mock reports seven ECUs online;
- the dashboard runs tiered standard/custom polling;
- RPM, speed, MAP, throttle, boost, and fuel rate vary over time;
- custom PID groups decode from realistic multi-byte mock payloads;
- calculated sensors and trip/fuel buckets update from the same polling cycle.

Demo Mode is useful for UI and decoder verification, but it does not prove real BLE timing, packet loss, negative responses, or ECU availability. Its VIN and all-ECU response set are synthetic.

## 16. Known Limits of Byte-Exact Recovery

The following cannot be claimed as byte-exact original implementation details from the supplied IPA:

1. the complete original polling scheduler and its internal priority rules;
2. exact retry/backoff logic for every adapter and ECU;
3. proprietary dashboard state transitions and animation decisions;
4. all native AOT method bodies without a complete symbolized disassembly and runtime traces;
5. private cloud, billing, analytics, and premium-feature behavior;
6. the original database compression/decompression implementation beyond the recovered `v8:` profile records;
7. the complete meaning of opaque fields such as profile `~`, catalog `a`, and some database flags;
8. behavior that only occurs with a real adapter, moving vehicle, or inaccessible ECU.

These limits are why this report documents exact bytes, schemas, and observed behavior separately from inferred internals.

## 17. Byte-Level Quick Reference

```text
ASCII command:       "010C" + 0D
OBD positive:        41 + PID + DATA
UDS positive:        62 + DID_H + DID_L + DATA
UDS negative:        7F + REQUESTED_SID + NRC
ISO-TP SF:           0L + DATA...
ISO-TP FF:           1H LL + DATA...
ISO-TP CF:           2S + DATA...
ISO-TP FC:           30 BS STmin
Mode 01 RPM:         ((A << 8) | B) / 4
Mode 01 coolant:     A - 40
Mode 01 speed:       A
Custom PID value:    raw * MUL / DIV + OFS
Custom formula byte: A..Z, AA..FZ
```

## 18. References in This Workspace

- [Project resume and reverse-engineering notes](../common.md)
- [Architecture report](ARCHITECTURE.md)
- [ELM327/ISO-TP protocol specification](OBD_PROTOCOL_SPEC.md)
- [Vehicle and ECU profile](VEHICLE_AND_OBD_PROFILE.md)
- [Engineering log](ENGINEERING_LOG.md)
- Extracted MAUI bundle: `../extracted/Payload/CarScannerMaui.iOS.app/`
- Extracted Xamarin bundle: `../extracted_old/Payload/CarScannerXamarinForms.iOS.app/`
- Extracted profile databases: `../tools/extracted_db/`
- Swift protocol implementation: `../CarOBDiOS/Sources/CarOBDCore/`

This document should be updated when a new binary, resource extraction, live protocol capture, or verified Car Scanner behavior is added.

## 19. Exhaustive AOT Method Recovery Pass

The supplied MAUI and Xamarin bundles were processed with the open-source `XamarinDumper` AOT metadata analyzer (source revision `4cceae9859f893be701016522c209ab01dcec486`). This is the first pass that joins the managed method metadata to the native ARM64 implementation addresses instead of treating the tiny managed method bodies as the whole implementation.

### Newer MAUI bundle

The analyzer detected Mono AOT version `187`, found 116 AOT modules, and produced:

| Measurement | Result |
| --- | ---: |
| Assemblies | 115 |
| Types | 16,219 |
| Managed methods | 163,201 |
| Methods with native AOT addresses | 154,617 |
| `CarScannerMaui` types | 1,459 |
| `CarScannerMaui` methods | 22,288 |
| `CarScannerMaui` methods with native addresses | 21,746 |

The method map exposes application areas that were previously only inferred from resources, including `CarScannerMaui.OBD2.PIDS`, calculated PID families, `ProfilesV2`, `PIDScanner`, `ViewModels`, connection/settings pages, coding/service databases, CarPlay dashboard models, record models, fuel-consumption engines, chart models, and live-data pages.

Generated outputs:

```text
artifacts/ipa_audit/CarScannerMaui_AOT_method_map.json
artifacts/ipa_audit/CarScannerMaui_dump.cs
artifacts/ipa_audit/CarScannerMaui_ghidra_annotate.py
artifacts/ipa_audit/CarScannerMaui_ida_annotate.py
```

### Older Xamarin bundle

The analyzer detected Mono AOT version `172`, found 96 AOT modules, and produced:

| Measurement | Result |
| --- | ---: |
| Assemblies | 92 |
| Types | 9,824 |
| Managed methods | 98,841 |
| Methods with native AOT addresses | 93,868 |

Generated outputs:

```text
artifacts/ipa_audit/CarScannerXamarin_AOT_method_map.json
artifacts/ipa_audit/CarScannerXamarin_dump.cs
artifacts/ipa_audit/CarScannerXamarin_ghidra_annotate.py
artifacts/ipa_audit/CarScannerXamarin_ida_annotate.py
```

### Interpretation and remaining work

The JSON maps are exact joins between .NET metadata method indexes and native ARM64 addresses as recovered from the AOT tables. The `dump.cs` files recover type/member signatures and addresses; they are not the original C# method bodies. The generated Ghidra/IDA scripts allow the native functions to be labeled before decompilation.

The analyzer emitted a small number of `invalid compressed int` warnings while parsing metadata, but completed both bundles and wrote all requested outputs. Those warnings are retained as a review item; they do not invalidate the native-address counts above. The next static-analysis step is to import the main executable into Ghidra or IDA, run the generated annotation script, and decompile the application-owned functions first. Runtime tracing with an authorized test device and real adapter is still required for paths that are data- or environment-dependent.

## 20. Native ARM64 Decompiler Pass

The native `ReIPA v0.1.0` Windows release was also run against the decrypted MAUI executable. Its verification reported `cryptid = 0` (not FairPlay-encrypted), so the local binary is suitable for static disassembly. The native inventory reported:

| Mach-O fact | Result |
| --- | ---: |
| Architecture | arm64 |
| UUID | `D4867478BDE83E3EB3153102008D45BA` |
| Segments | 5 |
| Symbols | 1,749 |
| Strings | 13,952 |
| Function starts | 402,288 |
| `__TEXT` VM size | `0x5788000` |

Generated native-analysis outputs:

```text
artifacts/ipa_audit/CarScannerMaui_native_classdump.txt
artifacts/ipa_audit/CarScannerMaui_native_strings.txt
artifacts/ipa_audit/OBDReaderProfileV2_Apply.pseudo.txt
artifacts/ipa_audit/ProfilePidsV8Codec_Compact.pseudo.txt
artifacts/ipa_audit/ProfilePidsV8Codec_Expand.pseudo.txt
artifacts/ipa_audit/SettingsConnectionOptimizations_ForceMode22Learning.pseudo.txt
artifacts/ipa_audit/CarPlayOBDHelper_StartConnectionLight.pseudo.txt
```

The targeted pseudocode confirms that AOT method addresses are executable native functions rather than empty managed stubs. For example, `OBDReaderProfileV2.Apply` contains a 130-block/244-instruction native routine, and `ProfilePidsV8Codec.Compact` contains a large control-flow routine used by the packed profile codec. The generated pseudocode is compiler-level ARM64 reconstruction, not original C# source.

The bundled ReIPA CLI supports address-targeted `disasm`/`decompile` commands. Its release binary did not expose the whole-project export option described by the repository README. Ghidra 12.2 was installed and reached the Mach-O loader, but this sideloaded binary contains a malformed `LC_DYLD_INFO_ONLY` rebase command and Objective-C type encodings that Ghidra rejects; the headless annotated project therefore was not accepted as a completed decompilation artifact. The deterministic ARM64 inventory below is the reliable exhaustive output for this host.

## 21. Complete ARM64 Instruction Inventory

To make the byte-level record exhaustive even where Ghidra's Objective-C analyzer rejects malformed metadata, `tools/ipa_audit/disassemble_macho_arm64.py` walks the Mach-O `__TEXT,__text` section, decodes every 4-byte ARM64 instruction slot with Capstone, and joins matching addresses to the XamarinDumper method map.

Verified output:

| Measurement | Result |
| --- | ---: |
| `__text` bytes covered | 85,387,180 |
| Function ranges | 401,827 |
| Instruction slots emitted | 21,342,699 |
| Managed method labels matched | 2,711 |

The compressed inventory contains one row per instruction slot with:

```text
address, function_start, managed_label, raw_bytes, mnemonic, operands
```

Output:

```text
artifacts/ipa_audit/CarScannerMaui_arm64_disassembly.tsv.gz
artifacts/ipa_audit/CarScannerMaui_arm64_disassembly.tsv.summary.json
tools/ipa_audit/disassemble_macho_arm64.py
```

This is the literal native byte/instruction inventory. A decompiler can recover control-flow pseudocode from those instructions, but compiler optimization, inlining, generic sharing, missing symbols, and unavailable framework binaries prevent a guaranteed reconstruction of the original C# source text.
