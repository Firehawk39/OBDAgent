import Foundation
import Darwin
#if canImport(Network)
import Network
#endif

public struct MCPSnapshot: Sendable {
    public let isConnected: Bool
    public let statusText: String
    public let adapterInfo: String
    public let vin: String
    public let selectedPack: String
    public let liveValues: [String: Double]
    public let dtcs: [DiagnosticTroubleCode]
    public let freshness: [String: String]
    public let snapshotGeneration: Int
    public let textValues: [String: String]

    public init(
        isConnected: Bool,
        statusText: String,
        adapterInfo: String,
        vin: String,
        selectedPack: String,
        liveValues: [String: Double],
        dtcs: [DiagnosticTroubleCode],
        freshness: [String: String] = [:],
        snapshotGeneration: Int = 0,
        textValues: [String: String] = [:]
    ) {
        self.isConnected = isConnected
        self.statusText = statusText
        self.adapterInfo = adapterInfo
        self.vin = vin
        self.selectedPack = selectedPack
        self.liveValues = liveValues
        self.dtcs = dtcs
        self.freshness = freshness
        self.snapshotGeneration = snapshotGeneration
        self.textValues = textValues
    }
}

public protocol MCPToolDelegate: AnyObject, Sendable {
    func mcpSnapshot() async -> MCPSnapshot
    func mcpReadDTCs() async -> [DiagnosticTroubleCode]
    func mcpQueryOBD(_ command: String) async throws -> String
    func mcpGetDiagnostics() async -> [String: Any]
    func mcpGetLogs(limit: Int) async -> [String: Any]
    func mcpRunHealthCheck() async -> [String: Any]
    func mcpControlMonitoring(action: String, value: String?) async -> [String: Any]
    func mcpGetTuning() async -> [String: Any]
    func mcpSetTuning(values: [String: Any]) async -> [String: Any]
    func mcpResetTuning() async -> [String: Any]
    func mcpExportTuning() async -> [String: Any]
    func mcpExportAll(includeRawTelemetryCSV: Bool) async -> [String: Any]
}

public extension MCPToolDelegate {
    func mcpGetDiagnostics() async -> [String: Any] { ["status": "unavailable"] }
    func mcpGetLogs(limit: Int) async -> [String: Any] { ["status": "unavailable"] }
    func mcpRunHealthCheck() async -> [String: Any] { ["status": "unavailable"] }
    func mcpControlMonitoring(action: String, value: String?) async -> [String: Any] {
        ["ok": false, "error": "Control delegate not implemented"]
    }
    func mcpGetTuning() async -> [String: Any] { ["status": "unavailable"] }
    func mcpSetTuning(values: [String: Any]) async -> [String: Any] { ["status": "unavailable"] }
    func mcpResetTuning() async -> [String: Any] { ["status": "unavailable"] }
    func mcpExportTuning() async -> [String: Any] { ["status": "unavailable"] }
    func mcpExportAll(includeRawTelemetryCSV: Bool) async -> [String: Any] { ["status": "unavailable"] }
}

/// Pure-Swift JSON-RPC 2.0 handler implementing the MCP tool protocol (zero external dependencies).
public final class MCPRouter: @unchecked Sendable {
    public weak var delegate: MCPToolDelegate?

    public init(delegate: MCPToolDelegate? = nil) {
        self.delegate = delegate
    }

