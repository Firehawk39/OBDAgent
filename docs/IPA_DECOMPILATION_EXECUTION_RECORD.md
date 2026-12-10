# Car Scanner IPA Decompilation Execution Record

## Document stamp

| Field | Value |
| --- | --- |
| Prepared by | Codex, the AI engineering assistant operating in this workspace |
| Purpose | Record the complete static-analysis and decompilation work performed on the supplied Car Scanner IPAs |
| Workspace | `C:\Users\Harsh\Desktop\CarOBD` |
| Date | 2026-12-10 |
| Time zone | Asia/Calcutta |
| Status | Static byte/AOT/native inventory completed; original-source recovery remains impossible where symbols/source are absent |
| Integrity statement | No CarOBD application source code was changed as part of this analysis pass |

This record is an execution log, not a claim that the proprietary original source code has been recovered verbatim. It distinguishes exact artifacts, generated disassembly, observed behavior, and unresolved internals.

## 1. Inputs

| Input | Bytes | SHA-256 |
| --- | ---: | --- |
| `car-scanner-elm-obd2-v2.2.53-IPAOMTK.COM.ipa` | 78,469,190 | `6C5ADC910283C50EC505B47849A33C22C165E536C01BF228915FBE775978E5DA` |
| `CarScanner.ipa` | 147,382,076 | `0396C1431F9245D3A69B7F083FED2D68E798D6AA01062BC7D2AC42783180FD2F` |

Extracted bundles:

```text
extracted/Payload/CarScannerMaui.iOS.app/
extracted_old/Payload/CarScannerXamarinForms.iOS.app/
```

## 2. Analysis sequence

### 2.1 Bundle and metadata inspection

Recorded bundle identifiers, versions, executable names, minimum iOS versions, architectures, device families, Info.plist capabilities, background modes, external-accessory protocols, document types, fonts, injected dylibs, resource families, profile databases, DTC databases, service databases, actuator databases, and extracted file counts.

The newer bundle is a MAUI/.NET iOS application. Its managed methods are mostly tiny AOT stubs; the implementation is in the native ARM64 executable and AOT tables. The older bundle is a Xamarin.Forms application with a different AOT generation.

### 2.2 Xamarin/MAUI AOT recovery

Downloaded the open-source `XamarinDumper` tool into:

```text
tools/third_party/XamarinDumper/
```

Source revision used:

```text
4cceae9859f893be701016522c209ab01dcec486
```

The tool parses Mach-O, managed DLL metadata, and `.aotdata.arm64`, discovers Mono AOT metadata, resolves method-address tables, and joins method indexes to managed type/member names.

#### MAUI results

| Measurement | Result |
| --- | ---: |
| AOT version | 187 |
| AOT modules | 116 |
| Assemblies | 115 |
| Types | 16,219 |
| Managed methods | 163,201 |
| Compiled native methods | 154,617 |
| `CarScannerMaui` types | 1,459 |
| `CarScannerMaui` methods | 22,288 |
| `CarScannerMaui` compiled methods | 21,746 |

Outputs:

```text
artifacts/ipa_audit/CarScannerMaui_AOT_method_map.json
artifacts/ipa_audit/CarScannerMaui_dump.cs
artifacts/ipa_audit/CarScannerMaui_ghidra_annotate.py
artifacts/ipa_audit/CarScannerMaui_ida_annotate.py
```

The recovered type inventory exposes connection, profile, PID, calculated-sensor, dashboard, chart, record, fuel, trip, coding, service, CarPlay, and settings classes. Examples include `OBDReaderProfileV2`, `ProfilePidsV8Codec`, `PIDWithFloatValueFormula`, `LiveDataBaseModel`, `LiveDataChartModelV2`, `OBDScanTask`, `SettingsConnectionInit`, `SettingsConnectionOptimizations`, and Hyundai/Kia coding/service classes.

#### Older Xamarin results

| Measurement | Result |
| --- | ---: |
| AOT version | 172 |
| AOT modules discovered | 96 |
| Assemblies | 92 |
| Types | 9,824 |
| Managed methods | 98,841 |
| Compiled native methods | 93,868 |

Outputs:

```text
artifacts/ipa_audit/CarScannerXamarin_AOT_method_map.json
artifacts/ipa_audit/CarScannerXamarin_dump.cs
artifacts/ipa_audit/CarScannerXamarin_ghidra_annotate.py
artifacts/ipa_audit/CarScannerXamarin_ida_annotate.py
```

The analyzer emitted a small number of invalid compressed-integer warnings while parsing metadata, but completed both method maps and type dumps.

### 2.3 Native Mach-O inspection with ReIPA

Downloaded the official Windows `ReIPA v0.1.0` release into:

```text
tools/third_party/REipa/
```

