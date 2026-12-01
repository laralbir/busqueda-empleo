import AppKit
import EmpleoCore
import SwiftUI
import UniformTypeIdentifiers

struct UpdatesView: View {
    @Bindable var appState: AppState
    @State private var includeOffersInBackup = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Backup y Actualizaciones")
                        .font(.title2.bold())
                    Spacer()
                    Button("Buscar Actualizaciones") {
                        Task { await appState.checkUpdates() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appState.isBusy)
                }

                GroupBox("Copia de Seguridad (Configuración, Perfil/CV y Materiales)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Exporta o restaura tu perfil y CV, horario de contacto, criterios, reglas de rechazo, empresas baneadas, portales, servidores MCP, modelos IA, roles y configuración del daemon.")
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        Toggle("Incluir ofertas, CVs adaptados y guías de entrevista", isOn: $includeOffersInBackup)

                        HStack(spacing: 10) {
                            Button {
                                presentExportPanel()
                            } label: {
                                Label("Exportar Backup…", systemImage: "square.and.arrow.down")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(appState.isBusy)

                            Button {
                                Task { await appState.exportQuickBackup(includeOffersAndMaterials: includeOffersInBackup) }
                            } label: {
                                Label("Backup Rápido", systemImage: "bolt.horizontal.circle")
                            }
                            .disabled(appState.isBusy)

                            Button {
                                presentRestorePanel()
                            } label: {
                                Label("Restaurar Backup…", systemImage: "arrow.counterclockwise.circle")
                            }
                            .disabled(appState.isBusy)
                        }

                        Text("Seguridad: las API Keys y credenciales de macOS Keychain nunca se exportan en texto plano dentro del archivo JSON.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }

                GroupBox("Versión Instalada") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("EmpleoRadar v\(AppVersion.current)")
                            .font(.headline)
                        Text("Repositorio: https://github.com/\(AppVersion.githubOwner)/\(AppVersion.githubRepo)/releases")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }

                if let check = appState.updateCheck {
                    GroupBox(check.hasUpdate ? "Nueva versión disponible: v\(check.latestVersion)" : "Tienes la última versión") {
                        VStack(alignment: .leading, spacing: 10) {
                            if let release = check.release {
                                Text(release.name).font(.headline)
                                ScrollView {
                                    Text(release.body.isEmpty ? "Sin notas de publicación." : release.body)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 240)

                                HStack {
                                    Button("Abrir Release en GitHub") {
                                        NSWorkspace.shared.open(release.htmlURL)
                                    }
                                    if check.hasUpdate && release.zipAssetURL != nil {
                                        Button("Descargar e Instalar (Verificado SHA-256)") {
                                            Task { await appState.installLatestUpdate() }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .disabled(appState.isBusy)
                                    }
                                }
                            } else {
                                Text("No se encontraron releases publicados aún.")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }
                }
            }
            .padding()
        }
    }

    private func presentExportPanel() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let panel = NSSavePanel()
        panel.title = "Exportar copia de seguridad de EmpleoRadar"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "EmpleoRadar-Backup-\(formatter.string(from: Date())).json"
        if panel.runModal() == .OK, let url = panel.url {
            let includeOffers = includeOffersInBackup
            Task { await appState.exportBackup(to: url, includeOffersAndMaterials: includeOffers) }
        }
    }

    private func presentRestorePanel() {
        let panel = NSOpenPanel()
        panel.title = "Seleccionar archivo de backup de EmpleoRadar"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            let includeOffers = includeOffersInBackup
            Task { await appState.restoreBackup(from: url, restoreOffersAndMaterials: includeOffers) }
        }
    }
}