    public func handleJSONRPC(_ bodyData: Data) async -> Data {
        guard let obj = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
              let method = obj["method"] as? String else {
            return makeError(id: NSNull(), code: -32700, message: "Parse error")
        }

        let reqId = obj["id"] ?? NSNull()
        let params = obj["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            return makeResult(id: reqId, result: [
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "carobd-ios", "version": "1.3"]
            ])

        case "notifications/initialized":
            return makeResult(id: reqId, result: [:])

        case "tools/list":
            return makeResult(id: reqId, result: [
                "tools": [
                    [
                        "name": "carobd_get_status",
                        "description": "Get live connection status, adapter info, VIN, and selected vehicle pack from the CarOBD iOS app.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_get_live_pids",
                        "description": "Get latest live OBD-II and Hyundai i20 custom PID values currently polled by the CarOBD iOS app.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_read_dtcs",
                        "description": "Read active/stored diagnostic trouble codes (Mode 03) with Hyundai/Kia and OBD-II descriptions.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_query_obd",
                        "description": "Send a read-only OBD-II or AT command (e.g. 010C, 010B, ATRV) to the connected adapter. Destructive commands like 04 (clear DTCs) are blocked.",
                        "inputSchema": [
                            "type": "object",
                            "properties": [
                                "command": ["type": "string", "description": "Hex OBD or AT command, e.g. 010C or ATRV"]
                            ],
                            "required": ["command"]
                        ]
                    ],
                    [
                        "name": "carobd_get_diagnostics",
                        "description": "Get full ECU probe results, supported Mode 01 PIDs, Freeze Frame, Mode 06, Readiness Monitors, and Mode 09 vehicle info.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_get_logs",
                        "description": "Get all app logs (terminalLog, serviceLog, CSV/GPX recording status, imported CSV logs, and coding backups count).",
                        "inputSchema": [
                            "type": "object",
                            "properties": [
                                "limit": ["type": "integer", "description": "Max lines per log (default 100)"]
                            ]
                        ]
                    ],
                    [
                        "name": "carobd_run_health_check",
                        "description": "Run a non-destructive full-app and car health check over Wi-Fi, reporting what is working, offline, or can be optimized.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_control_monitoring",
                        "description": "Non-destructive remote control: start_polling, stop_polling, start_recording, stop_recording, scan_pids, probe_ecus, monitor_probe (ATMA bus capture, value=seconds), or set_speed_profile (normal/fast/turbo).",
                        "inputSchema": [
                            "type": "object",
                            "properties": [
                                "action": ["type": "string", "description": "Action name"],
                                "value": ["type": "string", "description": "Optional value (e.g. normal, fast, turbo)"]
                            ],
                            "required": ["action"]
                        ]
                    ],
                    [
                        "name": "carobd_get_tuning",
                        "description": "Get persisted scheduler tuning, app polling flags, current metrics, fixed hero PIDs, effective timeouts/cadence, and saved source-export availability. Read-only.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_set_tuning",
                        "description": "Apply clamped persisted scheduler tuning without rebuilding. Keys in values: pollingIntervalMs, heroSecondaryEveryCycles, fastBatchTimeoutScale, fastFallbackRequestTimeoutSeconds, slowTickMsOverride, slowRequestTimeoutSeconds, slowFallbackTimeoutSeconds, slowSecondaryLimit, customRequestTimeoutSeconds, demandedCustomTickInterval, coolantIntervalTicks, tier2Every, tier3Every, fastSlowTiering, smartSensorPolling, recordAllSensors, batchMode01, singleFrameHint. Hero PIDs remain RPM/speed/accelerator-pedal `Throttle`; vehicle read-only safety is unchanged.",
                        "inputSchema": [
                            "type": "object",
                            "properties": [
                                "values": [
                                    "type": "object",
                                    "description": "Scheduler fields to change; omitted fields retain current values. Unknown keys are rejected.",
                                    "additionalProperties": true
                                ]
                            ],
                            "required": ["values"]
                        ]
                    ],
                    [
                        "name": "carobd_reset_tuning",
                        "description": "Reset scheduler tuning and related polling flags to safe defaults, persist, and return live metrics.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_export_tuning",
                        "description": "Export current persisted scheduler settings as JSON plus a restore workflow; no vehicle commands or source mutation.",
                        "inputSchema": ["type": "object", "properties": [:]]
                    ],
                    [
                        "name": "carobd_export_all",
                        "description": "Export all non-hidden app state in one payload: status, diagnostics, live PIDs, DTCs, logs, tuning, trips, fuel logs, maintenance items, coding backups, calculated buckets, and optional telemetry CSV.",
                        "inputSchema": [
                            "type": "object",
                            "properties": [
                                "include_csv": [
                                    "type": "boolean",
                                    "description": "Include recorded telemetry CSV string when samples exist (default true)."
                                ]
                            ]
                        ]
                    ]
                ]
            ])

        case "tools/call":
            guard let toolName = params["name"] as? String else {
                return makeError(id: reqId, code: -32602, message: "Missing tool name")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            return await callTool(id: reqId, name: toolName, args: args)

        default:
            return makeError(id: reqId, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func callTool(id: Any, name: String, args: [String: Any]) async -> Data {
        guard let delegate = delegate else {
            AppLogger.shared.error(.mcp, "Tool call \(name) failed: delegate unavailable")
            return makeToolText(id: id, text: "CarOBD delegate unavailable.", isError: true)
        }
        let start = Date()
        let argKeys = args.keys.sorted().joined(separator: ",")
        AppLogger.shared.info(.mcp, "-> \(name)(\(argKeys))")
        defer {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            AppLogger.shared.debug(.mcp, "<- \(name) (\(ms)ms)")
        }

        switch name {
        case "carobd_get_status":
            let snap = await delegate.mcpSnapshot()
            let payload: [String: Any] = [
                "connected": snap.isConnected,
                "status": snap.statusText,
                "adapter": snap.adapterInfo,
                "vin": snap.vin,
                "vehicle_pack": snap.selectedPack,
                "dtc_count": snap.dtcs.count
            ]
            return makeToolJSON(id: id, object: payload)

        case "carobd_get_live_pids":
            let snap = await delegate.mcpSnapshot()
            return makeToolJSON(id: id, object: [
                "connected": snap.isConnected,
                "pids": snap.liveValues,
                "text_pids": snap.textValues,
                "freshness": snap.freshness,
                "snapshot_generation": snap.snapshotGeneration
            ])

        case "carobd_read_dtcs":
            let codes = await delegate.mcpReadDTCs()
            let list = codes.map { ["code": $0.code, "description": $0.description] }
            return makeToolJSON(id: id, object: ["dtcs": list])

        case "carobd_query_obd":
            guard let cmd = args["command"] as? String else {
                return makeToolText(id: id, text: "Missing 'command' argument.", isError: true)
            }
            let normalized = cmd.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if normalized.hasPrefix("04") {
                return makeToolText(id: id, text: "Blocked: clearing DTCs (04) must be triggered manually in the app.", isError: true)
            }
            // Mode 05 (O2 sensor test) and Mode 08 (control operation) actively
            // command the ECU — they are not read-only and stay app-side only.
            if normalized.hasPrefix("05") || normalized.hasPrefix("08") {
                return makeToolText(id: id, text: "Blocked: '\(normalized)' is an active test command, not a read. Use the app's service routines instead.", isError: true)
            }
            do {
                let raw = try await delegate.mcpQueryOBD(normalized)
                return makeToolJSON(id: id, object: ["command": normalized, "response": raw])
            } catch {
                return makeToolText(id: id, text: "OBD query error: \(error.localizedDescription)", isError: true)
            }

        case "carobd_get_diagnostics":
            let diag = await delegate.mcpGetDiagnostics()
            return makeToolJSON(id: id, object: diag)

        case "carobd_get_logs":
            let limit = (args["limit"] as? Int) ?? 150
            let logs = await delegate.mcpGetLogs(limit: max(1, min(1500, limit)))
            return makeToolJSON(id: id, object: logs)

        case "carobd_run_health_check":
            let report = await delegate.mcpRunHealthCheck()
            return makeToolJSON(id: id, object: report)

        case "carobd_control_monitoring":
            guard let action = args["action"] as? String else {
                return makeToolText(id: id, text: "Missing 'action' argument.", isError: true)
            }
            let val = args["value"] as? String
            let res = await delegate.mcpControlMonitoring(action: action, value: val)
            return makeToolJSON(id: id, object: res)

        case "carobd_get_tuning":
            let tuning = await delegate.mcpGetTuning()
            return makeToolJSON(id: id, object: tuning)

        case "carobd_set_tuning":
            guard let values = args["values"] as? [String: Any] else {
                return makeToolText(id: id, text: "Missing 'values' object.", isError: true)
            }
            let tuned = await delegate.mcpSetTuning(values: values)
            return makeToolJSON(id: id, object: tuned)

        case "carobd_reset_tuning":
            let reset = await delegate.mcpResetTuning()
            return makeToolJSON(id: id, object: reset)

        case "carobd_export_tuning":
            let exported = await delegate.mcpExportTuning()
            return makeToolJSON(id: id, object: exported)

        case "carobd_export_all":
            let includeCSV = (args["include_csv"] as? Bool) ?? true
            let exportedAll = await delegate.mcpExportAll(includeRawTelemetryCSV: includeCSV)
            return makeToolJSON(id: id, object: exportedAll)

        default:
            return makeError(id: id, code: -32602, message: "Unknown tool: \(name)")
        }
    }

    private func makeToolJSON(id: Any, object: [String: Any]) -> Data {
        let jsonData = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        let text = String(data: jsonData, encoding: .utf8) ?? "{}"
        return makeToolText(id: id, text: text, isError: false)
    }

    private func makeToolText(id: Any, text: String, isError: Bool) -> Data {
        makeResult(id: id, result: [
            "content": [["type": "text", "text": text]],
            "isError": isError
        ])
    }

    private func makeResult(id: Any, result: [String: Any]) -> Data {
        let obj: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    }

    private func makeError(id: Any, code: Int, message: String) -> Data {
        let obj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": code, "message": message]
        ]
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    }
}

