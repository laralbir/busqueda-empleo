import AppKit
import EmpleoCore
import SwiftUI

enum OfferFilterTab: String, CaseIterable, Identifiable {
    case active = "Activas"
    case newOnly = "Nuevas"
    case seen = "Vistas"
    case applied = "Aplicadas"
    case rejected = "Rechazadas"
    case all = "Todas"

    var id: String { rawValue }
}

struct OffersView: View {
    @Bindable var appState: AppState
    @State private var selectedTab: OfferFilterTab = .active
    @State private var searchText: String = ""
    @State private var selectedOfferId: UUID?
    @State private var showManualImportSheet = false
    @State private var manualText = ""
    @State private var manualURL = ""

    private var filteredOffers: [JobOffer] {
        appState.offers.filter { offer in
            let tabOK: Bool
            switch selectedTab {
            case .active: tabOK = offer.status != .rejected
            case .newOnly: tabOK = offer.status == .new
            case .seen: tabOK = offer.isViewed && offer.status != .rejected
            case .applied: tabOK = offer.isApplied
            case .rejected: tabOK = offer.status == .rejected
            case .all: tabOK = true
            }
            guard tabOK else { return false }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return offer.title.localizedCaseInsensitiveContains(q)
                || offer.company.localizedCaseInsensitiveContains(q)
                || offer.location.localizedCaseInsensitiveContains(q)
        }
    }

