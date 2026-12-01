import AppKit
import EmpleoCore
import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case offers = "Ofertas"
    case materials = "CVs y Cartas"
    case profile = "Perfil"
    case criteria = "Criterios y Portales"
    case aiModels = "Modelos IA"
    case daemon = "Daemon"
    case logs = "Registro"
    case updates = "Backup y Updates"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .offers: return "briefcase.fill"
        case .materials: return "doc.text.fill"
        case .profile: return "person.crop.circle.fill"
        case .criteria: return "slider.horizontal.3"
        case .aiModels: return "cpu.fill"
        case .daemon: return "bolt.circle.fill"
        case .logs: return "list.bullet.rectangle.portrait"
        case .updates: return "arrow.down.circle.fill"
        }
    }
}

@main
struct EmpleoRadarApp: App {
    @State private var appState = AppState()
    @State private var selectedSection: SidebarSection = .offers
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup(id: "main") {
            MainContentView(appState: appState, selectedSection: $selectedSection)
                .frame(minWidth: 1120, minHeight: 740)
                .task {
                    await appState.bootstrap()
                }
        }

        MenuBarExtra("EmpleoRadar", systemImage: menuBarIcon) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Daemon: \(appState.daemonStatus.state.displayName)")
                    .font(.headline)
                Text("Ofertas nuevas: \(appState.offers.filter { $0.status == .new }.count)")
                    .font(.caption)
                Divider()
                if appState.daemonStatus.state == .stopped {
                    Button("Iniciar Daemon") {
                        Task { await appState.startDaemon() }
                    }
                } else {
                    if appState.daemonStatus.state == .paused {
                        Button("Reanudar Daemon") {
                            Task { await appState.resumeDaemon() }
                        }
                    } else {
                        Button("Pausar Daemon") {
                            Task { await appState.pauseDaemon() }
                        }
                    }
                    Button("Reiniciar Daemon") {
                        Task { await appState.restartDaemon() }
                    }
                    Button("Detener Daemon") {
                        Task { await appState.stopDaemon() }
                    }
                    Button("Ejecutar Pasada Ahora") {
                        Task { await appState.runDaemonPassNow() }
                    }
                }
                Divider()
                Button("Abrir EmpleoRadar") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                Button("Salir") {
                    NSApp.terminate(nil)
                }
            }
            .padding(6)
        }
    }

    private var menuBarIcon: String {
        switch appState.daemonStatus.state {
        case .running, .runningPass: return "briefcase.fill"
        case .paused: return "pause.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .stopped: return "briefcase"
        }
    }
}

struct MainContentView: View {
    @Bindable var appState: AppState
    @Binding var selectedSection: SidebarSection

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $selectedSection) { section in
                Label(section.rawValue, systemImage: section.systemImage)
                    .tag(section)
            }
            .navigationTitle("EmpleoRadar \(AppVersion.current)")
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 8, height: 8)
                        Text("Daemon: \(appState.daemonStatus.state.displayName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("Tokens nube hoy: \(appState.tokenSummary.dailyCloudTokens)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
            }
        } detail: {
            VStack(spacing: 0) {
                if let banner = appState.statusBanner {
                    BannerStrip(text: banner, isError: false) { appState.statusBanner = nil }
                }
                if let err = appState.errorBanner {
                    BannerStrip(text: err, isError: true) { appState.errorBanner = nil }
                }

                Group {
                    switch selectedSection {
                    case .offers:
                        OffersView(appState: appState)
                    case .materials:
                        MaterialsView(appState: appState)
                    case .profile:
                        ProfileView(appState: appState)
                    case .criteria:
                        CriteriaAndPortalsView(appState: appState)
                    case .aiModels:
                        AIModelsView(appState: appState)
                    case .daemon:
                        DaemonView(appState: appState)
                    case .logs:
                        ActivityLogView(appState: appState)
                    case .updates:
                        UpdatesView(appState: appState)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var statusColor: Color {
        switch appState.daemonStatus.state {
        case .running, .runningPass: return .green
        case .paused: return .orange
        case .error: return .red
        case .stopped: return .gray
        }
    }
}

private struct BannerStrip: View {
    let text: String
    let isError: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            Text(text)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button("Cerrar", action: onDismiss)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isError ? Color.red.opacity(0.15) : Color.green.opacity(0.15))
    }
}
