import AppKit
import EmpleoCore
import SwiftUI

struct UpdatesView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Actualizaciones desde GitHub Releases")
                    .font(.title2.bold())
                Spacer()
                Button("Buscar Actualizaciones") {
                    Task { await appState.checkUpdates() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isBusy)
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

            Spacer()
        }
        .padding()
    }
}
