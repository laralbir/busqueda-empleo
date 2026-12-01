import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals

@Suite("MCP Job Portal Client & Connector Tests")
struct MCPPortalConnectorTests {
    @Test("Streamable HTTP MCP server discovers tools and normalizes search_jobs offers with Bearer auth")
    func streamableHTTPMCPPortal() async throws {
        let client = MockHTTPClient { req in
            let bodyStr = req.body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if bodyStr.contains("\"initialize\"") {
                let resp = """
                {"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}},"serverInfo":{"name":"indeed-mcp","version":"1.0"}}}
                """
                return HTTPResponse(statusCode: 200, body: Data(resp.utf8))
            } else if bodyStr.contains("\"tools/list\"") {
                let resp = """
                {"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"search_jobs","description":"Search jobs in Spain"}]}}
                """
                return HTTPResponse(statusCode: 200, body: Data(resp.utf8))
            } else {
                let innerJSON = """
                [{"id":"mcp-1","title":"Senior Swift Engineer","company":"Indeed Spain Client","location":"Madrid","url":"https://es.indeed.com/viewjob?jk=mcp-1","salary":"60.000 € - 70.000 €","description":"Remoto en España con seguro médico."}]
                """
                let escaped = innerJSON.replacingOccurrences(of: "\"", with: "\\\"")
                let resp = """
                {"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text","text":"\(escaped)"}]}}
                """
                return HTTPResponse(statusCode: 200, body: Data(resp.utf8))
            }
        }

        let secrets = InMemorySecretStore(initialValues: ["mcp.indeed.token": "mcp-secret-999"])
        let server = MCPPortalServerConfig(
            name: "Indeed MCP",
            transport: .streamableHTTP,
            endpointURL: "https://mcp.example.com/jobs",
            searchToolName: "search_jobs",
            countryCode: "es",
            authTokenSecretRef: "mcp.indeed.token"
        )

        let mcpClient = MCPClient(httpClient: client)
        let tools = try await mcpClient.listTools(server: server, bearerToken: "mcp-secret-999")
        #expect(tools.contains { $0.name == "search_jobs" })

        let connector = MCPPortalConnector(server: server, mcpClient: mcpClient, secretStore: secrets)
        let offers = try await connector.search(criteria: SearchCriteria(targetRoles: ["Swift"], locationQuery: "Madrid"))

        #expect(offers.count == 1)
        #expect(offers[0].portal == .mcp)
        #expect(offers[0].title == "Senior Swift Engineer")
        #expect(offers[0].salaryMinEUR == 60000)
        #expect(offers[0].workMode == .remote)
        #expect(offers[0].benefits.contains("Seguro médico"))

        let reqs = await client.requests
        #expect(reqs.first?.headers["Authorization"] == "Bearer mcp-secret-999")
    }

    @Test("Stdio MCP server communicates via JSON-RPC lines with local process")
    func stdioMCPPortal() async throws {
        let pyScript = """
        import sys, json
        for line in sys.stdin:
            line = line.strip()
            if not line: continue
            msg = json.loads(line)
            mid = msg.get("id")
            method = msg.get("method")
            if method == "initialize":
                print(json.dumps({"jsonrpc":"2.0","id":mid,"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}}}}), flush=True)
            elif method == "tools/list":
                print(json.dumps({"jsonrpc":"2.0","id":mid,"result":{"tools":[{"name":"adzuna_search","description":"Adzuna ES"}]}}), flush=True)
            elif method == "tools/call":
                jobs = [{"id":"adz-mcp-7","title":"macOS Developer","company":"LocalMCP Tech","location":"Barcelona","url":"https://www.adzuna.es/7","description":"Híbrido en Barcelona"}]
                print(json.dumps({"jsonrpc":"2.0","id":mid,"result":{"content":[{"type":"text","text":json.dumps(jobs)}]}}), flush=True)
                break
        """
        let server = MCPPortalServerConfig(
            name: "Adzuna Local Stdio",
            transport: .stdio,
            command: "/usr/bin/python3",
            arguments: ["-u", "-c", pyScript],
            searchToolName: "adzuna_search",
            countryCode: "es"
        )

        let connector = MCPPortalConnector(server: server, secretStore: InMemorySecretStore())
        let offers = try await connector.search(criteria: SearchCriteria(targetRoles: ["macOS"]))
        #expect(offers.count == 1)
        #expect(offers[0].portal == .mcp)
        #expect(offers[0].externalId.contains("adz-mcp-7"))
        #expect(offers[0].workMode == .hybrid)
    }
}
