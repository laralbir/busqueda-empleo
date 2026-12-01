import EmpleoCore
import EmpleoStorage
import Foundation

public struct InfoJobsConnector: JobPortalConnector {
    public let portal: PortalSource = .infoJobs
    private let httpClient: HTTPClient
    private let secretStore: SecretStore
    private let maxPages: Int

    public init(httpClient: HTTPClient = URLSessionHTTPClient(), secretStore: SecretStore, maxPages: Int = 1) {
        self.httpClient = httpClient
        self.secretStore = secretStore
        self.maxPages = max(1, maxPages)
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        guard let clientId = try await secretStore.getSecret(forKey: PortalSecretKeys.infoJobsClientId),
              let clientSecret = try await secretStore.getSecret(forKey: PortalSecretKeys.infoJobsClientSecret),
              !clientId.isEmpty, !clientSecret.isEmpty else {
            throw PortalError.missingCredentials(portal: .infoJobs)
        }

        let basicToken = Data("\(clientId):\(clientSecret)".utf8).base64EncodedString()
        var collected: [JobOffer] = []

        for page in 1...maxPages {
            var components = URLComponents(string: "https://api.infojobs.net/api/9/offer")!
            var queryItems: [URLQueryItem] = [
                URLQueryItem(name: "maxResults", value: "25"),
                URLQueryItem(name: "page", value: String(page))
            ]
            let q = (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " ")
            if !q.isEmpty {
                queryItems.append(URLQueryItem(name: "q", value: q))
            }
            if let loc = criteria.locationQuery, !loc.isEmpty {
                queryItems.append(URLQueryItem(name: "province", value: SpainGeoDatabase.normalize(loc)))
            }
            if criteria.allowedWorkModes == [.remote] {
                queryItems.append(URLQueryItem(name: "teleworking", value: "solo-teletrabajo"))
            } else if criteria.allowedWorkModes.contains(.hybrid) || criteria.allowedWorkModes.contains(.remote) {
                queryItems.append(URLQueryItem(name: "teleworking", value: "teletrabajo-posible"))
            }
            if let minSalary = criteria.minSalaryEUR {
                queryItems.append(URLQueryItem(name: "salaryMin", value: String(minSalary)))
            }
            components.queryItems = queryItems

            guard let url = components.url else { throw PortalError.invalidURL }
            let response = try await httpClient.send(HTTPRequest(
                url: url,
                headers: [
                    "Authorization": "Basic \(basicToken)",
                    "Accept": "application/json"
                ]
            ))

            guard (200..<300).contains(response.statusCode) else {
                throw PortalError.httpError(statusCode: response.statusCode, message: "InfoJobs API error")
            }

            let decoded = try JSONDecoder().decode(InfoJobsResponse.self, from: response.body)
            if decoded.items.isEmpty { break }

            let pageOffers: [JobOffer] = decoded.items.compactMap { item in
                guard let linkURL = URL(string: item.link) else { return nil }
                let location = [item.city, item.province?.value].compactMap { $0 }.joined(separator: ", ")
                let minSal = item.salaryMin?.value.flatMap { ParsingHelpers.parseSpanishSalaryRange(from: $0).min }
                let maxSal = item.salaryMax?.value.flatMap { ParsingHelpers.parseSpanishSalaryRange(from: $0).max }
                let period = ParsingHelpers.parseSpanishSalaryRange(from: item.salaryPeriod?.value ?? "").period
                let desc = item.requirementMin ?? ""
                let workMode = ParsingHelpers.inferWorkMode(from: "\(item.teleworking?.value ?? "") \(desc)")
                let published = item.published.flatMap { ISO8601DateFormatter().date(from: $0) }

                return JobOffer(
                    portal: .infoJobs,
                    externalId: item.id,
                    url: linkURL,
                    title: item.title,
                    company: item.author?.name ?? "Empresa confidencial",
                    location: location.isEmpty ? "España" : location,
                    workMode: workMode,
                    salaryMinEUR: minSal,
                    salaryMaxEUR: maxSal ?? minSal,
                    salaryPeriod: period,
                    requiredLanguages: ParsingHelpers.extractLanguages(from: desc),
                    benefits: ParsingHelpers.extractBenefits(from: desc),
                    description: desc,
                    publishedAt: published,
                    applicationChannel: .officialAPI
                )
            }
            collected.append(contentsOf: pageOffers)
        }
        return collected
    }
}

private struct InfoJobsResponse: Decodable {
    let items: [InfoJobsItem]
}

private struct InfoJobsItem: Decodable {
    let id: String
    let title: String
    let link: String
    let city: String?
    let province: LabelValue?
    let author: AuthorValue?
    let salaryMin: LabelValue?
    let salaryMax: LabelValue?
    let salaryPeriod: LabelValue?
    let teleworking: LabelValue?
    let requirementMin: String?
    let published: String?

    struct LabelValue: Decodable { let value: String? }
    struct AuthorValue: Decodable { let name: String? }
}
