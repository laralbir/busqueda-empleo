import EmpleoCore
import SwiftUI

struct ActivityLogView: View {
    @Bindable var appState: AppState
    @State private var selectedLevel: ActivityLogLevel? = nil
    @State private var selectedCategory: ActivityLogCategory? = nil
    @State private var searchText: String = ""

    private var filteredLogs: [ActivityLogEntry] {
        appState.activityLogs.filter { entry in
            if let selectedLevel, entry.level != selectedLevel { return false }
            if let selectedCategory, entry.category != selectedCategory { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return entry.action.localizedCaseInsensitiveContains(q)
                || entry.message.localizedCaseInsensitiveContains(q)
                || entry.source.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Registro de Acciones y Errores")
                    .font(.title2.bold())
                Spacer()
                Button {
                    Task { await appState.reloadAll() }
                } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }
                Button {
                    appState.exportActivityLogs()
                } label: {
                    Label("Exportar .log", systemImage: "square.and.arrow.up")
                }
                .disabled(appState.activityLogs.isEmpty)
                Button(role: .destructive) {
                    Task { await appState.clearActivityLogs() }
                } label: {
                    Label("Limpiar", systemImage: "trash")
                }
                .disabled(appState.activityLogs.isEmpty)
            }
            .padding()

            HStack(spacing: 12) {
                Picker("Nivel", selection: $selectedLevel) {
                    Text("Todos").tag(ActivityLogLevel?.none)
                    ForEach(ActivityLogLevel.allCases) { level in
                        Text(level.displayName).tag(ActivityLogLevel?.some(level))
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)

                Picker("Categoría", selection: $selectedCategory) {
                    Text("Todas las categorías").tag(ActivityLogCategory?.none)
                    ForEach(ActivityLogCategory.allCases) { cat in
                        Text(cat.displayName).tag(ActivityLogCategory?.some(cat))
                    }
                }
                .frame(maxWidth: 210)

                TextField("Filtrar por acción, portal, modelo o error...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal)
            .padding(.bottom, 10)

            Divider()

            if filteredLogs.isEmpty {
                ContentUnavailableView(
                    "Sin eventos en el registro",
                    systemImage: "list.bullet.rectangle.portrait",
                    description: Text("Las acciones, avisos de portales, tests de IA y errores aparecerán aquí.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredLogs) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: iconName(for: entry.level))
                            .foregroundStyle(color(for: entry.level))
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.action)
                                    .font(.headline)
                                Text("[\(entry.source) · \(entry.category.displayName)]")
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(color(for: entry.level).opacity(0.14))
                                    .foregroundStyle(color(for: entry.level))
                                    .clipShape(Capsule())
                                Spacer()
                                Text(entry.timestamp, format: .dateTime.day().month().hour().minute().second())
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(entry.message)
                                .font(.callout)
                                .textSelection(.enabled)
                                .foregroundStyle(entry.level == .error ? .primary : .secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func iconName(for level: ActivityLogLevel) -> String {
        switch level {
        case .info: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func color(for level: ActivityLogLevel) -> Color {
        switch level {
        case .info: return .blue
        case .warning: return .orange
        case .error: return .red
        }
    }
}
