import XCTest
@testable import CarOBDCore

final class CarOBDCoreTests: XCTestCase {
    func testRPMAndDTCDecodingWithDescriptions() async throws {
        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()

        let rpmBytes = try await session.queryHexBytes("010C", expectedHeaderByte: 0x41)
        let rpmPID = PIDRegistry.standardPIDs.first { $0.id == 0x0C }!
        let rpm = rpmPID.decode(Array(rpmBytes.dropFirst(2)))
        XCTAssertEqual(rpm ?? 0, 1726.0, accuracy: 0.1)

        let dtcBytes = try await session.queryHexBytes("03", expectedHeaderByte: 0x43)
        let dtcs = DTCDecoder.decode(bytes: Array(dtcBytes.dropFirst(2)))
        XCTAssertEqual(dtcs.map(\.code), ["P0133"])
        XCTAssertFalse(dtcs.first?.description.isEmpty ?? true)
    }

    func testFormulaEvaluator() {
        let val = FormulaEvaluator.evaluate("((A*256)+B)*1/80", bytes: [0x01, 0x90])
        XCTAssertEqual(val ?? 0, 5.0, accuracy: 0.001)
    }

    func testCustomPIDPacksLoad() {
        let packs = CustomPIDLoader.availablePacks()
        XCTAssertEqual(packs, ["Hyundai_i20_1.0_Turbo_BI3"], "Exactly one BI3 pack expected")
        XCTAssertTrue(DTCDecoder.description(for: "P1111").contains("Fuel Pump"))
    }

    func testUnsupportedPIDsArePurged() {
        // These Mode 01 PIDs are not supported by the i20 BI3 ECM or cannot be
        // read through the ELM327 adapter, so they must not be registered.
        let purged: [UInt8] = [0x10, 0x24, 0x2C, 0x2F, 0x5B, 0x5C, 0x5D, 0x5E, 0x61, 0x62, 0x63]
        for id in purged {
            XCTAssertNil(PIDRegistry.standardPIDs.first { $0.id == id },
                         "PID \(String(format: "%02X", id)) should stay purged")
        }
    }

    func testOptionalThrottlePIDsRegisteredButDisplayedThrottleUsesAcceleratorPedal() {
        let optionalThrottlePIDs: [UInt8] = [0x11, 0x45, 0x47, 0x4C]
        for id in optionalThrottlePIDs {
            XCTAssertNotNil(PIDRegistry.standardPIDs.first { $0.id == id },
                            "PID \(String(format: "%02X", id)) registered for optional full reading")
        }
        XCTAssertNotNil(PIDRegistry.standardPIDs.first { $0.id == 0x49 },
                        "Accelerator Pedal Pos D (0x49) replaces displayed Throttle")
    }

    func testMCPRouterToolsAndSafetyGuard() async throws {
        final class FakeDelegate: MCPToolDelegate {
            func mcpSnapshot() async -> MCPSnapshot {
                MCPSnapshot(
                    isConnected: true,
                    statusText: "Connected",
                    adapterInfo: "ELM327 v1.5",
                    vin: "MALBM51BLKM000001",
                    selectedPack: "Hyundai_i20_1.0_Turbo_BI3",
                    liveValues: ["Engine RPM": 1726.0],
                    dtcs: []
                )
            }
            func mcpReadDTCs() async -> [DiagnosticTroubleCode] {
                [DiagnosticTroubleCode(code: "P0133", description: "O2 Sensor")]
            }
            func mcpQueryOBD(_ command: String) async throws -> String { "41 0C 1A F8" }
        }

        let delegate = FakeDelegate()
        let router = MCPRouter(delegate: delegate)

        let listReq = Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}".utf8)
        let listResp = await router.handleJSONRPC(listReq)
        let listStr = String(data: listResp, encoding: .utf8) ?? ""
        XCTAssertTrue(listStr.contains("carobd_get_live_pids"))

