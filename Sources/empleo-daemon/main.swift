import EmpleoAI
import EmpleoCore
import EmpleoDaemonCore
import EmpleoPortals
import EmpleoStorage
import Foundation

@main
struct EmpleoDaemonCLI {
    static func main() async {
        let args = CommandLine.arguments
        if args.contains("--version") || args.contains("-v") {
            print(AppVersion.current)
            return
        }
        if args.contains("--help") || args.contains("-h") {
            print("""
            empleo-daemon \(AppVersion.current)
            Uso:
              empleo-daemon [--port <puerto>] [--once] [--version] [--help]
            """)
            return
        }

        var port: UInt16 = 0
        if let idx = args.firstIndex(of: "--port"), idx + 1 < args.count, let parsed = UInt16(args[idx + 1]) {
            port = parsed
        }
        let runOnce = args.contains("--once")

        do {
            try AppPaths.ensureDirectoriesExist()
            let repository = try await EmpleoRepository()
            let secretStore = KeychainSecretStore()
            let aggregator = PortalAggregator.makeDefault(secretStore: secretStore)
            let orchestrator = AIOrchestrator(repository: repository, secretStore: secretStore)
            let engine = DaemonEngine(repository: repository, aggregator: aggregator, orchestrator: orchestrator)

            if runOnce {
                let status = await engine.triggerPassNow()
                print("Pasada completada: \(status.lastPassNewOffers) nuevas, \(status.lastPassRejectedOffers) rechazadas, \(status.lastPassAnalyzedOffers) analizadas.")
                return
            }

            let server = DaemonHTTPServer(engine: engine) {
                exit(0)
            }
            let boundPort = try await server.start(port: port)
            print("empleo-daemon escuchando IPC local en 127.0.0.1:\(boundPort)")

            await engine.startScheduler(runImmediately: false)

            // Keep alive until stopped or terminated
            while true {
                try? await Task.sleep(for: .seconds(60))
            }
        } catch {
            fputs("Error iniciando empleo-daemon: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
