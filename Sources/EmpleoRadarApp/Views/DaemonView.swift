import EmpleoCore
import SwiftUI

struct DaemonView: View {
    @Bindable var appState: AppState
    @State private var newFixedTime = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Control del Daemon y Planificación")
                        .font(.title2.bold())
                    Spacer()
                    Button("Guardar Planificación") {
                        Task { await appState.saveDaemonConfig() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox("Estado y Acciones") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
                            Text("Estado actual: \(appState.daemonStatus.state.displayName)")
                                .font(.headline)
                            if let pid = appState.daemonStatus.pid {
                                Text("PID: \(pid)").foregroundStyle(.secondary)
                            }
                            if let last = appState.daemonStatus.lastRunAt {
                                Text("Última pasada: \(last.formatted(date: .abbreviated, time: .shortened))")
                            }
                            if let next = appState.daemonStatus.nextRunAt {
                                Text("Próxima: \(next.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }

                        HStack(spacing: 10) {
                            Button("Iniciar") { Task { await appState.startDaemon() } }
                                .disabled(appState.daemonStatus.state != .stopped)
                            Button("Pausar") { Task { await appState.pauseDaemon() } }
                                .disabled(appState.daemonStatus.state != .running)
                            Button("Reanudar") { Task { await appState.resumeDaemon() } }
                                .disabled(appState.daemonStatus.state != .paused)
                            Button("Reiniciar") { Task { await appState.restartDaemon() } }
                            Button("Parar", role: .destructive) { Task { await appState.stopDaemon() } }
                                .disabled(appState.daemonStatus.state == .stopped)
                            Spacer()
                            Button("Ejecutar Pasada Ahora") { Task { await appState.runDaemonPassNow() } }
                                .buttonStyle(.borderedProminent)
                                .disabled(appState.daemonStatus.state == .stopped || appState.isBusy)
                        }

                        Toggle("Arrancar automáticamente al iniciar sesión en macOS (LaunchAgent)", isOn: Binding(
                            get: { appState.launchAgentInstalled },
                            set: { appState.toggleLaunchAgent(enabled: $0) }
                        ))
                    }
                    .padding(6)
                }

                GroupBox("Configuración del Planificador") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Modo de planificación", selection: $appState.daemonConfig.scheduleMode) {
                            Text("Intervalo periódico").tag(DaemonScheduleMode.interval)
                            Text("Horas fijas del día").tag(DaemonScheduleMode.fixedTimes)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 420)

                        if appState.daemonConfig.scheduleMode == .interval {
                            HStack {
                                Text("Cada cuántos minutos:")
                                Stepper("\(appState.daemonConfig.intervalMinutes) min", value: $appState.daemonConfig.intervalMinutes, in: 5...1440, step: 15)
                                    .frame(width: 180)
                            }
                        } else {
                            HStack {
                                DatePicker("Añadir hora:", selection: $newFixedTime, displayedComponents: .hourAndMinute)
                                    .frame(width: 180)
                                Button("Añadir Hora") {
                                    let comps = Calendar.current.dateComponents([.hour, .minute], from: newFixedTime)
                                    let item = DailyScheduleTime(hour: comps.hour ?? 9, minute: comps.minute ?? 0)
                                    if !appState.daemonConfig.fixedTimes.contains(item) {
                                        appState.daemonConfig.fixedTimes.append(item)
                                    }
                                }
                            }
                            HStack(spacing: 8) {
                                ForEach(appState.daemonConfig.fixedTimes) { t in
                                    HStack(spacing: 4) {
                                        Text(t.formatted)
                                        Button("×") {
                                            appState.daemonConfig.fixedTimes.removeAll { $0 == t }
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.accentColor.opacity(0.15))
                                    .clipShape(Capsule())
                                }
                            }
                        }

                        Divider()
                        Toggle("Analizar automáticamente ofertas compatibles con IA", isOn: $appState.daemonConfig.autoAnalyzeWithAI)
                        Toggle("Generar CV y Carta automáticamente para ofertas viables", isOn: $appState.daemonConfig.autoGenerateMaterials)
                        Toggle("Permitir auto-aplicación en ofertas de riesgo Bajo (API oficial/email)", isOn: $appState.daemonConfig.autoApplyPolicy.enabled)
                        Divider()
                        Toggle("Notificaciones nativas macOS para ofertas de alta viabilidad", isOn: $appState.daemonConfig.notifyOnHighViability)
                        if appState.daemonConfig.notifyOnHighViability {
                            HStack {
                                Text("Umbral de viabilidad para notificar: \(Int(appState.daemonConfig.highViabilityNotificationThreshold))%")
                                Slider(value: $appState.daemonConfig.highViabilityNotificationThreshold, in: 50...95, step: 5)
                            }
                        }
                        Text("El daemon corre de forma independiente y continúa activo aunque cierres esta ventana o salgas de la aplicación gráfica.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                }

                GroupBox("Logs en Vivo del Daemon") {
                    VStack(alignment: .leading) {
                        HStack {
                            Spacer()
                            Button("Refrescar Logs") {
                                Task { await appState.reloadAll() }
                            }
                        }
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(appState.daemonLogs.reversed()) { log in
                                    Text("[\(log.level)] \(log.message)")
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .frame(minHeight: 180)
                    }
                    .padding(4)
                }
            }
            .padding()
        }
    }
}