#if canImport(Network)
/// Lightweight HTTP MCP server hosted on the iPhone.
///
/// Uses POSIX sockets (`socket`/`bind`/`listen`/`accept`) bound to `INADDR_ANY`
/// so the server is reachable on every available interface. Connection creation,
/// request/response handling, and socket shutdown remain strictly scoped to this
/// listener.
public final class MCPHttpServer {
    public let port: UInt16
    public let router: MCPRouter
    private var listenFD: Int32 = -1
    private let acceptQueue = DispatchQueue(label: "com.carobd.mcp.accept")
    private let connectionQueue = DispatchQueue(label: "com.carobd.mcp.conn", attributes: .concurrent)
    private var isStopping = false

    /// Default 8766 (not 8765): other apps on the device can squat 8765, and on
    /// iOS our listener then never receives the port — so we use a distinct one.
    public init(port: UInt16 = 8766, delegate: MCPToolDelegate? = nil) {
        self.port = port
        self.router = MCPRouter(delegate: delegate)
    }

    public func start() throws {
        guard listenFD == -1 else { return }
        isStopping = false

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw OBDTransportError.invalidEndpoint
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            throw OBDTransportError.invalidEndpoint
        }

        guard listen(fd, 16) == 0 else {
            close(fd)
            throw OBDTransportError.invalidEndpoint
        }

