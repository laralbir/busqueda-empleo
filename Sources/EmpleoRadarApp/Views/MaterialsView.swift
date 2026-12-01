import EmpleoCore
import SwiftUI

struct MaterialsView: View {
    @Bindable var appState: AppState
    @State private var selectedMaterialId: UUID?
    @State private var activeTab: Int = 0

    private var selectedMaterial: GeneratedApplicationMaterial? {
        appState.materials.first(where: { $0.id == selectedMaterialId }) ?? appState.materials.first
    }

    var body: some View {
        HSplitView {
            List(appState.materials, selection: $selectedMaterialId) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.offerTitle)
                        .font(.headline)
                    Text("\(item.company) · Modelo: \(item.modelUsed)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Riesgo auto-apply: \(item.autoApplyAssessment.riskLevel.displayName)")
                        .font(.caption2)
                        .foregroundStyle(item.autoApplyAssessment.riskLevel == .low ? .green : .orange)
                }
                .padding(.vertical, 4)
                .tag(item.id)
            }
            .frame(minWidth: 300, maxWidth: 380)

            if let material = selectedMaterial {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(material.offerTitle).font(.title2.bold())
                            Text(material.company).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Exportar PDF ATS") {
                            appState.exportMaterialPDF(material)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Markdown") {
                            appState.exportMaterialText(material, asHTML: false)
                        }
                        Button("HTML") {
                            appState.exportMaterialText(material, asHTML: true)
                        }
                    }

                    Picker("Vista", selection: $activeTab) {
                        Text("CV Adaptado").tag(0)
                        Text("Carta de Presentación").tag(1)
                        Text("ATS & Auto-Apply").tag(2)
                    }
                    .pickerStyle(.segmented)

                    ScrollView {
                        switch activeTab {
                        case 0:
                            Text(material.markdownCV)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        case 1:
                            Text(material.coverLetter)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        default:
                            VStack(alignment: .leading, spacing: 10) {
                                GroupBox("Keywords ATS incluidas") {
                                    Text(material.tailoredCV.atsKeywordsIncluded.joined(separator: ", "))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                GroupBox("Evaluación Auto-Aplicación: \(material.autoApplyAssessment.riskLevel.displayName)") {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Apto para envío automático: \(material.autoApplyAssessment.canAutoApply ? "Sí" : "No")")
                                            .bold()
                                        Text("Acción recomendada: \(material.autoApplyAssessment.recommendedAction)")
                                        ForEach(material.autoApplyAssessment.reasons, id: \.self) { r in
                                            Text("• \(r)")
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                .padding()
            } else {
                ContentUnavailableView(
                    "Sin materiales generados",
                    systemImage: "doc.text",
                    description: Text("Selecciona una oferta y pulsa 'Generar CV y Carta'.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
