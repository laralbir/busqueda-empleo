import EmpleoCore
import Foundation

public struct TecnoempleoConnector: JobPortalConnector {
    public let portal: PortalSource = .tecnoempleo
    private let httpClient: HTTPClient
    private let requestDelaySeconds: Double

    public init(httpClient: HTTPClient = URLSessionHTTPClient(), requestDelaySeconds: Double = 2.0) {
        self.httpClient = httpClient
        self.requestDelaySeconds = requestDelaySeconds
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        var components = URLComponents(string: "https://www.tecnoempleo.com/ofertas-trabajo/")!
        let query = (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " ")
        if !query.isEmpty {
            components.queryItems = [URLQueryItem(name: "te", value: query)]
        }
        guard let url = components.url else { throw PortalError.invalidURL }
        if requestDelaySeconds > 0 {
            try await Task.sleep(for: .seconds(requestDelaySeconds))
        }

        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "text/html"]))
        if response.statusCode == 403 || response.statusCode == 429 {
            throw PortalError.antiBotDetected(portal: .tecnoempleo)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "Tecnoempleo HTTP error")
        }

        let html = String(data: response.body, encoding: .utf8) ?? ""
        return ParsingHelpers.extractJSONLDJobPostings(
            from: html,
            portal: .tecnoempleo,
            defaultBaseURL: "https://www.tecnoempleo.com"
        )
    }
}

public struct ManfredConnector: JobPortalConnector {
    public let portal: PortalSource = .manfred
    private let httpClient: HTTPClient
    private let requestDelaySeconds: Double

    public init(httpClient: HTTPClient = URLSessionHTTPClient(), requestDelaySeconds: Double = 2.0) {
        self.httpClient = httpClient
        self.requestDelaySeconds = requestDelaySeconds
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        guard let url = URL(string: "https://www.getmanfred.com/ofertas-empleo") else {
            throw PortalError.invalidURL
        }
        if requestDelaySeconds > 0 {
            try await Task.sleep(for: .seconds(requestDelaySeconds))
        }

        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "text/html"]))
        if response.statusCode == 403 || response.statusCode == 429 {
            throw PortalError.antiBotDetected(portal: .manfred)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "Manfred HTTP error")
        }

        let html = String(data: response.body, encoding: .utf8) ?? ""
        return ParsingHelpers.extractJSONLDJobPostings(
            from: html,
            portal: .manfred,
            defaultBaseURL: "https://www.getmanfred.com/ofertas-empleo"
        )
    }
}

public struct InfoempleoConnector: JobPortalConnector {
    public let portal: PortalSource = .infoempleo
    private let httpClient: HTTPClient
    private let requestDelaySeconds: Double

    public init(httpClient: HTTPClient = URLSessionHTTPClient(), requestDelaySeconds: Double = 2.0) {
        self.httpClient = httpClient
        self.requestDelaySeconds = requestDelaySeconds
    }

    public func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        var components = URLComponents(string: "https://www.infoempleo.com/trabajo/")!
        let query = (criteria.targetRoles + criteria.requiredKeywords).joined(separator: " ")
        if !query.isEmpty {
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        }
        guard let url = components.url else { throw PortalError.invalidURL }
        if requestDelaySeconds > 0 {
            try await Task.sleep(for: .seconds(requestDelaySeconds))
        }

        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "text/html"]))
        if response.statusCode == 403 || response.statusCode == 429 {
            throw PortalError.antiBotDetected(portal: .infoempleo)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw PortalError.httpError(statusCode: response.statusCode, message: "Infoempleo HTTP error")
        }

        let html = String(data: response.body, encoding: .utf8) ?? ""
        return ParsingHelpers.extractJSONLDJobPostings(
            from: html,
            portal: .infoempleo,
            defaultBaseURL: "https://www.infoempleo.com/trabajo/"
        )
    }
}
