import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoDaemonCore

@Suite("Detached Daemon Independence Tests")
struct DetachedDaemonPersistenceTests {
    @Test("Launched empleo-daemon survives parent launcher exit, serves IPC, and stops cleanly on /stop")
    func detachedDaemonLifecycle() async throws {
        guard let daemonBin = DaemonProcessController.resolveDaemonExecutableURL() else {
            Issue.record("No se encontró el binario empleo-daemon compilado en .build/")
            return
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DetachedDaemonTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let runtimeURL = dir.appendingPathComponent("daemon-runtime.json")
        let logURL = dir.appendingPathComponent("daemon.log")

        let pid = try await DaemonProcessController.launchDetachedDaemon(
            executableURL: daemonBin,
            dataDirectory: dir,
            runtimeURL: runtimeURL,
            logURL: logURL
        )
        #expect(pid > 0)
        #expect(kill(pid, 0) == 0)

        guard let client = DaemonIPCClient.fromRuntimeFile(url: runtimeURL) else {
            Issue.record("No se creó daemon-runtime.json para IPC")
            return
        }

        var status = try await client.fetchStatus()
        #expect(status.state == .running)
        #expect(status.pid == pid)

        status = try await client.pause()
        #expect(status.state == .paused)

        status = try await client.resume()
        #expect(status.state == .running)

        _ = try? await client.stopDaemon()
        // Wait up to 2 seconds for daemon process to exit
        var exited = false
        for _ in 0..<20 {
            if kill(pid, 0) != 0 {
                exited = true
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !exited {
            kill(pid, SIGTERM)
        }
        #expect(exited == true)
    }
}
