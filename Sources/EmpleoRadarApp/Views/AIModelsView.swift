import EmpleoAI
import EmpleoCore
import SwiftUI

struct AIModelsView: View {
    @Bindable var appState: AppState
    @State private var ollamaEndpoint = "http://localhost:11434"
    @State private var editorTarget: EditorTarget?

    private struct EditorTarget: Identifiable {
        let id = UUID()
        let model: LLMModelConfig?
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Modelos IA, Roles y Testeador")
                        .font(.title2.bold())
                    Spacer()
                    Button("Preset qwen3:8b + bge-m3") {
                        Task { await appState.applyOllamaMultiRolePreset(endpoint: ollamaEndpoint) }
                    }
                    Button("Detectar CLIs (agy / claude)") {
                        Task { await appState.detectLocalCLIProviders() }
                    }
                    Button("Detectar Ollama") {
                        Task { await appState.discoverOllamaModels(endpoint: ollamaEndpoint) }
                    }
                    Button("Probar Todos") {
                        Task { await appState.testAllLLMModels() }
                    }
                    .disabled(appState.llmModels.isEmpty || appState.isBusy)

                    Button("Añadir Modelo") {
                        editorTarget = EditorTarget(model: nil)
                    }
                    Button("Guardar") {
                        Task { await appState.saveAIModelsAndOrchestrator() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox("Roles Especializados (Multi-Modelo)") {
                    VStack(alignment: .leading, spacing: 8) {
                        rolePicker(
                            title: "Extracción / Triaje (\(AIModelRole.extraction.envVarName)):",
                            selection: $appState.orchestratorConfig.extractionModelId,
                            candidates: generativeModels
                        )
                        rolePicker(
                            title: "Redacción CV / Carta (\(AIModelRole.writing.envVarName)):",
                            selection: $appState.orchestratorConfig.writingModelId,
                            candidates: generativeModels
                        )
                        rolePicker(
                            title: "Entrevistas (\(AIModelRole.interview.envVarName)):",
                            selection: $appState.orchestratorConfig.interviewModelId,
                            candidates: generativeModels
                        )
                        rolePicker(
                            title: "Embeddings Semánticos (\(AIModelRole.embedding.envVarName)):",
                            selection: $appState.orchestratorConfig.embeddingModelId,
                            candidates: embeddingCandidates
                        )
                    }
                    .padding(6)
                }

                GroupBox("Consumo y Presupuesto Nube (Modelos Locales / CLI = 0 USD API)") {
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
                            Toggle("Solo Ollama local", isOn: $appState.orchestratorConfig.localOnlyMode)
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
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Toggle("", isOn: $model.isEnabled)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(model.name) (\(model.provider.displayName))")
                                            .font(.headline)
                                        let costLabel: String = model.isLocal
                                            ? "Local (Gratis)"
                                            : (model.provider.isCLIProvider
                                                ? "CLI sesión local (0 USD API)"
                                                : "Nube ($\(model.inputCostPerMillionUSD)/$\(model.outputCostPerMillionUSD) 1M)")
                                        Text("ID: \(model.modelIdentifier) · Prio: \(model.priority) · \(costLabel)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text("Capacidades: \(model.capabilities.map(\.displayName).sorted().joined(separator: ", "))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Stepper("Prio \(model.priority)", value: $model.priority, in: 1...200)
                                        .frame(width: 130)

                                    if appState.testingModelIds.contains(model.id) {
                                        ProgressView()
                                            .controlSize(.small)
                                            .frame(width: 66)
                                    } else {
                                        Button("Probar") {
                                            let snapshot = model
                                            Task { await appState.testLLMModel(snapshot) }
                                        }
                                    }

                                    Button {
                                        editorTarget = EditorTarget(model: model)
                                    } label: {
                                        Label("Editar", systemImage: "pencil")
                                    }

                                    Button(role: .destructive) {
                                        let snapshot = model
                                        Task { await appState.deleteLLMModel(snapshot) }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                }

                                if let result = appState.modelTestResults[model.id] {
                                    HStack(spacing: 6) {
                                        Image(systemName: result.isSuccess ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                            .foregroundStyle(result.isSuccess ? .green : .red)
                                        Text("\(result.latencyMs) ms · \(result.errorMessage ?? result.summary)")
                                            .font(.caption)
                                            .foregroundStyle(result.isSuccess ? .green : .red)
                                            .textSelection(.enabled)
                                    }
                                    .padding(.leading, 26)
                                }
                            }
                            Divider()
                        }
                    }
                    .padding(6)
                }
            }
            .padding()
        }
        .sheet(item: $editorTarget) { target in
            LLMModelEditorSheet(appState: appState, editingModel: target.model) {
                editorTarget = nil
            }
        }
    }

    private var generativeModels: [LLMModelConfig] {
        appState.llmModels.filter { !$0.capabilities.contains(.embedding) || $0.capabilities.count > 1 }
    }

    private var embeddingCandidates: [LLMModelConfig] {
        let filtered = appState.llmModels.filter {
            $0.capabilities.contains(.embedding) || $0.provider == .ollama || $0.provider == .openAICompatible
        }
        return filtered.isEmpty ? appState.llmModels : filtered
    }

    private func rolePicker(title: String, selection: Binding<UUID?>, candidates: [LLMModelConfig]) -> some View {
        HStack {
            Text(title)
                .frame(width: 280, alignment: .leading)
            Picker("", selection: selection) {
                Text("Automático (por estrategia/prioridad)").tag(UUID?.none)
                ForEach(candidates) { m in
                    Text("\(m.name) (\(m.modelIdentifier))").tag(UUID?.some(m.id))
                }
            }
        }
    }
}

