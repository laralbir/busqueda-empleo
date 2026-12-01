import EmpleoCore
import Foundation

public struct RemotiveConnector: JobPortalConnector {
    public let portal: PortalSource = .remotive
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        var components = URLComponents(string: "https://remotive.com/api/remote-jobs")!
        let searchQuery = (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " ")
        if !searchQuery.isEmpty {
            components.queryItems = [URLQueryItem(name: "search", value: searchQuery)]
        }
        guard let url = components.url else { throw PortalError.invalidURL }
        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "application/json"]))
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "Remotive API error")
        }

        let decoded = try JSONDecoder().decode(RemotiveResponse.self, from: response.body)
        return decoded.jobs.compactMap { job in
            let loc = job.candidateRequiredLocation ?? "Worldwide"
            guard Self.isRelevantToSpain(loc) else { return nil }
            guard let jobURL = URL(string: job.url) else { return nil }
            let desc = ParsingHelpers.stripHTML(job.description ?? "")
            let sal = ParsingHelpers.parseSpanishSalaryRange(from: job.salary ?? "")
            let resolvedLoc = ParsingHelpers.resolveLocation(
                rawLocation: loc,
                title: job.title,
                description: desc,
                workMode: .remote
            )
            let coord = SpainGeoDatabase.coordinates(for: resolvedLoc)
            return JobOffer(
                portal: .remotive,
                externalId: String(job.id),
                url: jobURL,
                title: job.title,
                company: job.companyName,
                location: resolvedLoc,
                latitude: coord?.latitude,
                longitude: coord?.longitude,
                workMode: .remote,
                salaryMinEUR: sal.min,
                salaryMaxEUR: sal.max,
                salaryPeriod: sal.period,
                requiredLanguages: ParsingHelpers.extractLanguages(from: desc),
                description: desc,
                applicationChannel: .externalATS
            )
        }
    }

    static func isRelevantToSpain(_ location: String) -> Bool {
        let norm = SpainGeoDatabase.normalize(location)
        let tokens = Set(
            norm.components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
        return tokens.contains("spain")
            || tokens.contains("espana")
            || tokens.contains("europe")
            || tokens.contains("emea")
            || tokens.contains("worldwide")
            || tokens.contains("anywhere")
            || tokens.contains("eu")
            || tokens.contains("es")
    }
}

private struct RemotiveResponse: Decodable {
    let jobs: [RemotiveJob]
}

private struct RemotiveJob: Decodable {
    let id: Int
    let url: String
    let title: String
    let companyName: String
    let candidateRequiredLocation: String?
    let salary: String?
    let description: String?

    enum CodingKeys: String, CodingKey {
        case id, url, title, salary, description
        case companyName = "company_name"
        case candidateRequiredLocation = "candidate_required_location"
    }
}

public struct ArbeitnowConnector: JobPortalConnector {
    public let portal: PortalSource = .arbeitnow
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        guard let url = URL(string: "https://www.arbeitnow.com/api/job-board-api") else {
            throw PortalError.invalidURL
        }
        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "application/json"]))
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "Arbeitnow API error")
        }

        let decoded = try JSONDecoder().decode(ArbeitnowResponse.self, from: response.body)
        let roleTerms = (criteria.targetRoles + criteria.requiredKeywords).map { SpainGeoDatabase.normalize($0) }

        return decoded.data.compactMap { row in
            let loc = row.location ?? ""
            let relevantLocation = row.remote || RemotiveConnector.isRelevantToSpain(loc) || SpainGeoDatabase.coordinates(for: loc) != nil
            guard relevantLocation else { return nil }

            let corpus = SpainGeoDatabase.normalize("\(row.title) \(row.description ?? "") \(row.tags.joined(separator: " "))")
            if !roleTerms.isEmpty && !roleTerms.contains(where: { corpus.contains($0) }) {
                return nil
            }
            guard let jobURL = URL(string: row.url) else { return nil }
            let desc = ParsingHelpers.stripHTML(row.description ?? "")
            let mode: WorkMode = row.remote ? .remote : .unknown
            let resolvedLoc = ParsingHelpers.resolveLocation(
                rawLocation: loc,
                title: row.title,
                description: desc,
                workMode: mode
            )
            let coord = SpainGeoDatabase.coordinates(for: resolvedLoc)
            return JobOffer(
                portal: .arbeitnow,
                externalId: row.slug,
                url: jobURL,
                title: row.title,
                company: row.companyName,
                location: resolvedLoc,
                latitude: coord?.latitude,
                longitude: coord?.longitude,
                workMode: mode,
                requiredLanguages: ParsingHelpers.extractLanguages(from: desc),
                description: desc,
                requirements: row.tags,
                applicationChannel: .externalATS
            )
        }
    }
}

private struct ArbeitnowResponse: Decodable {
    let data: [ArbeitnowJob]
}

private struct ArbeitnowJob: Decodable {
    let slug: String
    let companyName: String
    let title: String
    let description: String?
    let remote: Bool
    let url: String
    let tags: [String]
    let location: String?

    enum CodingKeys: String, CodingKey {
        case slug, title, description, remote, url, tags, location
        case companyName = "company_name"
    }
}