        listenFD = fd

        // Accept loop on a dedicated serial queue. `accept` blocks until a
        // connection arrives; `stop()` closes the socket to unblock it.
        acceptQueue.async { [weak self] in
            guard let self = self else { return }
            while self.listenFD != -1 && !self.isStopping {
                var clientAddr = sockaddr_in()
                var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        accept(self.listenFD, $0, &clientLen)
                    }
                }
                guard clientFD >= 0 else {
                    if self.isStopping { break }
                    continue
                }
                self.connectionQueue.async {
                    Task { await self.handleConnection(clientFD) }
                }
            }
        }
    }

    public func stop() {
        isStopping = true
        if listenFD != -1 {
            close(listenFD)
            listenFD = -1
        }
    }

    /// Returns the first routable IPv4 address found on any interface,
    /// preferring Wi-Fi (`en0`), then anything non-loopback. This makes the
    /// displayed endpoint usable on the local network instead of showing only
    /// `127.0.0.1`.
    public static func localWiFiIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var candidates: [(name: String, ip: String)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(
                    interface.ifa_addr,
                    socklen_t(interface.ifa_addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                candidates.append((name, String(cString: hostname)))
            }
            ptr = interface.ifa_next
        }

        // Prefer Wi-Fi (en0), then anything non-loopback.
        if let wifi = candidates.first(where: { $0.name == "en0" }) { return wifi.ip }
        return candidates.first(where: { $0.ip != "127.0.0.1" })?.ip
    }

    private func handleConnection(_ fd: Int32) async {
        defer { close(fd) }

        // Read the full HTTP request (headers + Content-Length body).
        var buffer = Data()
        var headerEnd: Range<Data.Index>?
        let headerSep = Data("\r\n\r\n".utf8)
        var contentLength = 0
        var bodyStart = 0

        while true {
            var chunk = [UInt8](repeating: 0, count: 8192)
            let n = read(fd, &chunk, chunk.count)
            guard n > 0 else { return }
            buffer.append(contentsOf: chunk.prefix(n))

            if headerEnd == nil, let r = buffer.range(of: headerSep) {
                headerEnd = r
                let headerData = buffer[..<r.lowerBound]
                let headerStr = String(data: Data(headerData), encoding: .utf8) ?? ""
                contentLength = parseContentLength(headerStr)
                bodyStart = r.upperBound
            }
            if let headerEnd, buffer.count - bodyStart >= contentLength {
                let bodyData = buffer[bodyStart..<(bodyStart + contentLength)]
                let headerStr = String(data: Data(buffer[..<headerEnd.lowerBound]), encoding: .utf8) ?? ""
                let isPostMCP = headerStr.hasPrefix("POST /mcp")
                let body: Data
                if isPostMCP {
                    body = await router.handleJSONRPC(Data(bodyData))
                } else {
                    body = Data("{\"status\":\"carobd-mcp-ready\"}".utf8)
                }
                let header = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                var response = Data(header.utf8)
                response.append(body)
                _ = response.withUnsafeBytes { rawBuffer in
                    guard let baseAddress = rawBuffer.baseAddress, rawBuffer.count > 0 else { return 0 }
                    return write(fd, baseAddress, rawBuffer.count)
                }
                return
            }
        }
    }

    private func parseContentLength(_ headers: String) -> Int {
        for line in headers.split(separator: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let val = lower.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(val) ?? 0
            }
        }
        return 0
    }
}
#endif