private struct LLMModelEditorSheet: View {
    let appState: AppState
    let editingModel: LLMModelConfig?
    let onDismiss: () -> Void

    @State private var name: String = ""
    @State private var provider: LLMProviderType = .ollama
    @State private var modelId: String = "qwen3:8b"
    @State private var endpointURL: String = "http://localhost:11434"
    @State private var isLocal: Bool = true
    @State private var isEnabled: Bool = true
    @State private var priority: Int = 50
    @State private var maxContextTokens: Int = 32768
    @State private var inputCost: Double = 0
    @State private var outputCost: Double = 0
    @State private var capabilities: Set<AITaskType> = [.triage, .extraction, .deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep]
    @State private var apiKeyInput: String = ""
    @State private var clearAPIKey: Bool = false
    @State private var hasStoredKey: Bool = false
    @State private var availableModels: [AvailableModelOption] = []
    @State private var isLoadingModels: Bool = false
    @State private var modelsHint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editingModel == nil ? "Nuevo Modelo IA" : "Editar Modelo IA")
                .font(.headline)

            Form {
                TextField("Alias / Nombre visible", text: $name)

                Picker("Proveedor", selection: $provider) {
                    ForEach(LLMProviderType.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .onChange(of: provider) { _, newVal in
                    // Apply sensible defaults only when creating or switching away from unrelated defaults
                    if editingModel == nil {
                        applyDefaults(for: newVal)
                    } else if !newVal.requiresAPIKey {
                        isLocal = newVal.isLocalByDefault
                        inputCost = 0
                        outputCost = 0
                    }
                    availableModels = ModelCatalogService.curatedPresets(for: newVal)
                    modelsHint = nil
                    if !newVal.requiresAPIKey || !apiKeyInput.isEmpty || (editingModel != nil && hasStoredKey) {
                        Task { await refreshAvailableModels() }
                    }
                }

                HStack(spacing: 8) {
                    Picker("Modelos disponibles", selection: Binding(
                        get: {
                            availableModels.contains(where: { $0.modelId == modelId }) ? modelId : "__custom__"
                        },
                        set: { picked in
                            guard picked != "__custom__" else { return }
                            modelId = picked
                            if let opt = availableModels.first(where: { $0.modelId == picked }), opt.isEmbedding {
                                capabilities = [.embedding]
                            }
                        }
                    )) {
                        Text("Personalizado (\(modelId))").tag("__custom__")
                        ForEach(availableModels) { opt in
                            Text(opt.displayName).tag(opt.modelId)
                        }
                    }

                    if isLoadingModels {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Cargar") {
                            Task { await refreshAvailableModels() }
                        }
                        .help("Consultar modelos disponibles en vivo desde el proveedor")
                    }
                }

                if let modelsHint {
                    Text(modelsHint)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                TextField("Identificador del modelo", text: $modelId)
                TextField(provider.isCLIProvider ? "Ruta binario CLI (o nombre)" : "Endpoint URL", text: $endpointURL)

                HStack {
                    Stepper("Prioridad: \(priority)", value: $priority, in: 1...200)
                    TextField("Contexto máx.", value: $maxContextTokens, format: .number)
                        .frame(width: 120)
                }

                HStack {
                    Toggle("Habilitado", isOn: $isEnabled)
                    Toggle("Es local (0 USD / permitido en modo offline)", isOn: $isLocal)
                }

                if provider.isCLIProvider {
                    Text(provider == .antigravityCLI
                        ? "Usa tu sesión autenticada de Antigravity (agy) sin API key. Ejecuta `agy models` para ver IDs o usa `default`."
                        : "Usa tu sesión local de Claude CLI (claude) sin API key (ej. `sonnet`, `opus`).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if provider.requiresAPIKey {
                    if editingModel != nil {
                        HStack {
                            Text(hasStoredKey && !clearAPIKey
                                ? "Estado API Key: guardada en Keychain"
                                : "Estado API Key: sin clave guardada")
                                .font(.caption)
                                .foregroundStyle(hasStoredKey && !clearAPIKey ? .green : .orange)
                            Spacer()
                            if hasStoredKey {
                                Button(clearAPIKey ? "Mantener clave" : "Eliminar clave guardada") {
                                    clearAPIKey.toggle()
                                }
                                .font(.caption)
                            }
                        }
                    }
                    SecureField(
                        editingModel == nil
                            ? "API Key (se guardará en Keychain)"
                            : "Nueva API Key (dejar vacío para conservar actual)",
                        text: $apiKeyInput
                    )
                    if provider == .antigravityGemini {
                        Text("Para la API HTTP de Gemini, obtén la clave en Google AI Studio (aistudio.google.com/apikey). Si prefieres no usar clave, elige 'Antigravity CLI (agy)'.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("USD / 1M in:")
                        TextField("", value: $inputCost, format: .number)
                        Text("USD / 1M out:")
                        TextField("", value: $outputCost, format: .number)
                    }
                }

                GroupBox("Capacidades asignadas") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(AITaskType.allCases, id: \.self) { cap in
                            Toggle(cap.displayName, isOn: Binding(
                                get: { capabilities.contains(cap) },
                                set: { enabled in
                                    if enabled { capabilities.insert(cap) } else { capabilities.remove(cap) }
                                }
                            ))
                        }
                    }
                    .padding(4)
                }
            }
            .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("Cancelar", action: onDismiss)
                Button(editingModel == nil ? "Guardar Modelo" : "Guardar Cambios") {
                    let finalModel = LLMModelConfig(
                        id: editingModel?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? modelId : name.trimmingCharacters(in: .whitespacesAndNewlines),
                        provider: provider,
                        modelIdentifier: modelId.trimmingCharacters(in: .whitespacesAndNewlines),
                        endpointURL: endpointURL.trimmingCharacters(in: .whitespacesAndNewlines),
                        isLocal: isLocal,
                        isEnabled: isEnabled,
                        priority: priority,
                        capabilities: capabilities.isEmpty ? [.triage] : capabilities,
                        inputCostPerMillionUSD: inputCost,
                        outputCostPerMillionUSD: outputCost,
                        maxContextTokens: maxContextTokens,
                        apiKeySecretRef: editingModel?.apiKeySecretRef
                    )
                    let keyToSave = apiKeyInput
                    let shouldClear = clearAPIKey
                    onDismiss()
                    Task {
                        await appState.upsertLLMModel(finalModel, newAPIKey: keyToSave, clearAPIKey: shouldClear)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(width: 580, height: 630)
        .task {
            if let existing = editingModel {
                name = existing.name
                provider = existing.provider
                modelId = existing.modelIdentifier
                endpointURL = existing.endpointURL
                isLocal = existing.isLocal
                isEnabled = existing.isEnabled
                priority = existing.priority
                maxContextTokens = existing.maxContextTokens
                inputCost = existing.inputCostPerMillionUSD
                outputCost = existing.outputCostPerMillionUSD
                capabilities = existing.capabilities
                hasStoredKey = await appState.hasStoredAPIKey(for: existing)
                availableModels = ModelCatalogService.curatedPresets(for: existing.provider)
                await refreshAvailableModels()
            } else {
                applyDefaults(for: .ollama)
                availableModels = ModelCatalogService.curatedPresets(for: .ollama)
                await refreshAvailableModels()
            }
        }
    }

    private func refreshAvailableModels() async {
        isLoadingModels = true
        defer { isLoadingModels = false }
        let result = await appState.fetchAvailableModels(
            provider: provider,
            endpointURL: endpointURL,
            existingModel: editingModel,
            typedAPIKey: apiKeyInput
        )
        availableModels = result.options
        modelsHint = result.hint
    }

    private func applyDefaults(for selectedProvider: LLMProviderType) {
        switch selectedProvider {
        case .ollama:
            modelId = "qwen3:8b"
            endpointURL = "http://localhost:11434"
            isLocal = true
            inputCost = 0; outputCost = 0
            capabilities = [.triage, .extraction, .deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
        case .antigravityCLI:
            modelId = "default"
            endpointURL = LocalCLIClient.resolveExecutablePath(for: .antigravityCLI, configuredPath: nil) ?? "\(NSHomeDirectory())/.gemini/bin/agy"
            isLocal = false
            inputCost = 0; outputCost = 0
            capabilities = [.triage, .extraction, .deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
        case .claudeCLI:
            modelId = "sonnet"
            endpointURL = LocalCLIClient.resolveExecutablePath(for: .claudeCLI, configuredPath: nil) ?? "/opt/homebrew/bin/claude"
            isLocal = false
            inputCost = 0; outputCost = 0
            capabilities = [.deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
        case .claude:
            modelId = "claude-sonnet-4-5"
            endpointURL = "https://api.anthropic.com/v1/messages"
            isLocal = false
            inputCost = 3.0; outputCost = 15.0
            capabilities = [.deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
        case .antigravityGemini:
            modelId = "gemini-3.1-pro-preview"
            endpointURL = "https://generativelanguage.googleapis.com/v1beta"
            isLocal = false
            inputCost = 1.25; outputCost = 5.0
            capabilities = [.deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
        case .openAICompatible:
            modelId = "gpt-4o-mini"
            endpointURL = "https://api.openai.com/v1/chat/completions"
            isLocal = false
            inputCost = 0.15; outputCost = 0.60
            capabilities = [.triage, .extraction, .deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep]
        }
    }
}
