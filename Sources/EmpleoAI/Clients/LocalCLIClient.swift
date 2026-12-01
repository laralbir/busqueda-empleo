import EmpleoCore
import Foundation

public struct DetectedCLIProvider: Sendable, Equatable {
    public let provider: LLMProviderType
    public let binaryPath: String

    public init(provider: LLMProviderType, binaryPath: String) {
        self.provider = provider
        self.binaryPath = binaryPath
    }
}

public struct CLIDiscoveredModel: Sendable, Equatable, Identifiable {
    public var id: String { modelId }
    public let modelId: String
    public let displayName: String

    public init(modelId: String, displayName: String) {
        self.modelId = modelId
        self.displayName = displayName
    }
}

private struct CLIProcessOutput: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func set(_ data: Data) {
        lock.lock()
        storage = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        let copy = storage
        lock.unlock()
        return copy
    }
}

public struct LocalCLIClient: LLMClient {
    public init() {}

    public static func defaultCandidatePaths(for provider: LLMProviderType) -> [String] {
        let home = NSHomeDirectory()
        let pathDirs = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)

        switch provider {
        case .antigravityCLI:
            let fixed = [
                "\(home)/.gemini/bin/agy",
                "/opt/homebrew/bin/agy",
                "/usr/local/bin/agy"
            ]
            return fixed + pathDirs.map { "\($0)/agy" }
        case .claudeCLI:
            let fixed = [
                "/opt/homebrew/bin/claude",
                "/usr/local/bin/claude",
                "\(home)/.local/bin/claude"
            ]
            return fixed + pathDirs.map { "\($0)/claude" }
        case .ollama, .claude, .antigravityGemini, .openAICompatible:
            return []
        }
    }

    public static func resolveExecutablePath(for provider: LLMProviderType, configuredPath: String?) -> String? {
        let fm = FileManager.default
        if let configuredPath {
            let expanded = (configuredPath as NSString).expandingTildeInPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !expanded.isEmpty, expanded.contains("/"), fm.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }
        for candidate in defaultCandidatePaths(for: provider) {
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func detectInstalledCLIs() -> [DetectedCLIProvider] {
        var found: [DetectedCLIProvider] = []
        if let agyPath = resolveExecutablePath(for: .antigravityCLI, configuredPath: nil) {
            found.append(DetectedCLIProvider(provider: .antigravityCLI, binaryPath: agyPath))
        }
        if let claudePath = resolveExecutablePath(for: .claudeCLI, configuredPath: nil) {
            found.append(DetectedCLIProvider(provider: .claudeCLI, binaryPath: claudePath))
        }
        return found
    }

    public static func parseAntigravityModelsOutput(_ output: String) -> [CLIDiscoveredModel] {
        var models: [CLIDiscoveredModel] = []
        var seen = Set<String>()
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("fetching") || lower.hasPrefix("error") || lower.hasPrefix("available") {
                continue
            }
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: true)
            let modelId: String
            let displayName: String
            if parts.count == 2 {
                modelId = String(parts[0]).trimmingCharacters(in: .whitespaces)
                displayName = String(parts[1]).trimmingCharacters(in: .whitespaces)
            } else {
                let spaceParts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                modelId = String(spaceParts[0]).trimmingCharacters(in: .whitespaces)
                displayName = spaceParts.count > 1 ? String(spaceParts[1]).trimmingCharacters(in: .whitespaces) : modelId
            }
            guard !modelId.isEmpty, seen.insert(modelId).inserted else { continue }
            models.append(CLIDiscoveredModel(modelId: modelId, displayName: displayName))
        }
        return models
    }

    public static func discoverAntigravityModels(binaryPath: String) async throws -> [CLIDiscoveredModel] {
        let output = try await runProcess(executablePath: binaryPath, arguments: ["models"], timeoutSeconds: 15)
        guard output.status == 0 else {
            throw AIError.cliExecutionFailed(tool: "agy", exitCode: output.status, stderr: output.stderr)
        }
        return parseAntigravityModelsOutput(output.stdout)
    }

    public static func buildArguments(
        provider: LLMProviderType,
        modelIdentifier: String,
        systemPrompt: String,
        userPrompt: String
    ) -> [String] {
        let trimmedModel = modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case .antigravityCLI:
            var args = [
                "-p",
                "--output-format", "text",
                "--disable-slash-commands",
                "--sandbox",
                "--print-timeout", "180s"
            ]
            if !trimmedModel.isEmpty, trimmedModel.lowercased() != "default" {
                args.append(contentsOf: ["--model", trimmedModel])
            }
            let combined: String
            if systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                combined = userPrompt
            } else {
                combined = """
                [INSTRUCCIONES DEL SISTEMA]
                \(systemPrompt)

                [PETICIÓN]
                \(userPrompt)
                """
            }
            args.append(combined)
            return args

        case .claudeCLI:
            var args = [
                "-p",
                "--output-format", "text",
                "--no-session-persistence",
                "--tools", ""
            ]
            if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                args.append(contentsOf: ["--system-prompt", systemPrompt])
            }
            if !trimmedModel.isEmpty, trimmedModel.lowercased() != "default" {
                args.append(contentsOf: ["--model", trimmedModel])
            }
            args.append(userPrompt)
            return args

        case .ollama, .claude, .antigravityGemini, .openAICompatible:
            return []
        }
    }

    public func complete(
        model: LLMModelConfig,
        systemPrompt: String,
        userPrompt: String,
        apiKey: String?
    ) async throws -> LLMCompletionResponse {
        guard model.provider.isCLIProvider else {
            throw AIError.invalidEndpoint("Proveedor no CLI: \(model.provider.displayName)")
        }
        let toolName = model.provider == .antigravityCLI ? "agy" : "claude"
        guard let executablePath = Self.resolveExecutablePath(for: model.provider, configuredPath: model.endpointURL) else {
            throw AIError.cliBinaryNotFound(tool: toolName, searchedPaths: Self.defaultCandidatePaths(for: model.provider))
        }

        let arguments = Self.buildArguments(
            provider: model.provider,
            modelIdentifier: model.modelIdentifier,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt
        )

        let output = try await Self.runProcess(executablePath: executablePath, arguments: arguments, timeoutSeconds: 200)
        guard output.status == 0 else {
            let errText = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? output.stdout : output.stderr
            throw AIError.cliExecutionFailed(tool: toolName, exitCode: output.status, stderr: errText)
        }

        let trimmed = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIError.invalidResponse("El CLI '\(toolName)' devolvió una salida vacía.")
        }

        let inTokens = max(1, (systemPrompt.count + userPrompt.count) / 4)
        let outTokens = max(1, trimmed.count / 4)
        return LLMCompletionResponse(
            content: trimmed,
            inputTokens: inTokens,
            outputTokens: outTokens,
            estimatedCostUSD: 0
        )
    }

    private static func runProcess(
        executablePath: String,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) async throws -> CLIProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try executeProcessSync(
                        executablePath: executablePath,
                        arguments: arguments,
                        timeoutSeconds: timeoutSeconds
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func executeProcessSync(
        executablePath: String,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) throws -> CLIProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        // Ensure Homebrew and user ~/.gemini/bin are on PATH even when launched from Finder
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extraBins = ["\(home)/.gemini/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin"]
        let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (extraBins + [currentPath]).joined(separator: ":")
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        let stdoutBox = LockedData()
        let stderrBox = LockedData()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBox.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBox.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        let waitGroup = DispatchGroup()
        waitGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            waitGroup.leave()
        }

        let waitResult = waitGroup.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            process.terminate()
            _ = waitGroup.wait(timeout: .now() + 2)
            throw AIError.cliExecutionFailed(
                tool: URL(fileURLWithPath: executablePath).lastPathComponent,
                exitCode: -1,
                stderr: "Tiempo de espera agotado tras \(Int(timeoutSeconds))s"
            )
        }

        readGroup.wait()

        let stdoutStr = String(data: stdoutBox.get(), encoding: .utf8) ?? ""
        let stderrStr = String(data: stderrBox.get(), encoding: .utf8) ?? ""
        return CLIProcessOutput(status: process.terminationStatus, stdout: stdoutStr, stderr: stderrStr)
    }
}
