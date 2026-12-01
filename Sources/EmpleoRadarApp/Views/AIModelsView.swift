import EmpleoCore
import SwiftUI

struct AIModelsView: View {
    @Bindable var appState: AppState
    @State private var ollamaEndpoint = "http://localhost:11434"
    @State private var showAddModelSheet = false

    @State private var newName = ""
    @State private var newProvider: LLMProviderType = .claude
    @State private var newModelId = "claude-sonnet-4-5"
    @State private var newEndpoint = "https://api.anthropic.com/v1/messages"
    @State private var newAPIKey = ""
    @State private var newInputCost = 3.0
    @State private var newOutputCost = 15.0
    @State private var newPriority = 20

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Modelos IA, Orquestador y Control de Tokens")
                        .font(.title2.bold())
                    Spacer()
                    Button("Detectar Ollama Local") {
                        Task { await appState.discoverOllamaModels(endpoint: ollamaEndpoint) }
                    }
                    Button("Añadir Modelo") {
                        showAddModelSheet = true
                    }
                    Button("Guardar Configuración") {
                        Task { await appState.saveAIModelsAndOrchestrator() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox("Consumo y Presupuesto Nube (Modelos Locales = 0 USD)") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 24) {
                            VStack(alignment: .leading) {
                                Text("Tokens nube hoy: \(appState.tokenSummary.dailyCloudTokens) / \(appState.orchestratorConfig.dailyCloudTokenLimit)")
                                Text(String(format: "Coste nube hoy: $%.4f / $%.2f", appState.tokenSummary.dailyCloudCostUSD, appState.orchestratorConfig.dailyCloudBudgetUSD))
                            }
                            VStack(alignment: .leading) {
                                Text("Tokens nube mes: \(appState.tokenSummary.monthlyCloudTokens) / \(appState.orchestratorConfig.monthlyCloudTokenLimit)")
                                Text("Tokens locales (Ollama): \(appState.tokenSummary.totalLocalTokens)")
                            }
                        }

                        Divider()

                        HStack {
                            Picker("Estrategia Orquestador", selection: $appState.orchestratorConfig.strategy) {
                                Text("Automático consciente de tokens").tag(OrchestratorStrategy.costAwareAuto)
                                Text("Delegado a modelo orquestador").tag(OrchestratorStrategy.llmDelegated)
                            }
                            Toggle("Solo modelos locales", isOn: $appState.orchestratorConfig.localOnlyMode)
                            Toggle("Preferir local para triaje", isOn: $appState.orchestratorConfig.preferLocalForTriage)
                        }

                        if appState.orchestratorConfig.strategy == .llmDelegated {
                            Picker("Modelo Orquestador", selection: $appState.orchestratorConfig.orchestratorModelId) {
                                Text("Ninguno").tag(UUID?.none)
                                ForEach(appState.llmModels) { m in
                                    Text(m.name).tag(UUID?.some(m.id))
                                }
                            }
                        }

                        HStack {
                            Text("Límite tokens/día:")
                            TextField("", value: $appState.orchestratorConfig.dailyCloudTokenLimit, format: .number).frame(width: 90)
                            Text("Límite USD/día:")
                            TextField("", value: $appState.orchestratorConfig.dailyCloudBudgetUSD, format: .number).frame(width: 70)
                            Text("Límite tokens/mes:")
                            TextField("", value: $appState.orchestratorConfig.monthlyCloudTokenLimit, format: .number).frame(width: 100)
                            Text("Límite USD/mes:")
                            TextField("", value: $appState.orchestratorConfig.monthlyCloudBudgetUSD, format: .number).frame(width: 70)
                        }
                        .textFieldStyle(.roundedBorder)
                    }
                    .padding(6)
                }

                GroupBox("Modelos Configurados (\(appState.llmModels.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Endpoint Ollama:")
                            TextField("http://localhost:11434", text: $ollamaEndpoint)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 260)
                        }
                        ForEach($appState.llmModels) { $model in
                            HStack {
                                Toggle("", isOn: $model.isEnabled)
                                VStack(alignment: .leading) {
                                    Text("\(model.name) (\(model.provider.displayName))").font(.headline)
                                    Text("ID: \(model.modelIdentifier) · Prioridad: \(model.priority) · \(model.isLocal ? "Local (Gratis)" : "Nube ($\(model.inputCostPerMillionUSD)/$\(model.outputCostPerMillionUSD) 1M)")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Stepper("Prio \(model.priority)", value: $model.priority, in: 1...200)
                                    .frame(width: 140)
                                Button(role: .destructive) {
                                    let id = model.id
                                    appState.llmModels.removeAll { $0.id == id }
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
        .sheet(isPresented: $showAddModelSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nuevo Modelo IA").font(.headline)
                Picker("Proveedor", selection: $newProvider) {
                    ForEach(LLMProviderType.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .onChange(of: newProvider) { _, newVal in
                    switch newVal {
                    case .ollama:
                        newModelId = "qwen2.5-coder:14b"
                        newEndpoint = "http://localhost:11434"
                        newInputCost = 0; newOutputCost = 0
                    case .claude:
                        newModelId = "claude-sonnet-4-5"
                        newEndpoint = "https://api.anthropic.com/v1/messages"
                        newInputCost = 3.0; newOutputCost = 15.0
                    case .antigravityGemini:
                        newModelId = "gemini-2.5-pro"
                        newEndpoint = "https://generativelanguage.googleapis.com/v1beta"
                        newInputCost = 1.25; newOutputCost = 5.0
                    case .openAICompatible:
                        newModelId = "gpt-4o-mini"
                        newEndpoint = "https://api.openai.com/v1/chat/completions"
                        newInputCost = 0.15; newOutputCost = 0.60
                    }
                }

                TextField("Nombre visible", text: $newName)
                TextField("Identificador del modelo", text: $newModelId)
                TextField("Endpoint URL", text: $newEndpoint)
                if !newProvider.isLocalByDefault {
                    SecureField("API Key (se guardará en Keychain)", text: $newAPIKey)
                    HStack {
                        Text("USD / 1M in:")
                        TextField("", value: $newInputCost, format: .number)
                        Text("USD / 1M out:")
                        TextField("", value: $newOutputCost, format: .number)
                    }
                }
                HStack {
                    Spacer()
                    Button("Cancelar") { showAddModelSheet = false }
                    Button("Guardar Modelo") {
                        let id = UUID()
                        let keyRef = newProvider.isLocalByDefault ? nil : "llm.key.\(id.uuidString)"
                        let model = LLMModelConfig(
                            id: id,
                            name: newName.isEmpty ? newModelId : newName,
                            provider: newProvider,
                            modelIdentifier: newModelId,
                            endpointURL: newEndpoint,
                            isLocal: newProvider.isLocalByDefault,
                            priority: newPriority,
                            inputCostPerMillionUSD: newInputCost,
                            outputCostPerMillionUSD: newOutputCost,
                            apiKeySecretRef: keyRef
                        )
                        appState.llmModels.append(model)
                        let secret = newAPIKey
                        showAddModelSheet = false
                        newName = ""; newAPIKey = ""
                        Task {
                            if let keyRef, !secret.isEmpty {
                                try? await appState.secretStore.setSecret(secret, forKey: keyRef)
                            }
                            await appState.saveAIModelsAndOrchestrator()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .textFieldStyle(.roundedBorder)
            .padding()
            .frame(width: 480)
        }
    }
}