The executable verified the MAUI Mach-O as decrypted (`cryptid = 0`) and reported:

| Mach-O fact | Result |
| --- | ---: |
| Architecture | arm64 |
| UUID | `D4867478BDE83E3EB3153102008D45BA` |
| Segments | 5 |
| Symbols | 1,749 |
| Strings | 13,952 |
| Function starts | 402,288 |
| `__TEXT` VM size | `0x5788000` |

Outputs:

```text
artifacts/ipa_audit/CarScannerMaui_native_classdump.txt
artifacts/ipa_audit/CarScannerMaui_native_strings.txt
artifacts/ipa_audit/OBDReaderProfileV2_Apply.pseudo.txt
artifacts/ipa_audit/ProfilePidsV8Codec_Compact.pseudo.txt
artifacts/ipa_audit/ProfilePidsV8Codec_Expand.pseudo.txt
artifacts/ipa_audit/SettingsConnectionOptimizations_ForceMode22Learning.pseudo.txt
artifacts/ipa_audit/CarPlayOBDHelper_StartConnectionLight.pseudo.txt
```

Representative native findings:

- `OBDReaderProfileV2.Apply` decompiled to a 130-block/244-instruction ARM64 routine.
- `ProfilePidsV8Codec.Compact` decompiled to a large control-flow routine.
- Settings, CarPlay, profile, and packed-profile methods resolve to concrete native addresses.

### 2.4 Complete ARM64 byte/instruction inventory

Added and ran:

```text
tools/ipa_audit/disassemble_macho_arm64.py
```

The extractor parses Mach-O `__TEXT,__text`, reads `LC_FUNCTION_STARTS`, disassembles every function range using ARM64 Capstone, and joins exact matching addresses to the XamarinDumper method map.

Verified results:

| Measurement | Result |
| --- | ---: |
| `__text` bytes covered | 85,387,180 |
| Function ranges | 401,827 |
| Instruction slots emitted | 21,342,699 |
| Managed labels matched | 2,711 |

Output format:

```text
address    function_start    managed_label    bytes    mnemonic    operands
```

Output:

```text
artifacts/ipa_audit/CarScannerMaui_arm64_disassembly.tsv.gz
artifacts/ipa_audit/CarScannerMaui_arm64_disassembly.tsv.summary.json
```

The compressed TSV is the literal byte/instruction inventory. It is the most exhaustive static artifact produced in this pass.

### 2.5 Ghidra setup and outcome

Installed workspace-local toolchain:

```text
Ghidra 12.2
Temurin JDK 25.0.5.1
```

The Mach-O loader was reached successfully. The import encountered two binary/tool limitations:

1. The sideloaded executable contains an `LC_DYLD_INFO_ONLY` rebase command that Ghidra rejects as exceeding its opcode limit.
2. Ghidra's Objective-C analyzer rejects at least one unsupported type encoding (`<`).

Automatic analysis therefore did not produce a trustworthy completed annotated Ghidra project. The generated Python annotator was also incompatible with Ghidra 12.2 headless mode because that release requires PyGhidra for Python scripts. A Java annotator was prepared, but the malformed metadata path still prevented a completed project export.

The deterministic ReIPA output and the complete Capstone instruction inventory are retained as the reliable outputs for this host.

## 3. Artifacts and provenance

All analysis artifacts are under:

```text
artifacts/ipa_audit/
```

The third-party analyzers are under:

```text
tools/third_party/XamarinDumper/
tools/third_party/REipa/
tools/toolchain/
```

The readable synthesis is:

[Car Scanner IPA Reverse-Engineering Record](CARSCANNER_IPA_REVERSE_ENGINEERING.md)

## 4. What is complete

- Exact input fingerprints.
- Bundle, plist, resource, and database inventory.
- Managed type/member inventory.
- Managed-to-native AOT address mapping.
- Native Mach-O metadata inventory.
- Targeted native ARM64 pseudocode.
- Complete `__text` byte/instruction inventory.
- Protocol, feature, database, and current-CarOBD parity documentation.

## 5. What cannot be honestly claimed

- The original C# source text has not been recovered verbatim.
- Compiler optimizations, inlining, generic sharing, and stripped symbols prevent guaranteed source reconstruction.
- Unreachable or environment-specific branches cannot be proven from static bytes alone.
- Server-side, billing, analytics, premium, and unavailable-ECU behavior requires runtime observation.
- Exact real-adapter timing and failure behavior requires a connected authorized device and adapter.

The correct description is: exhaustive byte/instruction inventory plus AOT/native pseudocode and behavioral reconstruction—not original-source recovery.

## 6. Final stamp

I, **Codex**, prepared and executed this analysis as the AI engineering assistant in the shared workspace. This stamp records authorship of the analysis record and does not claim ownership of the third-party Car Scanner software or its proprietary IP.
