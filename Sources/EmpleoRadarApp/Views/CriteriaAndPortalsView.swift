import EmpleoCore
import EmpleoPortals
import SwiftUI

struct CriteriaAndPortalsView: View {
    @Bindable var appState: AppState
    @State private var rolesCSV = ""
    @State private var reqKeywordsCSV = ""
    @State private var benefitsCSV = ""
    @State private var rejectedRolesCSV = ""
    @State private var rejectedKeywordsCSV = ""
    @State private var rejectedLocationsCSV = ""

    @State private var newExcludedLangName = "Alemán"
    @State private var newExcludedLangHasThreshold = false
    @State private var newExcludedLangThreshold: LanguageLevel = .b2

    @State private var newBannedCompany = ""
    @State private var infoJobsId = ""
    @State private var infoJobsSecret = ""
    @State private var infoJobsOAuthToken = ""
    @State private var adzunaId = ""
    @State private var adzunaKey = ""
    @State private var joobleKey = ""

    @State private var showAddMCPSheet = false
    @State private var mcpName = ""
    @State private var mcpTransport: MCPTransportType = .streamableHTTP
    @State private var mcpEndpoint = "https://"
    @State private var mcpCommand = "/usr/bin/env"
    @State private var mcpArgs = "npx, -y, adzuna-mcp"
    @State private var mcpToolName = "search_jobs"
    @State private var mcpToken = ""
    @State private var discoveredMCPTools: [MCPToolDescriptor] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Criterios de Búsqueda, Rechazo y Portales de España")
                        .font(.title2.bold())
                    Spacer()
                    Button("Reevaluar Ofertas") {
                        Task {
                            syncFieldsToModel()
                            await appState.saveCriteriaAndPortals()
                            await appState.reevaluateAllOffersWithRules()
                        }
                    }
                    Button("Guardar Todo") {
                        Task {
                            syncFieldsToModel()
                            await saveSecrets()
                            await appState.saveCriteriaAndPortals()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox("Criterios Positivos de Búsqueda") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Puestos / cargos objetivo (separados por comas)", text: $rolesCSV)
                        TextField("Palabras clave obligatorias (separadas por comas)", text: $reqKeywordsCSV)
                        TextField("Beneficios deseados (ej. Seguro médico, Horario flexible)", text: $benefitsCSV)

                        HStack {
                            Text("Salario mínimo EUR:")
                            TextField("45000", value: $appState.criteria.minSalaryEUR, format: .number)
                                .frame(width: 100)
                            Text("Máximo EUR:")
                            TextField("90000", value: $appState.criteria.maxSalaryEUR, format: .number)
                                .frame(width: 100)
                            Toggle("Incluir sin salario publicado", isOn: $appState.criteria.includeUnknownSalary)
                        }

                        HStack {
                            Text("Ubicación España:")
                            TextField("Madrid", text: Binding(
                                get: { appState.criteria.locationQuery ?? "" },
                                set: { appState.criteria.locationQuery = $0.isEmpty ? nil : $0 }
                            ))
                            .frame(width: 180)
                            Text("Radio: \(Int(appState.criteria.radiusKm)) km")
                            Slider(value: $appState.criteria.radiusKm, in: 5...250, step: 5)
                        }

                        HStack(spacing: 16) {
                            Text("Modalidades aceptadas:")
                            workModeToggle("Remoto", mode: .remote, set: $appState.criteria.allowedWorkModes)
                            workModeToggle("Híbrido", mode: .hybrid, set: $appState.criteria.allowedWorkModes)
                            workModeToggle("Presencial", mode: .onsite, set: $appState.criteria.allowedWorkModes)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .padding(6)
                }

                GroupBox("Reglas de Rechazo Automático (0 tokens IA)") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Cargos / puestos rechazados (ej. Becario, Junior, Comercial)", text: $rejectedRolesCSV)
                        TextField("Palabras clave rechazadas (ej. guardias 24x7, COBOL)", text: $rejectedKeywordsCSV)
                        TextField("Ubicaciones rechazadas (separadas por comas)", text: $rejectedLocationsCSV)

                        HStack {
                            Text("Rechazar salario anual inferior a EUR:")
                            TextField("35000", value: $appState.criteria.rejection.rejectBelowSalaryEUR, format: .number)
                                .frame(width: 100)
                            Toggle("Rechazar si falta salario", isOn: $appState.criteria.rejection.rejectIfSalaryMissing)
                            Toggle("Rechazar si supera idioma del perfil", isOn: $appState.criteria.rejection.rejectIfLanguageExceedsCandidate)
                            Toggle("Rechazar fuera de radio", isOn: $appState.criteria.rejection.rejectIfOutsideRadius)
                        }

                        HStack(spacing: 16) {
                            Text("Modalidades rechazadas:")
                            workModeToggle("Presencial", mode: .onsite, set: $appState.criteria.rejection.excludedWorkModes)
                            workModeToggle("Híbrido", mode: .hybrid, set: $appState.criteria.rejection.excludedWorkModes)
                            workModeToggle("Remoto", mode: .remote, set: $appState.criteria.rejection.excludedWorkModes)
                        }

                        Divider()
                        Text("Idiomas rechazados:").font(.subheadline.bold())
                        HStack {
                            TextField("Idioma (ej. Alemán, Francés, Inglés)", text: $newExcludedLangName)
                                .frame(width: 220)
                            Toggle("Solo desde nivel >=", isOn: $newExcludedLangHasThreshold)
                            if newExcludedLangHasThreshold {
                                Picker("", selection: $newExcludedLangThreshold) {
                                    ForEach(LanguageLevel.allCases, id: \.self) { l in
                                        Text(l.rawValue).tag(l)
                                    }
                                }
                                .frame(width: 80)
                            }
                            Button("Añadir Regla Idioma") {
                                let clean = newExcludedLangName.trimmingCharacters(in: .whitespaces)
                                guard !clean.isEmpty else { return }
                                appState.criteria.rejection.excludedLanguages.append(
                                    LanguageExclusion(
                                        language: clean,
                                        rejectAtOrAboveLevel: newExcludedLangHasThreshold ? newExcludedLangThreshold : nil
                                    )
                                )
                            }
                        }
                        ForEach(appState.criteria.rejection.excludedLanguages) { rule in
                            HStack {
                                Text("\(rule.language) — \(rule.rejectAtOrAboveLevel.map { "rechazar desde \($0.rawValue)" } ?? "rechazar cualquier nivel")")
                                Spacer()
                                Button(role: .destructive) {
                                    appState.criteria.rejection.excludedLanguages.removeAll { $0.id == rule.id }
                                } label: { Image(systemName: "trash") }
                            }
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .padding(6)
                }

                GroupBox("Empresas Baneadas") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Nombre de la empresa a banear", text: $newBannedCompany)
                                .textFieldStyle(.roundedBorder)
                            Button("Banear") {
                                let clean = newBannedCompany.trimmingCharacters(in: .whitespaces)
                                guard !clean.isEmpty else { return }
                                newBannedCompany = ""
                                Task { await appState.banCompany(named: clean) }
                            }
                        }
                        ForEach(appState.bannedCompanies) { comp in
                            HStack {
                                Text(comp.name)
                                Spacer()
                                Button(role: .destructive) {
                                    Task { await appState.removeBannedCompany(id: comp.id) }
                                } label: { Image(systemName: "trash") }
                            }
                        }
                    }
                    .padding(4)
                }

                GroupBox("Portales de Empleo en España (Credenciales en Keychain)") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach($appState.portalSettings) { $setting in
                            HStack {
                                Toggle("\(setting.portal.displayName) (\(setting.portal.supportsOfficialAPI ? "API Oficial/Abierta" : "HTML/JSON-LD"))", isOn: $setting.isEnabled)
                                Spacer()
                                Stepper("Páginas: \(setting.maxPages)", value: $setting.maxPages, in: 1...10)
                                    .frame(width: 150)
                            }
                        }
                        Divider()
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                            GridRow {
                                Text("InfoJobs Client ID").frame(width: 160, alignment: .trailing)
                                TextField("Client ID", text: $infoJobsId)
                            }
                            GridRow {
                                Text("InfoJobs Client Secret").frame(width: 160, alignment: .trailing)
                                SecureField("Client Secret", text: $infoJobsSecret)
                            }
                            GridRow {
                                Text("InfoJobs OAuth2 Token").frame(width: 160, alignment: .trailing)
                                SecureField("OAuth2 Token (opcional para aplicar)", text: $infoJobsOAuthToken)
                            }
                            GridRow {
                                Text("Adzuna App ID").frame(width: 160, alignment: .trailing)
                                TextField("App ID", text: $adzunaId)
                            }
                            GridRow {
                                Text("Adzuna App Key").frame(width: 160, alignment: .trailing)
                                SecureField("App Key", text: $adzunaKey)
                            }
                            GridRow {
                                Text("Jooble API Key").frame(width: 160, alignment: .trailing)
                                SecureField("API Key", text: $joobleKey)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                    }
                    .padding(6)
                }

                GroupBox("Servidores MCP de Portales de Empleo (Indeed, Adzuna, JobSpy, etc.)") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Conecta servidores MCP externos o locales (`tools/list` y `tools/call`).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Añadir Servidor MCP") {
                                showAddMCPSheet = true
                            }
                        }
                        ForEach($appState.mcpPortalServers) { $server in
                            HStack {
                                Toggle("", isOn: $server.isEnabled)
                                VStack(alignment: .leading) {
                                    Text("\(server.name) · \(server.transport.displayName)")
                                        .font(.headline)
                                    Text("Herramienta: \(server.searchToolName) · \(server.transport == .streamableHTTP ? server.endpointURL : "\(server.command) \(server.arguments.joined(separator: " "))")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    let id = server.id
                                    appState.mcpPortalServers.removeAll { $0.id == id }
                                } label: { Image(systemName: "trash") }
                            }
                            Divider()
                        }
                    }
                    .padding(6)
                }
            }
            .padding()
        }
        .sheet(isPresented: $showAddMCPSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nuevo Servidor MCP de Empleo").font(.headline)
                TextField("Nombre (ej. Indeed MCP, Adzuna MCP)", text: $mcpName)
                Picker("Transporte", selection: $mcpTransport) {
                    ForEach(MCPTransportType.allCases) { t in
                        Text(t.displayName).tag(t)
                    }
                }
                if mcpTransport == .streamableHTTP {
                    TextField("Endpoint URL (Streamable HTTP)", text: $mcpEndpoint)
                    SecureField("Bearer Token opcional (Keychain)", text: $mcpToken)
                } else {
                    TextField("Comando ejecutable (ej. /usr/bin/python3)", text: $mcpCommand)
                    TextField("Argumentos (separados por comas)", text: $mcpArgs)
                }
                HStack {
                    TextField("Herramienta de búsqueda", text: $mcpToolName)
                    Button("Descubrir Herramientas") {
                        let tempServer = MCPPortalServerConfig(
                            name: mcpName.isEmpty ? "MCP" : mcpName,
                            transport: mcpTransport,
                            endpointURL: mcpEndpoint,
                            command: mcpCommand,
                            arguments: splitCSV(mcpArgs),
                            searchToolName: mcpToolName
                        )
                        let tok = mcpToken.isEmpty ? nil : mcpToken
                        Task {
                            discoveredMCPTools = await appState.discoverMCPTools(for: tempServer, token: tok)
                            if let first = discoveredMCPTools.first {
                                mcpToolName = first.name
                            }
                        }
                    }
                }
                if !discoveredMCPTools.isEmpty {
                    Picker("Seleccionar herramienta", selection: $mcpToolName) {
                        ForEach(discoveredMCPTools) { t in
                            Text("\(t.name) — \(t.description ?? "")").tag(t.name)
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Cancelar") { showAddMCPSheet = false }
                    Button("Guardar MCP") {
                        let id = UUID()
                        let tokenRef = mcpToken.trimmingCharacters(in: .whitespaces).isEmpty ? nil : "mcp.token.\(id.uuidString)"
                        let server = MCPPortalServerConfig(
                            id: id,
                            name: mcpName.isEmpty ? "Servidor MCP" : mcpName,
                            transport: mcpTransport,
                            endpointURL: mcpEndpoint,
                            command: mcpCommand,
                            arguments: splitCSV(mcpArgs),
                            searchToolName: mcpToolName,
                            authTokenSecretRef: tokenRef
                        )
                        appState.mcpPortalServers.append(server)
                        let secret = mcpToken
                        showAddMCPSheet = false
                        mcpName = ""; mcpToken = ""; discoveredMCPTools = []
                        Task {
                            if let tokenRef, !secret.isEmpty {
                                try? await appState.secretStore.setSecret(secret, forKey: tokenRef)
                            }
                            await appState.saveCriteriaAndPortals()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .textFieldStyle(.roundedBorder)
            .padding()
            .frame(width: 520)
        }
        .task {
            loadFieldsFromModel()
            await loadSecrets()
        }
    }

    private func workModeToggle(_ title: String, mode: WorkMode, set: Binding<Set<WorkMode>>) -> some View {
        Toggle(title, isOn: Binding(
            get: { set.wrappedValue.contains(mode) },
            set: { isOn in
                if isOn { set.wrappedValue.insert(mode) } else { set.wrappedValue.remove(mode) }
            }
        ))
    }

    private func loadFieldsFromModel() {
        rolesCSV = appState.criteria.targetRoles.joined(separator: ", ")
        reqKeywordsCSV = appState.criteria.requiredKeywords.joined(separator: ", ")
        benefitsCSV = appState.criteria.desiredBenefits.joined(separator: ", ")
        rejectedRolesCSV = appState.criteria.rejection.excludedRoles.joined(separator: ", ")
        rejectedKeywordsCSV = appState.criteria.rejection.excludedKeywords.joined(separator: ", ")
        rejectedLocationsCSV = appState.criteria.rejection.excludedLocations.joined(separator: ", ")
    }

    private func syncFieldsToModel() {
        appState.criteria.targetRoles = splitCSV(rolesCSV)
        appState.criteria.requiredKeywords = splitCSV(reqKeywordsCSV)
        appState.criteria.desiredBenefits = splitCSV(benefitsCSV)
        appState.criteria.rejection.excludedRoles = splitCSV(rejectedRolesCSV)
        appState.criteria.rejection.excludedKeywords = splitCSV(rejectedKeywordsCSV)
        appState.criteria.rejection.excludedLocations = splitCSV(rejectedLocationsCSV)
    }

    private func splitCSV(_ raw: String) -> [String] {
        raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private func loadSecrets() async {
        infoJobsId = (try? await appState.secretStore.getSecret(forKey: PortalSecretKeys.infoJobsClientId)) ?? ""
        infoJobsSecret = (try? await appState.secretStore.getSecret(forKey: PortalSecretKeys.infoJobsClientSecret)) ?? ""
        infoJobsOAuthToken = (try? await appState.secretStore.getSecret(forKey: PortalSecretKeys.infoJobsOAuthToken)) ?? ""
        adzunaId = (try? await appState.secretStore.getSecret(forKey: PortalSecretKeys.adzunaAppId)) ?? ""
        adzunaKey = (try? await appState.secretStore.getSecret(forKey: PortalSecretKeys.adzunaAppKey)) ?? ""
        joobleKey = (try? await appState.secretStore.getSecret(forKey: PortalSecretKeys.joobleAPIKey)) ?? ""
    }

    private func saveSecrets() async {
        try? await saveOrDelete(infoJobsId, key: PortalSecretKeys.infoJobsClientId)
        try? await saveOrDelete(infoJobsSecret, key: PortalSecretKeys.infoJobsClientSecret)
        try? await saveOrDelete(infoJobsOAuthToken, key: PortalSecretKeys.infoJobsOAuthToken)
        try? await saveOrDelete(adzunaId, key: PortalSecretKeys.adzunaAppId)
        try? await saveOrDelete(adzunaKey, key: PortalSecretKeys.adzunaAppKey)
        try? await saveOrDelete(joobleKey, key: PortalSecretKeys.joobleAPIKey)
    }

    private func saveOrDelete(_ value: String, key: String) async throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try await appState.secretStore.deleteSecret(forKey: key)
        } else {
            try await appState.secretStore.setSecret(trimmed, forKey: key)
        }
    }
}
