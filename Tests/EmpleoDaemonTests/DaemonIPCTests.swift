import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI
@testable import EmpleoDaemonCore

@Suite("Daemon HTTP IPC Server & Client Tests")
struct DaemonIPCTests {
    @Test("Rejects unauthorized calls with 401 and handles status, pause, resume, run-now and logs")
    func ipcServerAndClient() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DaemonIPCTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        let engine = DaemonEngine(
            repository: repo,
            aggregator: PortalAggregator(connectors: []),
            orchestrator: AIOrchestrator(repository: repo, secretStore: InMemorySecretStore()),
            logFileURL: dir.appendingPathComponent("daemon.log")
        )
        await engine.startScheduler(runImmediately: false)

        let token = "test-bearer-token-xyz"
        let runtimeURL = dir.appendingPathComponent("daemon-runtime.json")
        let server = DaemonHTTPServer(engine: engine, bearerToken: token, runtimeFileURL: runtimeURL)
        let port = try await server.start(port: 0)
        #expect(port > 0)

        // Unauthorized request must fail with 401
        let unauthURL = URL(string: "http://127.0.0.1:\(port)/status")!
        let (_, unauthResp) = try await URLSession.shared.data(from: unauthURL)
        #expect((unauthResp as? HTTPURLResponse)?.statusCode == 401)

        // Authorized client calls
        let client = DaemonIPCClient(port: port, bearerToken: token)
        var status = try await client.fetchStatus()
        #expect(status.state == .running)

        status = try await client.pause()
        #expect(status.state == .paused)

        status = try await client.resume()
        #expect(status.state == .running)

        status = try await client.runNow()
        #expect(status.lastRunAt != nil)

        let logs = try await client.fetchLogs()
        #expect(!logs.isEmpty)

        await server.stop()
        await engine.stop()
    }
}
