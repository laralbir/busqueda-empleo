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
                        Text("Entrevista").tag(3)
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
                        case 2:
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

                                GroupBox("Aplicación Asistida (Cola de Confirmación)") {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Button("Preparar Borrador con PDF ATS") {
                                            Task { await appState.prepareAssistedDraft(for: material) }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .disabled(appState.isBusy)

                                        if let draft = appState.applicationDrafts.first(where: { $0.offerId == material.offerId }) {
                                            Text("Estado del borrador: \(draft.status.displayName)")
                                                .font(.subheadline.bold())
                                            Text("PDF adjunto: \(draft.attachmentPDFPath)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            HStack(spacing: 10) {
                                                Button("Abrir Borrador Email (mailto:)") {
                                                    appState.openEmailDraft(draft)
                                                }
                                                if draft.infoJobsOfferId != nil && draft.status != .sent {
                                                    Button("Enviar por API InfoJobs (OAuth2)") {
                                                        Task { await appState.submitInfoJobsDraft(draft) }
                                                    }
                                                    .disabled(draft.riskAssessment.riskLevel == .prohibited || draft.riskAssessment.riskLevel == .high || appState.isBusy)
                                                }
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        default:
                            interviewTabView(for: material)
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

    @ViewBuilder
    private func interviewTabView(for material: GeneratedApplicationMaterial) -> some View {
        if let guide = appState.interviewPreps.first(where: { $0.offerId == material.offerId }) {
            VStack(alignment: .leading, spacing: 12) {
                GroupBox("Enfoque de la entrevista · \(guide.modelUsed)") {
                    Text(guide.roleSummary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !guide.technicalQuestions.isEmpty {
                    GroupBox("Preguntas Técnicas (\(guide.technicalQuestions.count))") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(guide.technicalQuestions) { qa in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("[\(qa.category)] \(qa.question)")
                                        .font(.headline)
                                    Text("Enfoque sugerido: \(qa.suggestedAnswer)")
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                                Divider()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if !guide.behavioralQuestions.isEmpty {
                    GroupBox("Preguntas Conductuales STAR (\(guide.behavioralQuestions.count))") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(guide.behavioralQuestions) { qa in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("[\(qa.category)] \(qa.question)")
                                        .font(.headline)
                                    Text("Enfoque sugerido: \(qa.suggestedAnswer)")
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                                Divider()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if !guide.questionsToAskCompany.isEmpty {
                    GroupBox("Preguntas inteligentes para hacer a la empresa") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(guide.questionsToAskCompany, id: \.self) { q in
                                Text("• \(q)")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if !guide.gapMitigationTips.isEmpty {
                    GroupBox("Mitigación de brechas") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(guide.gapMitigationTips, id: \.self) { tip in
                                Text("• \(tip)")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if !guide.salaryNegotiationTips.isEmpty {
                    GroupBox("Negociación salarial (EUR)") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(guide.salaryNegotiationTips, id: \.self) { tip in
                                Text("• \(tip)")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .textSelection(.enabled)
        } else {
            VStack(spacing: 12) {
                Text("Aún no se ha generado la guía de entrevista para esta vacante.")
                    .foregroundStyle(.secondary)
                if let offer = appState.offers.first(where: { $0.id == material.offerId }) {
                    Button("Generar Guía de Entrevista") {
                        Task { await appState.generateInterviewPrep(for: offer) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appState.isBusy)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200)
        }
    }
}
