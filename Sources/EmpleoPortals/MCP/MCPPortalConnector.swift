import EmpleoCore
import EmpleoStorage
import Foundation

public struct MCPPortalConnector: JobPortalConnector {
    public let portal: PortalSource = .mcp
    public let server: MCPPortalServerConfig
    private let mcpClient: MCPClient
    private let secretStore: SecretStore

    public init(
        server: MCPPortalServerConfig,
        mcpClient: MCPClient = MCPClient(),
        secretStore: SecretStore
    ) {
        self.server = server
        self.mcpClient = mcpClient
        self.secretStore = secretStore
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        let token: String?
        if let ref = server.authTokenSecretRef, !ref.isEmpty {
            token = try await secretStore.getSecret(forKey: ref)
        } else {
            token = nil
        }

        let query = (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " ")
        var args: [String: Any] = [
            "query": query.isEmpty ? "software developer" : query,
            "q": query.isEmpty ? "software developer" : query,
            "location": criteria.locationQuery ?? "España",
            "country": server.countryCode
        ]
        if let minSalary = criteria.minSalaryEUR {
            args["salary_min"] = minSalary
        }

        let text = try await mcpClient.callTool(
            server: server,
            bearerToken: token,
            toolName: server.searchToolName,
            arguments: args
        )
        return Self.parseOffers(from: text, serverName: server.name)
    }

    public static func parseOffers(from rawText: String, serverName: String) -> [JobOffer] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        let rows: [[String: Any]]
        if let arr = json as? [[String: Any]] {
            rows = arr
        } else if let dict = json as? [String: Any] {
            if let jobs = dict["jobs"] as? [[String: Any]] {
                rows = jobs
            } else if let results = dict["results"] as? [[String: Any]] {
                rows = results
            } else if let items = dict["items"] as? [[String: Any]] {
                rows = items
            } else {
                rows = [dict]
            }
        } else {
            return []
        }

        return rows.compactMap { row in
            guard let title = (row["title"] as? String) ?? (row["job_title"] as? String), !title.isEmpty else {
                return nil
            }
            let company = (row["company"] as? String) ?? (row["company_name"] as? String) ?? serverName
            let location = (row["location"] as? String) ?? "España"
            let urlStr = (row["url"] as? String) ?? (row["link"] as? String) ?? "https://empleoradar.local/mcp"
            let url = URL(string: urlStr) ?? URL(string: "https://empleoradar.local/mcp")!
            let extId = (row["id"] as? String) ?? (row["id"] as? NSNumber)?.stringValue ?? url.lastPathComponent
            let desc = ParsingHelpers.stripHTML((row["description"] as? String) ?? (row["snippet"] as? String) ?? "")
            let salaryStr = (row["salary"] as? String) ?? ""
            let parsedSal = ParsingHelpers.parseSpanishSalaryRange(from: salaryStr.isEmpty ? desc : salaryStr)
            let salMin = (row["salary_min"] as? NSNumber)?.intValue ?? parsedSal.min
            let salMax = (row["salary_max"] as? NSNumber)?.intValue ?? parsedSal.max
            let mode = ParsingHelpers.inferWorkMode(from: "\(title) \(desc)")
            let directEmail = ParsingHelpers.extractEmail(from: desc)

            return JobOffer(
                portal: .mcp,
                externalId: "\(serverName)-\(extId)",
                url: url,
                title: title,
                company: company,
                location: location,
                workMode: mode,
                salaryMinEUR: salMin,
                salaryMaxEUR: salMax ?? salMin,
                salaryPeriod: parsedSal.period,
                requiredLanguages: ParsingHelpers.extractLanguages(from: desc),
                benefits: ParsingHelpers.extractBenefits(from: desc),
                description: desc,
                applicationChannel: directEmail != nil ? .emailDirect : .officialAPI
            )
        }
    }
}
