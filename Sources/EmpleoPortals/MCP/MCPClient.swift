import EmpleoCore
import Foundation

public struct MCPToolDescriptor: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let description: String?

    public init(name: String, description: String? = nil) {
        self.name = name
        self.description = description
    }
}

public enum MCPError: Error, LocalizedError, Sendable {
    case invalidConfiguration(String)
    case rpcError(code: Int, message: String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let msg): return "Configuración MCP inválida: \(msg)"
        case .rpcError(let code, let msg): return "Error MCP (\(code)): \(msg)"
        case .invalidResponse(let msg): return "Respuesta MCP inválida: \(msg)"
        }
    }
}

public struct MCPClient: Sendable {
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public func listTools(server: MCPPortalServerConfig, bearerToken: String?) async throws -> [MCPToolDescriptor] {
        switch server.transport {
        case .streamableHTTP:
            _ = try await callHTTP(server: server, bearerToken: bearerToken, method: "initialize", id: 1, params: initializeParams())
            let result = try await callHTTP(server: server, bearerToken: bearerToken, method: "tools/list", id: 2, params: [:])
            return parseToolDescriptors(from: result)
        case .stdio:
            let responses = try await runStdioSession(
                server: server,
                requests: [
                    rpcPayload(id: 1, method: "initialize", params: initializeParams()),
                    rpcPayload(id: 2, method: "tools/list", params: [:])
                ]
            )
            guard let listResp = responses.first(where: { ($0["id"] as? Int) == 2 }),
                  let result = listResp["result"] as? [String: Any] else {
                throw MCPError.invalidResponse("tools/list no devolvió resultado.")
            }
            return parseToolDescriptors(from: result)
        }
    }

    public func callTool(
        server: MCPPortalServerConfig,
        bearerToken: String?,
        toolName: String,
        arguments: [String: Any]
    ) async throws -> String {
        let params: [String: Any] = [
            "name": toolName,
            "arguments": arguments
        ]
        switch server.transport {
        case .streamableHTTP:
            _ = try await callHTTP(server: server, bearerToken: bearerToken, method: "initialize", id: 1, params: initializeParams())
            let result = try await callHTTP(server: server, bearerToken: bearerToken, method: "tools/call", id: 3, params: params)
            return extractContentText(from: result)
        case .stdio:
            let responses = try await runStdioSession(
                server: server,
                requests: [
                    rpcPayload(id: 1, method: "initialize", params: initializeParams()),
                    rpcPayload(id: 3, method: "tools/call", params: params)
                ]
            )
            guard let callResp = responses.first(where: { ($0["id"] as? Int) == 3 }) else {
                throw MCPError.invalidResponse("tools/call sin respuesta.")
            }
            if let err = callResp["error"] as? [String: Any] {
                throw MCPError.rpcError(code: (err["code"] as? Int) ?? -1, message: (err["message"] as? String) ?? "RPC error")
            }
            guard let result = callResp["result"] as? [String: Any] else {
                throw MCPError.invalidResponse("tools/call sin campo result.")
            }
            return extractContentText(from: result)
        }
    }

    private func initializeParams() -> [String: Any] {
        [
            "protocolVersion": "2024-11-05",
            "capabilities": [:],
            "clientInfo": ["name": "EmpleoRadar", "version": AppVersion.current]
        ]
    }

    private func rpcPayload(id: Int, method: String, params: [String: Any]) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params
        ]
    }

    private func callHTTP(
        server: MCPPortalServerConfig,
        bearerToken: String?,
        method: String,
        id: Int,
        params: [String: Any]
    ) async throws -> [String: Any] {
        guard let url = URL(string: server.endpointURL), !server.endpointURL.isEmpty else {
            throw MCPError.invalidConfiguration("Endpoint HTTP MCP vacío.")
        }
        let payload = rpcPayload(id: id, method: method, params: params)
        let body = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        var headers = [
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream"
        ]
        if let bearerToken, !bearerToken.isEmpty {
            headers["Authorization"] = "Bearer \(bearerToken)"
        }
        let response = try await httpClient.send(HTTPRequest(url: url, method: "POST", headers: headers, body: body))
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "MCP HTTP error")
        }

        let rawText = String(data: response.body, encoding: .utf8) ?? ""
        let jsonData = extractJSONPayloadFromHTTPOrSSE(rawText)
        guard let obj = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw MCPError.invalidResponse("JSON-RPC inválido.")
        }
        if let err = obj["error"] as? [String: Any] {
            throw MCPError.rpcError(code: (err["code"] as? Int) ?? -1, message: (err["message"] as? String) ?? "RPC error")
        }
        return (obj["result"] as? [String: Any]) ?? [:]
    }

    private func runStdioSession(
        server: MCPPortalServerConfig,
        requests: [[String: Any]]
    ) async throws -> [[String: Any]] {
        guard !server.command.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw MCPError.invalidConfiguration("Comando stdio MCP vacío.")
        }
        let encodedRequests: [Data] = try requests.map {
            try JSONSerialization.data(withJSONObject: $0, options: [.withoutEscapingSlashes])
        }
        let outputStr: String = try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: server.command)
            process.arguments = server.arguments

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            try process.run()

            for data in encodedRequests {
                stdinPipe.fileHandleForWriting.write(data)
                stdinPipe.fileHandleForWriting.write(Data("\n".utf8))
            }
            try? stdinPipe.fileHandleForWriting.close()

            let outputData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: outputData, encoding: .utf8) ?? ""
        }.value

        var parsed: [[String: Any]] = []
        for line in outputStr.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"),
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            parsed.append(obj)
        }
        return parsed
    }

    private func extractJSONPayloadFromHTTPOrSSE(_ raw: String) -> Data {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") {
            return Data(trimmed.utf8)
        }
        // Handle SSE `data: {...}` lines
        let dataLines = trimmed.components(separatedBy: .newlines)
            .filter { $0.hasPrefix("data:") }
            .map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("{") }
        if let last = dataLines.last {
            return Data(last.utf8)
        }
        return Data(trimmed.utf8)
    }

    private func parseToolDescriptors(from result: [String: Any]) -> [MCPToolDescriptor] {
        guard let tools = result["tools"] as? [[String: Any]] else { return [] }
        return tools.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            return MCPToolDescriptor(name: name, description: item["description"] as? String)
        }
    }

    private func extractContentText(from result: [String: Any]) -> String {
        if let content = result["content"] as? [[String: Any]] {
            let texts = content.compactMap { $0["text"] as? String }
            if !texts.isEmpty {
                return texts.joined(separator: "\n")
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: result),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return ""
    }
}
