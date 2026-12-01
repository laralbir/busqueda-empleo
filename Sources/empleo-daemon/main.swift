import Darwin
import EmpleoAI
import EmpleoCore
import EmpleoDaemonCore
import EmpleoPortals
import EmpleoStorage
import Foundation

@main
struct EmpleoDaemonCLI {
    static func main() async {
        // Detach cleanly from terminal/GUI hangup signals so daemon survives GUI exit
        signal(SIGHUP, SIG_IGN)

        let args = CommandLine.arguments
        if args.contains("--version") || args.contains("-v") {
            print(AppVersion.current)
            return
        }
        if args.contains("--help") || args.contains("-h") {
            print("""
            empleo-daemon \(AppVersion.current)
            Uso:
              empleo-daemon [--port <puerto>] [--data-dir <ruta>] [--once] [--version] [--help]
            """)
            return
        }

        var port: UInt16 = 0
        if let idx = args.firstIndex(of: "--port"), idx + 1 < args.count, let parsed = UInt16(args[idx + 1]) {
            port = parsed
        }
        var customDataDir: URL?
        if let idx = args.firstIndex(of: "--data-dir"), idx + 1 < args.count {
            customDataDir = URL(fileURLWithPath: args[idx + 1], isDirectory: true)
        }
        let runOnce = args.contains("--once")

        let dataDir = customDataDir ?? AppPaths.applicationSupportDirectory
        let dbURL = dataDir.appendingPathComponent("empleoradar.sqlite")
        let runtimeURL = dataDir.appendingPathComponent("daemon-runtime.json")
        let logURL = dataDir.appendingPathComponent("daemon.log")

        do {
            try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
            let repository = try await EmpleoRepository(databaseURL: dbURL)
            let secretStore = KeychainSecretStore()
            let portalSettings = try await repository.loadPortalSettings()
            let mcpServers = try await repository.listMCPPortalServers()
            let aggregator = PortalAggregator.makeDefault(
                secretStore: secretStore,
                portalSettings: portalSettings,
                mcpServers: mcpServers
            )
            let orchestrator = AIOrchestrator(repository: repository, secretStore: secretStore)
            let engine = DaemonEngine(
                repository: repository,
                aggregator: aggregator,
                orchestrator: orchestrator,
                logFileURL: logURL,
                notificationDeliverer: MacOSNotificationDeliverer()
            )

            if runOnce {
                let status = await engine.triggerPassNow()
                print("Pasada completada: \(status.lastPassNewOffers) nuevas, \(status.lastPassRejectedOffers) rechazadas, \(status.lastPassAnalyzedOffers) analizadas.")
                return
            }

            let server = DaemonHTTPServer(engine: engine, runtimeFileURL: runtimeURL) {
                try? await Task.sleep(for: .milliseconds(150))
                exit(0)
            }
            let boundPort = try await server.start(port: port)
            print("empleo-daemon escuchando IPC local en 127.0.0.1:\(boundPort)")

            await engine.startScheduler(runImmediately: false)

            while true {
                try? await Task.sleep(for: .seconds(60))
            }
        } catch {
            fputs("Error iniciando empleo-daemon: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
