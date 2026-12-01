import EmpleoAI
import EmpleoCore
import EmpleoPortals
import EmpleoStorage
import Foundation

@MainActor
public final class DaemonProcessController {
    private var fallbackEngine: DaemonEngine?

    public init() {}

    nonisolated public static func resolveDaemonExecutableURL() -> URL? {
        if let bundleMacOS = Bundle.main.executableURL?.deletingLastPathComponent() {
            let candidate = bundleMacOS.appendingPathComponent("empleo-daemon")
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let devCandidates = [
            cwd.appendingPathComponent(".build/debug/empleo-daemon"),
            cwd.appendingPathComponent(".build/release/empleo-daemon"),
            cwd.appendingPathComponent(".build/arm64-apple-macosx/debug/empleo-daemon"),
            cwd.appendingPathComponent(".build/arm64-apple-macosx/release/empleo-daemon")
        ]
        for candidate in devCandidates where FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        return nil
    }

    /// Launches `empleo-daemon` in a completely detached session so it survives closing the GUI (`Cmd+Q`).
    nonisolated public static func launchDetachedDaemon(
        executableURL: URL,
        dataDirectory: URL = AppPaths.applicationSupportDirectory,
        runtimeURL: URL = AppPaths.daemonRuntimeURL,
        logURL: URL = AppPaths.daemonLogURL,
        port: UInt16 = 0
    ) async throws -> Int32 {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: runtimeURL)

        let shellCmd = """
        nohup "$1" --data-dir "$2" --port "$3" >> "$4" 2>&1 < /dev/null &
        """
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = ["-c", shellCmd, "sh", executableURL.path, dataDirectory.path, String(port), logURL.path]
        launcher.standardInput = FileHandle.nullDevice
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        try launcher.run()
        launcher.waitUntilExit()

        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(150))
            if let data = try? Data(contentsOf: runtimeURL) {
                let dec = JSONDecoder()
                dec.dateDecodingStrategy = .iso8601
                if let info = try? dec.decode(DaemonRuntimeInfo.self, from: data),
                   kill(info.pid, 0) == 0 {
                    return info.pid
                }
            }
        }
        throw NSError(domain: "DaemonProcessController", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "No se pudo confirmar el arranque del daemon independiente."
        ])
    }

    public func fetchStatus() async -> DaemonStatusSnapshot {
        if let client = DaemonIPCClient.fromRuntimeFile(),
           let status = try? await client.fetchStatus() {
            return status
        }
        if let fallbackEngine {
            return await fallbackEngine.currentStatus()
        }
        return DaemonStatusSnapshot(state: .stopped)
    }

    public func fetchLogs() async -> [DaemonLogEntry] {
        if let client = DaemonIPCClient.fromRuntimeFile(),
           let logs = try? await client.fetchLogs() {
            return logs
        }
        if let fallbackEngine {
            return await fallbackEngine.recentLogs()
        }
        return readLogsFromDisk()
    }

    public func start(repository: EmpleoRepository, secretStore: SecretStore) async throws {
        if let client = DaemonIPCClient.fromRuntimeFile(),
           (try? await client.fetchStatus()) != nil {
            return
        }

        if let exeURL = Self.resolveDaemonExecutableURL() {
            if LaunchAgentManager.isInstalled() {
                try LaunchAgentManager.install(daemonExecutablePath: exeURL.path)
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(150))
                    if let client = DaemonIPCClient.fromRuntimeFile(),
                       (try? await client.fetchStatus()) != nil {
                        return
                    }
                }
            }
            _ = try await Self.launchDetachedDaemon(executableURL: exeURL)
            return
        }

        // Fallback only when standalone binary is unavailable
        let portalSettings = (try? await repository.loadPortalSettings()) ?? PortalSettings.defaults
        let mcpServers = (try? await repository.listMCPPortalServers()) ?? []
        let aggregator = PortalAggregator.makeDefault(secretStore: secretStore, portalSettings: portalSettings, mcpServers: mcpServers)
        let orchestrator = AIOrchestrator(repository: repository, secretStore: secretStore)
        let engine = DaemonEngine(
            repository: repository,
            aggregator: aggregator,
            orchestrator: orchestrator,
            notificationDeliverer: MacOSNotificationDeliverer()
        )
        self.fallbackEngine = engine
        await engine.startScheduler(runImmediately: false)
    }

    public func pause() async throws {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            _ = try await client.pause()
        } else if let fallbackEngine {
            await fallbackEngine.pause()
        }
    }

    public func resume() async throws {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            _ = try await client.resume()
        } else if let fallbackEngine {
            await fallbackEngine.resume()
        }
    }

    public func runPassNow() async throws -> DaemonStatusSnapshot {
        if let client = DaemonIPCClient.fromRuntimeFile() {
            return try await client.runNow()
        } else if let fallbackEngine {
            return await fallbackEngine.triggerPassNow()
        }
        throw NSError(domain: "DaemonProcessController", code: 1, userInfo: [NSLocalizedDescriptionKey: "El daemon no está iniciado."])
    }

    public func stop() async {
        let runtimePID = readRuntimePID()
        if let client = DaemonIPCClient.fromRuntimeFile() {
            _ = try? await client.stopDaemon()
        }
        if let pid = runtimePID {
            for _ in 0..<15 {
                if kill(pid, 0) != 0 { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if kill(pid, 0) == 0 {
                kill(pid, SIGTERM)
            }
        }
        if let fallbackEngine {
            await fallbackEngine.stop()
            self.fallbackEngine = nil
        }
        try? FileManager.default.removeItem(at: AppPaths.daemonRuntimeURL)
    }

    public func restart(repository: EmpleoRepository, secretStore: SecretStore) async throws {
        await stop()
        try? await Task.sleep(for: .milliseconds(250))
        try await start(repository: repository, secretStore: secretStore)
    }

    private func readRuntimePID() -> Int32? {
        guard let data = try? Data(contentsOf: AppPaths.daemonRuntimeURL) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(DaemonRuntimeInfo.self, from: data))?.pid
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
