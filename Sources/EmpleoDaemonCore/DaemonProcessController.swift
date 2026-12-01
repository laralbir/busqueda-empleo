import EmpleoAI
import EmpleoCore
import EmpleoPortals
import EmpleoStorage
import Foundation

@MainActor
public final class DaemonProcessController {
    private var localEngine: DaemonEngine?
    private var localProcess: Process?

    public init() {}

    public static func resolveDaemonExecutableURL() -> URL? {
        if let bundleMacOS = Bundle.main.executableURL?.deletingLastPathComponent() {
            let candidate = bundleMacOS.appendingPathComponent("empleo-daemon")
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let devCandidates = [
            cwd.appendingPathComponent(".build/release/empleo-daemon"),
            cwd.appendingPathComponent(".build/debug/empleo-daemon"),
            cwd.appendingPathComponent(".build/arm64-apple-macosx/release/empleo-daemon"),
            cwd.appendingPathComponent(".build/arm64-apple-macosx/debug/empleo-daemon")
        ]
        for candidate in devCandidates where FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        return nil
    }

    public func fetchStatus() async -> DaemonStatusSnapshot {
        if let client = DaemonIPCClient.fromRuntimeFile(),
           let status = try? await client.fetchStatus() {
            return status
        }
        if let localEngine {
            return await localEngine.currentStatus()
        }
        return DaemonStatusSnapshot(state: .stopped)
    }

    public func fetchLogs() async -> [DaemonLogEntry] {
        if let client = DaemonIPCClient.fromRuntimeFile(),
           let logs = try? await client.fetchLogs() {
            return logs
        }
        if let localEngine {
            return await localEngine.recentLogs()
        }
        return readLogsFromDisk()
    }

    public func start(repository: EmpleoRepository, secretStore: SecretStore) async throws {
        if let client = DaemonIPCClient.fromRuntimeFile(),
           (try? await client.fetchStatus()) != nil {
            return
        }

        if let exeURL = Self.resolveDaemonExecutableURL() {
            let proc = Process()
            proc.executableURL = exeURL
            proc.arguments = []
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            self.localProcess = proc
            // Give daemon IPC server a moment to bind and write runtime file
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(150))
                if let client = DaemonIPCClient.fromRuntimeFile(),
                   (try? await client.fetchStatus()) != nil {
                    return
                }
            }
        }

        // In-process fallback when standalone binary is unavailable
        let aggregator = EmpleoPortals.PortalAggregator.makeDefault(secretStore: secretStore)
        let orchestrator = EmpleoAI.AIOrchestrator(repository: repository, secretStore: secretStore)
        let engine = DaemonEngine(repository: repository, aggregator: aggregator, orchestrator: orchestrator)
        self.localEngine = engine
        await engine.startScheduler(runImmediately: false)
    }

    public func pause() async throws {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            _ = try await client.pause()
        } else if let localEngine {
            await localEngine.pause()
        }
    }

    public func resume() async throws {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            _ = try await client.resume()
        } else if let localEngine {
            await localEngine.resume()
        }
    }

    public func runPassNow() async throws -> DaemonStatusSnapshot {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            return try await client.runNow()
        } else if let localEngine {
            return await localEngine.triggerPassNow()
        }
        throw NSError(domain: "DaemonProcessController", code: 1, userInfo: [NSLocalizedDescriptionKey: "El daemon no está iniciado."])
    }

    public func stop() async {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            _ = try? await client.stopDaemon()
        }
        if let localProcess, localProcess.isRunning {
            localProcess.terminate()
            self.localProcess = nil
        }
        if let localEngine {
            await localEngine.stop()
            self.localEngine = nil
        }
        try? FileManager.default.removeItem(at: AppPaths.daemonRuntimeURL)
    }

    public func restart(repository: EmpleoRepository, secretStore: SecretStore) async throws {
        await stop()
        try? await Task.sleep(for: .milliseconds(250))
        try await start(repository: repository, secretStore: secretStore)
    }

    private func readLogsFromDisk() -> [DaemonLogEntry] {
        guard let content = try? String(contentsOf: AppPaths.daemonLogURL, encoding: .utf8) else {
            return []
        }
        return content.components(separatedBy: .newlines)
            .filter { !$0.isEmpty }
            .suffix(200)
            .map { DaemonLogEntry(message: $0) }
    }
}
