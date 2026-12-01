import EmpleoCore
import EmpleoStorage
import Foundation

public struct AdzunaConnector: JobPortalConnector {
    public let portal: PortalSource = .adzuna
    private let httpClient: HTTPClient
    private let secretStore: SecretStore
    private let maxPages: Int

    public init(httpClient: HTTPClient = URLSessionHTTPClient(), secretStore: SecretStore, maxPages: Int = 1) {
        self.httpClient = httpClient
        self.secretStore = secretStore
        self.maxPages = max(1, maxPages)
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        guard let appId = try await secretStore.getSecret(forKey: PortalSecretKeys.adzunaAppId),
              let appKey = try await secretStore.getSecret(forKey: PortalSecretKeys.adzunaAppKey),
              !appId.isEmpty, !appKey.isEmpty else {
            throw PortalError.missingCredentials(portal: .adzuna)
        }

        var collected: [JobOffer] = []
        for page in 1...maxPages {
            var components = URLComponents(string: "https://api.adzuna.com/v1/api/jobs/es/search/\(page)")!
            var items: [URLQueryItem] = [
                URLQueryItem(name: "app_id", value: appId),
                URLQueryItem(name: "app_key", value: appKey),
                URLQueryItem(name: "results_per_page", value: "25"),
                URLQueryItem(name: "content-type", value: "application/json")
            ]
            let what = (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " ")
            if !what.isEmpty { items.append(URLQueryItem(name: "what", value: what)) }
            if let whereLoc = criteria.locationQuery, !whereLoc.isEmpty {
                items.append(URLQueryItem(name: "where", value: whereLoc))
            }
            if let minSal = criteria.minSalaryEUR {
                items.append(URLQueryItem(name: "salary_min", value: String(minSal)))
            }
            components.queryItems = items

            guard let url = components.url else { throw PortalError.invalidURL }
            let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "application/json"]))
            guard (200..<300).contains(response.statusCode) else {
                throw PortalError.httpError(statusCode: response.statusCode, message: "Adzuna API error")
            }

            let decoded = try JSONDecoder().decode(AdzunaResponse.self, from: response.body)
            if decoded.results.isEmpty { break }

            let pageOffers: [JobOffer] = decoded.results.compactMap { row in
                guard let url = URL(string: row.redirectURL) else { return nil }
                let desc = ParsingHelpers.stripHTML(row.description ?? "")
                let mode = ParsingHelpers.inferWorkMode(from: "\(row.title) \(desc)")
                let published = row.created.flatMap { ISO8601DateFormatter().date(from: $0) }
                let directEmail = ParsingHelpers.extractEmail(from: desc)
                return JobOffer(
                    portal: .adzuna,
                    externalId: row.id,
                    url: url,
                    title: row.title,
                    company: row.company?.displayName ?? "Empresa",
                    location: row.location?.displayName ?? "España",
                    latitude: row.latitude,
                    longitude: row.longitude,
                    workMode: mode,
                    salaryMinEUR: row.salaryMin.map { Int($0) },
                    salaryMaxEUR: row.salaryMax.map { Int($0) },
                    requiredLanguages: ParsingHelpers.extractLanguages(from: desc),
                    benefits: ParsingHelpers.extractBenefits(from: desc),
                    description: desc,
                    publishedAt: published,
                    applicationChannel: directEmail != nil ? .emailDirect : .externalATS
                )
            }
            collected.append(contentsOf: pageOffers)
        }
        return collected
    }
}

private struct AdzunaResponse: Decodable {
    let results: [AdzunaItem]
}

private struct AdzunaItem: Decodable {
    let id: String
    let title: String
    let company: Company?
    let location: Location?
    let latitude: Double?
    let longitude: Double?
    let salaryMin: Double?
    let salaryMax: Double?
    let description: String?
    let redirectURL: String
    let created: String?

    enum CodingKeys: String, CodingKey {
        case id, title, company, location, latitude, longitude, description, created
        case salaryMin = "salary_min"
        case salaryMax = "salary_max"
        case redirectURL = "redirect_url"
    }

    struct Company: Decodable {
        let displayName: String?
        enum CodingKeys: String, CodingKey { case displayName = "display_name" }
    }
    struct Location: Decodable {
        let displayName: String?
        enum CodingKeys: String, CodingKey { case displayName = "display_name" }
    }
}