    private var selectedOffer: JobOffer? {
        filteredOffers.first(where: { $0.id == selectedOfferId }) ?? filteredOffers.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Estado", selection: $selectedTab) {
                    ForEach(OfferFilterTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 520)

                TextField("Buscar por puesto, empresa o ciudad...", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                Button {
                    showManualImportSheet = true
                } label: {
                    Label("Importar", systemImage: "square.and.arrow.down")
                }

                Button {
                    Task { await appState.searchPortalsNow() }
                } label: {
                    Label("Buscar Portales", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isBusy)
            }
            .padding()

            Divider()

            HSplitView {
                List(filteredOffers, selection: $selectedOfferId) { offer in
                    OfferRowView(offer: offer)
                        .tag(offer.id)
                }
                .frame(minWidth: 340, maxWidth: 460)

                if let offer = selectedOffer {
                    OfferDetailView(appState: appState, offer: offer)
                } else {
                    ContentUnavailableView(
                        "Sin ofertas en esta vista",
                        systemImage: "briefcase",
                        description: Text("Pulsa 'Buscar Portales' o importa una oferta manualmente.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .sheet(isPresented: $showManualImportSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Importar oferta manualmente (LinkedIn, Indeed, Glassdoor, etc.)")
                    .font(.headline)
                TextField("URL de la oferta (opcional)", text: $manualURL)
                    .textFieldStyle(.roundedBorder)
                TextEditor(text: $manualText)
                    .font(.body)
                    .border(Color.secondary.opacity(0.3))
                    .frame(minHeight: 220)
                HStack {
                    Spacer()
                    Button("Cancelar") { showManualImportSheet = false }
                    Button("Importar") {
                        let txt = manualText
                        let url = manualURL
                        showManualImportSheet = false
                        manualText = ""
                        manualURL = ""
                        Task { await appState.importManualOffer(text: txt, urlString: url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .frame(width: 560, height: 380)
        }
    }
}

private struct OfferRowView: View {
    let offer: JobOffer

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(offer.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if let sem = offer.semanticScore {
                    Text("Sem \(Int(sem))%")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.teal.opacity(0.2))
                        .clipShape(Capsule())
                }
                if let score = offer.viabilityScore {
                    Text("IA \(Int(score))%")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(score >= 65 ? Color.green.opacity(0.2) : Color.orange.opacity(0.2))
                        .clipShape(Capsule())
                }
            }
            HStack(spacing: 4) {
                Text(offer.company)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("·")
                    .foregroundStyle(.secondary)
                Image(systemName: "mappin.and.ellipse")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(offer.displayLocation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Badge(text: offer.portal.displayName, color: .blue)
                Badge(text: offer.workMode.displayName, color: .purple)
                if offer.status == .rejected {
                    Badge(text: "Rechazada", color: .red)
                } else if offer.isApplied {
                    Badge(text: "Aplicada", color: .green)
                } else if offer.isViewed {
                    Badge(text: "Vista", color: .gray)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct OfferDetailView: View {
    @Bindable var appState: AppState
    let offer: JobOffer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(offer.title)
                            .font(.title2.bold())
                        Text(offer.company)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Label(offer.displayLocation, systemImage: "mappin.and.ellipse")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Abrir en Navegador") {
                        NSWorkspace.shared.open(offer.url)
                    }
                }

                HStack(spacing: 8) {
                    Button(offer.isViewed ? "Marcar No Vista" : "Marcar Vista") {
                        Task { await appState.toggleViewed(offer) }
                    }
                    Button(offer.isApplied ? "Desmarcar Aplicada" : "Marcar Aplicada") {
                        Task { await appState.toggleApplied(offer) }
                    }
                    if offer.status == .rejected {
                        Button("Restaurar Oferta") {
                            Task { await appState.restoreOffer(offer) }
                        }
                    } else {
                        Button("Rechazar Oferta") {
                            Task { await appState.rejectOffer(offer) }
                        }
                    }
                    Button("Banear Empresa", role: .destructive) {
                        Task { await appState.banCompany(named: offer.company) }
                    }
                }

                HStack(spacing: 8) {
                    Button("Analizar con IA") {
                        Task { await appState.analyzeOfferWithAI(offer) }
                    }
                    .disabled(appState.isBusy || offer.status == .rejected)

                    Button("Generar CV y Carta") {
                        Task { await appState.generateMaterialForOffer(offer) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appState.isBusy || offer.status == .rejected)

                    Button("Preparar Entrevista") {
                        Task { await appState.generateInterviewPrep(for: offer) }
                    }
                    .disabled(appState.isBusy || offer.status == .rejected)
                }

                if !offer.rejectionReasons.isEmpty {
                    GroupBox("Motivos de rechazo") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(offer.rejectionReasons, id: \.self) { reason in
                                Label(reason, systemImage: "xmark.octagon.fill")
                                    .foregroundStyle(.red)
                                    .font(.callout)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                GroupBox("Detalles de la vacante") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ciudad / Ubicación: \(locationDetailText)")
                            .bold()
                        Text("Portal: \(offer.portal.displayName) · Modalidad: \(offer.workMode.displayName)")
                        if offer.salaryMinEUR != nil || offer.salaryMaxEUR != nil {
                            Text("Salario EUR: \(offer.salaryMinEUR.map(String.init) ?? "?") – \(offer.salaryMaxEUR.map(String.init) ?? "?") (\(offer.salaryPeriod.rawValue))")
                        } else {
                            Text("Salario: No especificado")
                        }
                        if !offer.requiredLanguages.isEmpty {
                            Text("Idiomas: \(offer.requiredLanguages.map { "\($0.language) (\($0.minimumLevel.rawValue))" }.joined(separator: ", "))")
                        }
                        if let matchScore = offer.matchScore {
                            Text("Encaje criterios: \(Int(matchScore))%")
                        }
                        if let semanticScore = offer.semanticScore {
                            Text("Similitud semántica: \(Int(semanticScore))%")
                        }
                        if let summary = offer.aiViabilitySummary {
                            Divider()
                            Text("Análisis IA (\(Int(offer.viabilityScore ?? 0))%): \(summary)")
                                .font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("Descripción") {
                    Text(offer.description.isEmpty ? "Sin descripción adicional." : offer.description)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
    }

    private var locationDetailText: String {
        let base = offer.displayLocation
        let origin = appState.criteria.locationQuery?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !origin.isEmpty,
              let dist = SpainGeoDatabase.distanceKm(from: origin, to: offer.displayLocation) else {
            return base
        }
        return "\(base) · a \(Int(dist.rounded())) km de \(origin)"
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
