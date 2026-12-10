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
}

public extension MCPToolDelegate {
    func mcpGetDiagnostics() async -> [String: Any] { ["status": "unavailable"] }
    func mcpGetLogs(limit: Int) async -> [String: Any] { ["status": "unavailable"] }
    func mcpRunHealthCheck() async -> [String: Any] { ["status": "unavailable"] }
    func mcpControlMonitoring(action: String, value: String?) async -> [String: Any] {
        ["ok": false, "error": "Control delegate not implemented"]
    }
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
                "serverInfo": ["name": "carobd-ios", "version": "1.2"]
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
/// Lightweight Streamable HTTP MCP server hosted on the iPhone over LAN (`NWListener`).
public final class MCPHttpServer {
    public let port: UInt16
    public let router: MCPRouter
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.carobd.mcp.http")

    public init(port: UInt16 = 8765, delegate: MCPToolDelegate? = nil) {
        self.port = port
        self.router = MCPRouter(delegate: delegate)
    }

    public func start() throws {
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw OBDTransportError.invalidEndpoint
        }
        let listener = try NWListener(using: .tcp, on: nwPort)
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    public static func localWiFiIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" {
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
                    return String(cString: hostname)
                }
            }
            ptr = interface.ifa_next
        }
        return nil
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveHTTPRequest(conn, accumulated: Data())
    }

    private func receiveHTTPRequest(_ conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil {
                conn.cancel()
                return
            }
            var buffer = accumulated
            if let data = data {
                buffer.append(data)
            }

            if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = buffer[..<headerEnd.lowerBound]
                let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                let bodyStart = headerEnd.upperBound
                let contentLength = self.parseContentLength(headerStr)

                if buffer.count - bodyStart >= contentLength {
                    let bodyData = buffer[bodyStart..<(bodyStart + contentLength)]
                    let isPostMCP = headerStr.hasPrefix("POST /mcp")
                    if isPostMCP {
                        Task {
                            let respBody = await self.router.handleJSONRPC(Data(bodyData))
                            self.sendHTTPResponse(conn, status: "200 OK", contentType: "application/json", body: respBody)
                        }
                    } else {
                        let ok = Data("{\"status\":\"carobd-mcp-ready\"}".utf8)
                        self.sendHTTPResponse(conn, status: "200 OK", contentType: "application/json", body: ok)
                    }
                    return
                }
            }

            if isComplete {
                conn.cancel()
            } else {
                self.receiveHTTPRequest(conn, accumulated: buffer)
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

    private func sendHTTPResponse(_ conn: NWConnection, status: String, contentType: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var packet = Data(header.utf8)
        packet.append(body)
        conn.send(content: packet, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
#endif
