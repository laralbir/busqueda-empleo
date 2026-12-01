import EmpleoCore
import EmpleoStorage
import Foundation

public struct DaemonIPCClient: Sendable {
    private let port: UInt16
    private let bearerToken: String
    private let session: URLSession
    private let decoder: JSONDecoder

    public init(port: UInt16, bearerToken: String, session: URLSession = .shared) {
        self.port = port
        self.bearerToken = bearerToken
        self.session = session
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public static func fromRuntimeFile(url: URL = AppPaths.daemonRuntimeURL) -> DaemonIPCClient? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let runtime = try? dec.decode(DaemonRuntimeInfo.self, from: data) else { return nil }
        return DaemonIPCClient(port: runtime.port, bearerToken: runtime.bearerToken)
    }

    public func fetchStatus() async throws -> DaemonStatusSnapshot {
        try await request(method: "GET", path: "/status", as: DaemonStatusSnapshot.self)
    }

    public func pause() async throws -> DaemonStatusSnapshot {
        try await request(method: "POST", path: "/pause", as: DaemonStatusSnapshot.self)
    }

    public func resume() async throws -> DaemonStatusSnapshot {
        try await request(method: "POST", path: "/resume", as: DaemonStatusSnapshot.self)
    }

    public func runNow() async throws -> DaemonStatusSnapshot {
        try await request(method: "POST", path: "/run-now", as: DaemonStatusSnapshot.self)
    }

    public func stopDaemon() async throws -> DaemonStatusSnapshot {
        try await request(method: "POST", path: "/stop", as: DaemonStatusSnapshot.self)
    }

    public func fetchLogs() async throws -> [DaemonLogEntry] {
        try await request(method: "GET", path: "/logs", as: [DaemonLogEntry].self)
    }

    private func request<T: Decodable>(method: String, path: String, as type: T.Type) async throws -> T {
        guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw NSError(domain: "DaemonIPCClient", code: code, userInfo: [NSLocalizedDescriptionKey: "Daemon HTTP \(code)"])
        }
        return try decoder.decode(type, from: data)
    }
}
