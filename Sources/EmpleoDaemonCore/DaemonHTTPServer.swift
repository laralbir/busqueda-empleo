import EmpleoCore
import EmpleoStorage
import Foundation
import Network

public struct DaemonRuntimeInfo: Codable, Sendable, Equatable {
    public let pid: Int32
    public let port: UInt16
    public let bearerToken: String
    public let startedAt: Date

    public init(pid: Int32, port: UInt16, bearerToken: String, startedAt: Date = Date()) {
        self.pid = pid
        self.port = port
        self.bearerToken = bearerToken
        self.startedAt = startedAt
    }
}

public actor DaemonHTTPServer {
    private let engine: DaemonEngine
    private let bearerToken: String
    private let runtimeFileURL: URL
    private let queue = DispatchQueue(label: "com.laralbir.empleoradar.ipc")
    private var listener: NWListener?
    private let encoder: JSONEncoder
    private var onStopRequested: (@Sendable () async -> Void)?

    public init(
        engine: DaemonEngine,
        bearerToken: String = UUID().uuidString,
        runtimeFileURL: URL = AppPaths.daemonRuntimeURL,
        onStopRequested: (@Sendable () async -> Void)? = nil
    ) {
        self.engine = engine
        self.bearerToken = bearerToken
        self.runtimeFileURL = runtimeFileURL
        self.onStopRequested = onStopRequested
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
    }

    public func start(port: UInt16 = 0) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: port == 0 ? .any : (NWEndpoint.Port(rawValue: port) ?? .any)
        )

        let listener = try NWListener(using: params)
        self.listener = listener

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let resumed = LockedFlag()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if resumed.trySet(), let actualPort = listener.port?.rawValue {
                        continuation.resume(returning: actualPort)
                    }
                case .failed(let error):
                    if resumed.trySet() {
                        continuation.resume(throwing: error)
                    }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                Task {
                    await self.handleConnection(connection)
                }
            }
            listener.start(queue: self.queue)
        }

        let runtime = DaemonRuntimeInfo(
            pid: ProcessInfo.processInfo.processIdentifier,
            port: boundPort,
            bearerToken: bearerToken
        )
        try FileManager.default.createDirectory(at: runtimeFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try encoder.encode(runtime)
        try data.write(to: runtimeFileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: runtimeFileURL.path)

        return boundPort
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        try? FileManager.default.removeItem(at: runtimeFileURL)
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(connection: connection, accumulated: Data())
    }

    private nonisolated func receiveHTTPRequest(connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var buffer = accumulated
            if let data { buffer.append(data) }

            if let parsed = Self.parseHTTPRequest(from: buffer) {
                Task {
                    let responseData = await self.route(method: parsed.method, path: parsed.path, headers: parsed.headers)
                    connection.send(content: responseData, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                self.receiveHTTPRequest(connection: connection, accumulated: buffer)
            }
        }
    }

    private func route(method: String, path: String, headers: [String: String]) async -> Data {
        let authHeader = headers["authorization"] ?? ""
        guard authHeader == "Bearer \(bearerToken)" else {
            return httpResponse(status: "401 Unauthorized", body: Data("{\"error\":\"Unauthorized\"}".utf8))
        }

        let cleanPath = path.split(separator: "?").first.map(String.init) ?? path
        switch (method, cleanPath) {
        case ("GET", "/status"):
            let status = await engine.currentStatus()
            return jsonResponse(status)
        case ("POST", "/pause"):
            await engine.pause()
            return jsonResponse(await engine.currentStatus())
        case ("POST", "/resume"):
            await engine.resume()
            return jsonResponse(await engine.currentStatus())
        case ("POST", "/run-now"):
            let status = await engine.triggerPassNow()
            return jsonResponse(status)
        case ("GET", "/logs"):
            let logs = await engine.recentLogs()
            return jsonResponse(logs)
        case ("POST", "/stop"):
            await engine.stop()
            let snapshot = await engine.currentStatus()
            let resp = jsonResponse(snapshot)
            if let onStopRequested {
                Task { await onStopRequested() }
            }
            return resp
        default:
            return httpResponse(status: "404 Not Found", body: Data("{\"error\":\"Not Found\"}".utf8))
        }
    }

    private func jsonResponse<T: Encodable>(_ value: T) -> Data {
        let body = (try? encoder.encode(value)) ?? Data("{}".utf8)
        return httpResponse(status: "200 OK", body: body)
    }

    private func httpResponse(status: String, body: Data) -> Data {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var data = Data(header.utf8)
        data.append(body)
        return data
    }

    private nonisolated static func parseHTTPRequest(from data: Data) -> (method: String, path: String, headers: [String: String])? {
        guard let separator = "\r\n\r\n".data(using: .utf8),
              let headerRange = data.range(of: separator) else {
            return nil
        }
        let headerData = data[..<headerRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[name] = value
            }
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = headerRange.upperBound
        if data.count - bodyStart < contentLength {
            return nil
        }

        return (String(parts[0]).uppercased(), String(parts[1]), headers)
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var triggered = false

    func trySet() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if triggered { return false }
        triggered = true
        return true
    }
}