        let blockedReq = Data("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"carobd_query_obd\",\"arguments\":{\"command\":\"04\"}}}".utf8)
        let blockedResp = await router.handleJSONRPC(blockedReq)
        let blockedStr = String(data: blockedResp, encoding: .utf8) ?? ""
        XCTAssertTrue(blockedStr.contains("Blocked"))
    }

    func testAll112UnitsMapping() {
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 0), "")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 1), "km/h")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 3), "km")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 5), "kPa")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 6), "rpm")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 10), "V")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 14), "%")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 15), "°C")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 16), "°F")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 24), "L")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 44), "ms")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 69), "hPa")
        XCTAssertEqual(CustomPIDDefinition.unitLabel(for: 111), "g/h")
    }

    func testByteSliceSignedAndReversedDecoding() {
        // 1-byte unsigned: SBI=4, MUL=17.37, DIV=255
        let battPid = CustomPIDDefinition(header: "7E0", name: "Battery", command: "22E001", sbi: 4, dl: 1, mul: 17.37, div: 255, tp: 1)
        var bytes = [UInt8](repeating: 0, count: 55)
        bytes[4] = 207
        XCTAssertEqual(battPid.decode(bytes) ?? 0, 14.10035, accuracy: 0.01)

        // 2-byte little-endian signed (RBS=1, SIG=1): -50 -> 0xFFCE -> LE [0xCE, 0xFF]
        let leSignedPid = CustomPIDDefinition(header: "7E0", name: "Signed LE", command: "22E001", sbi: 10, dl: 2, sig: true, rbs: true, tp: 1)
        bytes[10] = 0xCE; bytes[11] = 0xFF
        XCTAssertEqual(leSignedPid.decode(bytes), -50.0)

        // 4-byte big-endian unsigned: 18450000 * 10 / 10000 = 18450.0 km (0x01198650)
        let odoPid = CustomPIDDefinition(header: "7E0", name: "Odometer", command: "22E009", sbi: 49, dl: 4, mul: 10, div: 10000, rbs: false, tp: 1)
        bytes[49] = 0x01; bytes[50] = 0x19; bytes[51] = 0x86; bytes[52] = 0x50
        XCTAssertEqual(odoPid.decode(bytes) ?? 0, 18450.0, accuracy: 0.1)

        // RL minimum payload length guard
        let fuelPid = CustomPIDDefinition(header: "7C6", name: "Fuel", command: "22B002", sbi: 4, dl: 1, div: 2, rl: 19, tp: 1)
        XCTAssertNil(fuelPid.decode([UInt8](repeating: 10, count: 10)))
    }

    func testExtendedFormulaFunctions() {
        var dctBytes = [UInt8](repeating: 0, count: 26)
        dctBytes[23] = 14 // Reverse (-1)
        let currentGearFormula = "if(X=14;-1;if(X=16;0;if(X>8;0;And(X;15))))"
        XCTAssertEqual(FormulaEvaluator.evaluate(currentGearFormula, bytes: dctBytes), -1.0)
        dctBytes[23] = 16 // Park/Neutral (0)
        XCTAssertEqual(FormulaEvaluator.evaluate(currentGearFormula, bytes: dctBytes), 0.0)
        dctBytes[23] = 5 // Gear 5 -> 5
        XCTAssertEqual(FormulaEvaluator.evaluate(currentGearFormula, bytes: dctBytes), 5.0)

        XCTAssertEqual(FormulaEvaluator.evaluate("ShortSigned(A,B)", bytes: [0xFF, 0xCE]), -50.0)
        XCTAssertEqual(FormulaEvaluator.evaluate("GetBit(A,5)", bytes: [0x10]), 1.0)
        XCTAssertEqual(FormulaEvaluator.byteIndex(for: "U"), 20)
        XCTAssertEqual(FormulaEvaluator.byteIndex(for: "AA"), 26)
        XCTAssertEqual(FormulaEvaluator.byteIndex(for: "FZ"), 181)
    }

    func testISOTPMultiFrameATH1Assembly() {
        let raw = """
        7E9 10 1A 62 01 A4 00 00 00
        7E9 21 00 00 00 43 30 30 D4
        7E9 22 06 00 00 00 00 30 00
        7E9 23 33 04 00 03 04 00 AA
        """
        let frames = ISOTPAssembler.assembleCANFrames(raw, requestHeader: "7E1")
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].header, "7E9")
        XCTAssertEqual(frames[0].payload.count, 26)
        let stripped = ISOTPAssembler.stripEcho(from: frames[0].payload, command: "2201A4")
        XCTAssertEqual(stripped.count, 23)

        XCTAssertEqual(CAN11bitHelper.expectedResponseHeaders(forRequestHeader: "7C6"), ["7CE"])
        XCTAssertEqual(CAN11bitHelper.expectedResponseHeaders(forRequestHeader: "7E1"), ["7E9"])
    }

    func testHyundaii20BI3FullPackAndMockSession() async throws {
        let pids = CustomPIDLoader.loadPack(named: "Hyundai_i20_1.0_Turbo_BI3")
        XCTAssertGreaterThanOrEqual(pids.count, 4)

        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()

        let values = await session.queryCustomPIDs(pids)
        XCTAssertEqual(values.count, pids.count)

        let batt = pids.first { $0.name == "[ECM] Battery voltage" }!
        XCTAssertEqual(values[batt.id] ?? 0, 14.10, accuracy: 0.1)

        // The BI3 pack is curated to the car's real ECM capabilities.
        XCTAssertNil(pids.first { $0.name == "[DASH] Fuel Level" })
        XCTAssertNil(pids.first { $0.name.localizedCaseInsensitiveContains("variable oil pump") })

        let boostActual = pids.first { $0.name == "[ECM] Intake boost throttle valve - actual" }!
        XCTAssertEqual(values[boostActual.id] ?? 0, 1248.0, accuracy: 0.1)
        let o2Afr = pids.first { $0.name == "Oxygen sensor 1 Wide Range Equivalence ratio" }!
        XCTAssertEqual(values[o2Afr.id] ?? 0, 14.7, accuracy: 0.05)

        let ecuDTCs = await session.readMultiECUDTCs()
        XCTAssertTrue(ecuDTCs.contains { $0.header == "7E1" && !$0.dtcs.isEmpty })

        let ff = await session.readFreezeFrameValues()
        XCTAssertFalse(ff.isEmpty)

        let m6 = await session.readMode06Tests()
        XCTAssertFalse(m6.isEmpty)
    }

    func testHyundaiKiaSeedKeyAndServiceRoutines() async throws {
        let routines = HyundaiKiaServiceEngine.loadRoutines()
        XCTAssertGreaterThanOrEqual(routines.count, 1)

        // KiaDashboardSeed27Generator known pair + formula
        XCTAssertEqual(HyundaiKiaSeedKey.dashboard2701Key(fromSeedBytes: [0x00, 0x17]), [0x00, 0xB8])
        XCTAssertEqual(HyundaiKiaSeedKey.dashboard2701Key(fromSeedBytes: [0x00, 0x05]), [0x00, 0x07])

        // KiaUMCRDI27Generator 4-byte LFSR & KiaBCM27Generator 8-byte cipher
        XCTAssertEqual(HyundaiKiaSeedKey.umCrdiKey(fromSeedBytes: [0x12, 0x34, 0x56, 0x78])?.count, 4)
        XCTAssertEqual(HyundaiKiaSeedKey.bcm2711Key(fromSeedBytes: [1, 2, 3, 4, 5, 6, 7, 8])?.count, 8)

        let dct = routines.first { $0.id == "hk_dct7_adaptation" }!
        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()
        let result = await HyundaiKiaServiceEngine.execute(
            routine: dct, option: dct.options.first, session: session,
            safetyContext: OBDSafetyContext(safeReadOnlyMode: false, vehicleSpeedKmh: 0, batteryVoltage: nil)
        )
        XCTAssertTrue(result.succeeded)
    }

    func testUnitConverterAndSpeedCorrection() throws {
        var settings = AppSettings()
        settings.temperatureUnit = .fahrenheit
        settings.speedUnit = .mph
        settings.pressureUnit = .psi
        settings.fuelEconomyUnit = .mpg
        settings.speedCorrectionFactor = 1.05

        let temp = UnitConverter.convert(value: 100.0, fromUnitCode: 15, settings: settings)
        XCTAssertEqual(temp.value, 212.0, accuracy: 0.01)
        XCTAssertEqual(temp.label, "°F")

        let speed = UnitConverter.convert(value: 100.0, fromUnitCode: 1, settings: settings)
        XCTAssertEqual(speed.value, 105.0 * 0.621371, accuracy: 0.1)
        XCTAssertEqual(speed.label, "mph")

        let pressure = UnitConverter.convert(value: 100.0, fromUnitCode: 5, settings: settings)
        XCTAssertEqual(pressure.value, 14.5038, accuracy: 0.05)
        XCTAssertEqual(pressure.label, "psi")

        let mpg = UnitConverter.convert(value: 10.0, fromUnitCode: 22, settings: settings)
        XCTAssertEqual(mpg.value, 23.5215, accuracy: 0.05)
        XCTAssertEqual(mpg.label, "MPG")
    }

    func testActuatorsAndSupportedPIDScan() async throws {
        let actuators = VehicleCatalogLoader.loadActuators()
        XCTAssertGreaterThanOrEqual(actuators.count, 2)

        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()
        let supported = await session.scanSupportedMode01PIDs()
        XCTAssertFalse(supported.isEmpty)
        let ecus = await session.probeECUs()
        XCTAssertEqual(ecus.count, 7)
        XCTAssertTrue(ecus.contains { $0.header == "7E0" && $0.responded })
    }

    func testCodingBackupStoreCRUD() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("coding_backups_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let record = CodingBackupRecord(
            routineId: "hk_vin_write",
            routineName: "Write VIN",
            ecuHeader: "7DF",
            openSession: "1003",
            preWrite: "",
            readCommand: "22F190",
            writePrefix: "2EF190",
            originalHex: "62 F1 90 4D 41 4C",
            writtenHex: "4D414C"
        )
        CodingBackupStore.append(record, fileURL: tempURL)
        let loaded = CodingBackupStore.load(fileURL: tempURL)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.originalHex, "62 F1 90 4D 41 4C")

        let jsonData = CodingBackupStore.exportJSON(fileURL: tempURL)
        XCTAssertNotNil(jsonData)

        CodingBackupStore.delete(id: record.id, fileURL: tempURL)
        XCTAssertTrue(CodingBackupStore.load(fileURL: tempURL).isEmpty)
    }

    func testTelemetryRecorderTripAndAccelTimer() throws {
        let recorder = TelemetryRecorder()
        recorder.start()
        let t0 = Date(timeIntervalSince1970: 1_000)
        recorder.record(values: ["010C": 2500, "010D": 60], at: t0)
        recorder.record(values: ["010C": 3200, "010D": 80], at: t0.addingTimeInterval(1.0))
        let csv = recorder.exportCSV()
        XCTAssertTrue(csv.contains("Timestamp"))
        XCTAssertTrue(csv.contains("010C"))
        XCTAssertTrue(csv.contains("2500"))
        recorder.stop()

        var trip = TripComputer()
        trip.update(speedKmh: 72.0, at: t0)
        trip.update(speedKmh: 72.0, at: t0.addingTimeInterval(10.0))
        XCTAssertGreaterThan(trip.distanceKm, 0.15)
        XCTAssertEqual(trip.maxSpeedKmh, 72.0, accuracy: 0.01)

        var timer = AccelerationTimer()
        timer.arm()
        timer.update(speedKmh: 0.0, at: t0)
        timer.update(speedKmh: 5.0, at: t0.addingTimeInterval(0.1))
        timer.update(speedKmh: 62.0, at: t0.addingTimeInterval(4.5))
        timer.update(speedKmh: 102.0, at: t0.addingTimeInterval(9.8))
        XCTAssertEqual(timer.state, .finished)
        XCTAssertNotNil(timer.time0To60)
        XCTAssertNotNil(timer.time0To100)
        XCTAssertNotNil(timer.time60To100)
    }

    func testReadinessMode09AndGPXExport() async throws {
        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()

        let readiness = await session.readReadinessMonitors()
        XCTAssertNotNil(readiness)
        XCTAssertEqual(readiness?.milOn, false)
        XCTAssertEqual(readiness?.dtcCount, 1)
        XCTAssertEqual(readiness?.isCompressionIgnition, false)
        XCTAssertEqual(readiness?.monitors.count, 11)

        let mode09 = await session.readMode09VehicleInfo()
        XCTAssertEqual(mode09.vin, "1HGCM82633A004352")
        XCTAssertFalse(mode09.calibrationIDs.isEmpty)
        XCTAssertFalse(mode09.ecuNames.isEmpty)

        let recorder = TelemetryRecorder()
        recorder.start()
        let t0 = Date(timeIntervalSince1970: 2_000)
        recorder.record(values: ["010D": 65], latitude: 28.6139, longitude: 77.2090, altitudeMeters: 216.0, gpsSpeedKmh: 64.5, at: t0)
        recorder.record(values: ["010D": 72], latitude: 28.6145, longitude: 77.2102, altitudeMeters: 217.5, gpsSpeedKmh: 71.2, at: t0.addingTimeInterval(2.0))
        let csv = recorder.exportCSV()
        XCTAssertTrue(csv.contains("Latitude,Longitude,Altitude_m,GPS_Speed_kmh"))
        XCTAssertTrue(csv.contains("28.613900"))
        let gpx = recorder.exportGPX()
        XCTAssertTrue(gpx.contains("<trkpt lat=\"28.613900\" lon=\"77.209000\">"))
        XCTAssertTrue(gpx.contains("<speed_kmh>64.5</speed_kmh>"))
        recorder.stop()
    }

    func testMultiPIDBatchAndSpeedProfile() async throws {
        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()
        await session.applySpeedProfile(.turbo)

        let targets = PIDRegistry.standardPIDs.filter { [0x0C, 0x0D, 0x05, 0x49, 0x0B, 0x42].contains($0.id) }
        let batch = await session.queryMode01Batch(targets, useBatch: true, singleFrameHint: true)
        XCTAssertEqual(batch[0x0C] ?? 0, 1726.0, accuracy: 0.5)
        XCTAssertEqual(batch[0x0D] ?? 0, 60.0, accuracy: 0.5)
        XCTAssertEqual(batch[0x05] ?? 0, 83.0, accuracy: 0.5)

        let single = await session.queryMode01Batch(targets, useBatch: false, singleFrameHint: true)
        XCTAssertEqual(single[0x0C] ?? 0, 1726.0, accuracy: 0.5)
    }

    func testAdaptiveBatchTimeoutStartsAtDefaultAndStaysClamped() async throws {
        let session = ELM327Session(transport: MockTransport())
        try await session.initialize()

        // No successful batch samples yet → conservative default.
        let initial = await session.adaptiveBatchTimeoutSeconds
        XCTAssertEqual(initial, 0.8, accuracy: 0.001)

        let targets = PIDRegistry.standardPIDs.filter { [0x0C, 0x0D, 0x05, 0x49, 0x0B, 0x42].contains($0.id) }
        for _ in 0..<5 {
            _ = await session.queryMode01Batch(targets, useBatch: true, singleFrameHint: true,
                                               requestTimeoutSeconds: 1.2,
                                               fallbackTimeoutSeconds: 0.8)
        }

        // Mock replies are instant, so the adaptive value must settle at the
        // lower clamp rather than collapsing toward zero.
        let adapted = await session.adaptiveBatchTimeoutSeconds
        XCTAssertGreaterThanOrEqual(adapted, 0.6)
        XCTAssertLessThanOrEqual(adapted, 2.0)
    }

    func testNewStandardPIDsAndTelemetryParity() throws {
        let requiredIDs: [UInt8] = [0x15, 0x34, 0x49, 0x4A, 0x55, 0x56]
        for id in requiredIDs {
            XCTAssertNotNil(PIDRegistry.standardPIDs.first(where: { $0.id == id }), "Missing PID \(String(format: "%02X", id))")
        }

        let o2Curr = PIDRegistry.standardPIDs.first { $0.id == 0x34 }!
        XCTAssertEqual(o2Curr.decode([0x80, 0x00, 0x80, 0x00]) ?? -999, 0.0, accuracy: 0.01)

        let suiteName = "TelemetryParityTests_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let engine = CalculatedSensorEngine(defaults: defaults)
        let t0 = Date()
        let snap1 = engine.update(standardValues: [0x0C: 2000, 0x0D: 60, 0x0B: 120, 0x33: 100, 0x0F: 25, 0x49: 25], at: t0)
        XCTAssertEqual(snap1.valuesByPIDId[237] ?? 0, (120.0 - 100.0) * 0.1450377377, accuracy: 0.05)
        XCTAssertEqual(snap1.valuesByName["Engine RPM x1000 (rpm)"] ?? 0, 2.0, accuracy: 0.001)
        XCTAssertGreaterThan(snap1.valuesByName["Calculated instant fuel rate (L/h)"] ?? 0, 0.5)

        let snap2 = engine.update(standardValues: [0x0C: 2500, 0x0D: 70, 0x0B: 130, 0x33: 100, 0x0F: 25, 0x49: 30], at: t0.addingTimeInterval(2.0))
        XCTAssertGreaterThan(snap2.valuesByName["Distance travelled (km)"] ?? 0, 0.01)
        defaults.removePersistentDomain(forName: suiteName)

        let sample = TelemetrySample(timestamp: t0, values: ["Engine RPM (rpm)": 1577, "[ECM] Engine oil temperature (℃)": 75])
        let csv = TelemetryCSVCodec.exportTelemetryCSV(samples: [sample])
        XCTAssertTrue(csv.hasPrefix("time,"))
        let parsed = TelemetryCSVCodec.parse(csvText: csv, filename: "test.csv")
        XCTAssertEqual(parsed?.samples.count, 1)
        XCTAssertEqual(parsed?.samples.first?.values["Engine RPM (rpm)"] ?? 0, 1577, accuracy: 0.01)

        let dashJSON = #"[{"Title":"Customizable page","DashboardType":8,"Items":[{"ItemType":6,"Maximum":200.0,"Minimum":0.0,"PID_Id":237,"CustomName":"Calculated boost"}]}]"#.data(using: .utf8)!
        let pages = try DashboardLayoutImporter.decodePages(from: dashJSON)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages.first?.Items.first?.PID_Id, 237)
    }

    func testOBDSafetyGuardZeroRiskRails() {
        let safeCtx = OBDSafetyContext(safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: 12.6)
        XCTAssertNoThrow(try OBDSafetyGuard.validateRawCommand("010C", context: safeCtx))
        XCTAssertNoThrow(try OBDSafetyGuard.validateRawCommand("22E001", context: safeCtx))
        XCTAssertThrowsError(try OBDSafetyGuard.validateRawCommand("04", context: safeCtx))
        XCTAssertThrowsError(try OBDSafetyGuard.validateRawCommand("2E0100", context: safeCtx))
        XCTAssertThrowsError(try OBDSafetyGuard.validateWriteOperation(named: "Clear DTCs", context: safeCtx))

        let unlockedCtx = OBDSafetyContext(safeReadOnlyMode: false, vehicleSpeedKmh: 0, batteryVoltage: 12.6)
        XCTAssertNoThrow(try OBDSafetyGuard.validateWriteOperation(named: "Service", context: unlockedCtx))
        XCTAssertThrowsError(try OBDSafetyGuard.validateRawCommand("340000", context: unlockedCtx))
        XCTAssertThrowsError(try OBDSafetyGuard.validateRawCommand("1101", context: unlockedCtx))
        XCTAssertThrowsError(try OBDSafetyGuard.validateRawCommand("ATPP0CFF", context: unlockedCtx))

        let movingCtx = OBDSafetyContext(safeReadOnlyMode: false, vehicleSpeedKmh: 15.0, batteryVoltage: 14.1)
        XCTAssertThrowsError(try OBDSafetyGuard.validateWriteOperation(named: "Actuator", context: movingCtx))

        let lowVoltCtx = OBDSafetyContext(safeReadOnlyMode: false, vehicleSpeedKmh: 0, batteryVoltage: 11.2)
        XCTAssertThrowsError(try OBDSafetyGuard.validateWriteOperation(named: "Coding", context: lowVoltCtx))
    }

    func testMCPPowerhouseTools() async throws {
        final class PowerDelegate: MCPToolDelegate {
            func mcpSnapshot() async -> MCPSnapshot {
                MCPSnapshot(isConnected: true, statusText: "Connected", adapterInfo: "ELM327", vin: "TESTVIN", selectedPack: "i20", liveValues: [:], dtcs: [])
            }
            func mcpReadDTCs() async -> [DiagnosticTroubleCode] { [] }
            func mcpQueryOBD(_ command: String) async throws -> String { "OK" }
            func mcpGetLogs(limit: Int) async -> [String: Any] { ["terminal_log": ["> ATI", "ELM327 v1.5"], "limit": limit] }
            func mcpRunHealthCheck() async -> [String: Any] { ["checks": [["name": "Adapter", "status": "pass"]]] }
            func mcpControlMonitoring(action: String, value: String?) async -> [String: Any] { ["ok": true, "action": action] }
        }
        let delegate = PowerDelegate()
        let router = MCPRouter(delegate: delegate)
        let listReq = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.data(using: .utf8)!
        let listResp = await router.handleJSONRPC(listReq)
        let listStr = String(data: listResp, encoding: .utf8) ?? ""
        XCTAssertTrue(listStr.contains("carobd_get_diagnostics"))
        XCTAssertTrue(listStr.contains("carobd_get_logs"))
        XCTAssertTrue(listStr.contains("carobd_run_health_check"))
        XCTAssertTrue(listStr.contains("carobd_control_monitoring"))

        let logsReq = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"carobd_get_logs","arguments":{"limit":50}}}"#.data(using: .utf8)!
        let logsResp = await router.handleJSONRPC(logsReq)
        let logsStr = String(data: logsResp, encoding: .utf8) ?? ""
        XCTAssertTrue(logsStr.contains("ELM327 v1.5"))

        let hcReq = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"carobd_run_health_check","arguments":{}}}"#.data(using: .utf8)!
        let hcResp = await router.handleJSONRPC(hcReq)
        let hcStr = String(data: hcResp, encoding: .utf8) ?? ""
        XCTAssertTrue(hcStr.contains("pass"))
    }

    func testActiveTripTrackerPointAToPointB() {
        var tracker = ActiveTripTracker()
        let t0 = Date()
        tracker.start(at: t0, startPlace: "Home")
        tracker.update(obdSpeedKmh: 60, gpsSpeedKmh: 60, rpm: 2200, fuelRateLh: 4.0, boostPsi: 3.5, coolantC: 88, oilTempC: 92, latitude: 28.6100, longitude: 77.2000, altitudeMeters: 210, at: t0.addingTimeInterval(10))
        tracker.update(obdSpeedKmh: 0, gpsSpeedKmh: 0, rpm: 750, fuelRateLh: 0.7, boostPsi: -6.0, coolantC: 89, oilTempC: 93, latitude: 28.6150, longitude: 77.2050, altitudeMeters: 222, at: t0.addingTimeInterval(15))
        tracker.update(obdSpeedKmh: 0, gpsSpeedKmh: 0, rpm: 750, fuelRateLh: 0.7, boostPsi: -6.0, coolantC: 89, oilTempC: 93, latitude: 28.6150, longitude: 77.2050, altitudeMeters: 222, at: t0.addingTimeInterval(20))

        let rec = tracker.finish(at: t0.addingTimeInterval(20), endPlace: "Office")!
        XCTAssertEqual(rec.startPlace, "Home")
        XCTAssertEqual(rec.endPlace, "Office")
        XCTAssertGreaterThan(rec.distanceKm, 0.15)
        XCTAssertEqual(rec.maxSpeedKmh, 60.0, accuracy: 0.1)
        XCTAssertEqual(rec.stopsCount, 1)
        XCTAssertEqual(rec.elevationGainMeters, 12.0, accuracy: 0.1)
        XCTAssertGreaterThan(rec.avgKmPerLiter, 1.0)
        XCTAssertEqual(rec.routePoints.count, 2)
        XCTAssertGreaterThanOrEqual(rec.telemetryPoints.count, 2)
    }

    func testFuelLogStoreAndMaintenanceStore() {
        let fuelRecords = [
            FuelFillUpRecord(odometerKm: 10000, liters: 35.0, pricePerLiter: 100.0),
            FuelFillUpRecord(odometerKm: 10510, liters: 30.0, pricePerLiter: 102.0)
        ]
        let stats = FuelLogStore.computeStats(for: fuelRecords)
        XCTAssertEqual(stats.totalDistanceKm, 510.0, accuracy: 0.1)
        XCTAssertEqual(stats.avgKmPerLiter, 17.0, accuracy: 0.1)
        XCTAssertEqual(stats.costPerKm, 6.0, accuracy: 0.05)

        let item = MaintenanceItem(title: "Oil Change", intervalKm: 10000, lastDoneOdometerKm: 10000)
        XCTAssertEqual(item.remainingKm(currentOdometerKm: 16500), 3500, accuracy: 0.1)
        XCTAssertFalse(item.isOverdue(currentOdometerKm: 16500))
        XCTAssertTrue(item.isOverdue(currentOdometerKm: 20500))
    }

    // MARK: - Fuel calibration (v1.4 plan)

    func testFuelCalibrationFactorClampsOnDecode() throws {
        let json = Data(#"{"fuelCalibrationFactor": 2.0}"#.utf8)
        let high = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(high.fuelCalibrationFactor, 1.15, accuracy: 1e-9)

        let lowJSON = Data(#"{"fuelCalibrationFactor": 0.1}"#.utf8)
        let low = try JSONDecoder().decode(AppSettings.self, from: lowJSON)
        XCTAssertEqual(low.fuelCalibrationFactor, 0.85, accuracy: 1e-9)

        let missing = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(missing.fuelCalibrationFactor, 1.0, accuracy: 1e-9)
    }

    func testInjectorPulseWidthFuelRateAndCalibrationFactor() {
        let engine = CalculatedSensorEngine()
        let standard: [UInt8: Double] = [0x0C: 849]
        let custom: [String: Double] = [
            "15950024": 0.8192,
            "15950025": 0.8192,
            "15950026": 0.8192
        ]
        let snap = engine.update(standardValues: standard, fuelCalibrationFactor: 1.0, customValues: custom)
        let rate = snap.valuesByName["Calculated instant fuel rate (L/h)"] ?? -1
        // Empirically calibrated: 849 RPM, 0.8192 ms × 3 cyl ≈ 0.7717 L/h
        XCTAssertEqual(rate, 0.7717, accuracy: 0.01)

        let scaled = engine.update(standardValues: standard, fuelCalibrationFactor: 1.15, customValues: custom)
        let scaledRate = scaled.valuesByName["Calculated instant fuel rate (L/h)"] ?? -1
        XCTAssertEqual(scaledRate, rate * 1.15, accuracy: 0.001)
    }

    func testInjectorPulseWidthDFCOAndSpeedDensityFallback() {
        let engine = CalculatedSensorEngine()
        // DFCO: all pulse widths ~0 → zero fuel rate despite rpm
        let dfco: [String: Double] = ["15950024": 0.0, "15950025": 0.0, "15950026": 0.0]
        let dfcoSnap = engine.update(standardValues: [0x0C: 2000], customValues: dfco)
        XCTAssertEqual(dfcoSnap.valuesByName["Calculated instant fuel rate (L/h)"] ?? -1, 0.0, accuracy: 1e-9)

        // Fallback: no 22E002 data → speed-density model still produces a rate
        let fallback = engine.update(standardValues: [0x0C: 2000, 0x0B: 80.0, 0x49: 30.0], customValues: [:])
        let rate = fallback.valuesByName["Calculated instant fuel rate (L/h)"] ?? 0
        XCTAssertGreaterThan(rate, 0)
    }

    func testStaleMode01SupportedPIDFrameRejected() async {
        final class StaleFrameTransport: OBDTransport, @unchecked Sendable {
            var state: OBDConnectionState = .connected
            var stateStream: AsyncStream<OBDConnectionState> { AsyncStream { $0.finish() } }
            func connect() async throws {}
            func disconnect() async {}
            func sendAndReceive(_ command: String, timeout: TimeInterval) async throws -> String {
                let upper = command.uppercased()
                if upper.hasPrefix("AT") { return "OK\r>" }
                // Stale Mode 01 PID 00 bitmask (41 00 BE 3E B8 13) arriving during 010C/010D/0105
                return "7E8 06 41 00 BE 3E B8 13\r>"
            }
        }

        let session = ELM327Session(transport: StaleFrameTransport(), profile: .hyundaiI20BI3)
        let rpmDef = PIDRegistry.standardPIDs.first(where: { $0.id == 0x0C })!
        let spdDef = PIDRegistry.standardPIDs.first(where: { $0.id == 0x0D })!
        let cltDef = PIDRegistry.standardPIDs.first(where: { $0.id == 0x05 })!
        let singleResult = await session.queryMode01Batch([rpmDef, spdDef, cltDef], useBatch: false, singleFrameHint: false)
        XCTAssertNil(singleResult[0x0C])
        XCTAssertNil(singleResult[0x0D])
        XCTAssertNil(singleResult[0x05])

        let batchResult = await session.queryMode01Batch([rpmDef, spdDef, cltDef], useBatch: true, singleFrameHint: false)
        XCTAssertNil(batchResult[0x0C])
        XCTAssertNil(batchResult[0x0D])
        XCTAssertNil(batchResult[0x05])
    }

    func testActiveTripTrackerRejectsImpossibleAndSingleFrameSpikes() {
        var tracker = ActiveTripTracker()
        let t0 = Date()
        tracker.start(at: t0, startPlace: "A")
        tracker.update(obdSpeedKmh: 50, gpsSpeedKmh: 50, rpm: 2000, fuelRateLh: 3.5, boostPsi: 1.0, coolantC: 88, oilTempC: 90, latitude: nil, longitude: nil, altitudeMeters: nil, at: t0.addingTimeInterval(1))
        // Single-frame spike + impossible RPM/coolant
        tracker.update(obdSpeedKmh: 190, gpsSpeedKmh: 51, rpm: 12175.5, fuelRateLh: 3.5, boostPsi: 1.0, coolantC: 150, oilTempC: 90, latitude: nil, longitude: nil, altitudeMeters: nil, at: t0.addingTimeInterval(2))
        // Back to normal on the next poll
        tracker.update(obdSpeedKmh: 52, gpsSpeedKmh: 52, rpm: 2100, fuelRateLh: 3.5, boostPsi: 1.0, coolantC: 89, oilTempC: 90, latitude: nil, longitude: nil, altitudeMeters: nil, at: t0.addingTimeInterval(3))

        let rec = tracker.finish(at: t0.addingTimeInterval(4), endPlace: "B")!
        XCTAssertLessThan(rec.maxSpeedKmh, 60.0)
        XCTAssertLessThan(rec.maxRPM, 2500.0)
        XCTAssertLessThan(rec.maxCoolantC, 100.0)
    }
}
