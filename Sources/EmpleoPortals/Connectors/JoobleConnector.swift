import EmpleoCore
import EmpleoStorage
import Foundation

public struct JoobleConnector: JobPortalConnector {
    public let portal: PortalSource = .jooble
    private let httpClient: HTTPClient
    private let secretStore: SecretStore

    public init(httpClient: HTTPClient = URLSessionHTTPClient(), secretStore: SecretStore) {
        self.httpClient = httpClient
        self.secretStore = secretStore
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        guard let apiKey = try await secretStore.getSecret(forKey: PortalSecretKeys.joobleAPIKey),
              !apiKey.isEmpty else {
            throw PortalError.missingCredentials(portal: .jooble)
        }
        guard let url = URL(string: "https://es.jooble.org/api/\(apiKey)") else {
            throw PortalError.invalidURL
        }

        let payload: [String: Any] = [
            "keywords": (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " "),
            "location": criteria.locationQuery ?? "España",
            "salary": criteria.minSalaryEUR ?? 0
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "application/json"],
            body: bodyData
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "Jooble API error")
        }

        let decoded = try JSONDecoder().decode(JoobleResponse.self, from: response.body)
        return decoded.jobs.compactMap { job in
            guard let jobURL = URL(string: job.link) else { return nil }
            let desc = ParsingHelpers.stripHTML(job.snippet ?? "")
            let sal = ParsingHelpers.parseSpanishSalaryRange(from: job.salary ?? "")
            return JobOffer(
                portal: .jooble,
                externalId: String(job.id),
                url: jobURL,
                title: job.title,
                company: job.company ?? "Empresa",
                location: job.location ?? "España",
                workMode: ParsingHelpers.inferWorkMode(from: "\(job.title) \(desc)"),
                salaryMinEUR: sal.min,
                salaryMaxEUR: sal.max,
                salaryPeriod: sal.period,
                requiredLanguages: ParsingHelpers.extractLanguages(from: desc),
                benefits: ParsingHelpers.extractBenefits(from: desc),
                description: desc,
                applicationChannel: ParsingHelpers.extractEmail(from: desc) != nil ? .emailDirect : .externalATS
            )
        }
    }
}

private struct JoobleResponse: Decodable {
    let jobs: [JoobleJob]
}

private struct JoobleJob: Decodable {
    let id: Int64
    let title: String
    let company: String?
    let location: String?
    let salary: String?
    let snippet: String?
    let link: String
}
