import EmpleoCore
import Foundation

public struct HTTPRequest: Sendable {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    public var timeoutInterval: TimeInterval

    public init(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeoutInterval: TimeInterval = 30
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.timeoutInterval = timeoutInterval
    }
}

public struct HTTPResponse: Sendable {
    public var statusCode: Int
    public var body: Data

    public init(statusCode: Int, body: Data) {
        self.statusCode = statusCode
        self.body = body
    }
}

public protocol HTTPClient: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public struct URLSessionHTTPClient: HTTPClient {
    public static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }()

    private let session: URLSession

    public init(session: URLSession = URLSessionHTTPClient.defaultSession) {
        self.session = session
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.timeoutInterval = request.timeoutInterval
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        if urlRequest.value(forHTTPHeaderField: "User-Agent") == nil {
            urlRequest.setValue("EmpleoRadar/\(AppVersion.current) (macOS; +https://github.com/laralbir/busqueda-empleo)", forHTTPHeaderField: "User-Agent")
        }

        let (data, response) = try await session.data(for: urlRequest)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        return HTTPResponse(statusCode: statusCode, body: data)
    }
}

public enum PortalSecretKeys {
    public static let infoJobsClientId = "portal.infojobs.client_id"
    public static let infoJobsClientSecret = "portal.infojobs.client_secret"
    public static let infoJobsOAuthToken = "portal.infojobs.oauth_token"
    public static let adzunaAppId = "portal.adzuna.app_id"
    public static let adzunaAppKey = "portal.adzuna.app_key"
    public static let joobleAPIKey = "portal.jooble.api_key"
}

public enum PortalError: Error, LocalizedError, Sendable {
    case missingCredentials(portal: PortalSource)
    case invalidURL
    case httpError(statusCode: Int, message: String)
    case parsingError(String)
    case antiBotDetected(portal: PortalSource)

    public var errorDescription: String? {
        switch self {
        case .missingCredentials(let portal):
            return "Faltan credenciales para \(portal.displayName) en el Llavero."
        case .invalidURL:
            return "URL inválida al construir la consulta."
        case .httpError(let code, let msg):
            return "Error HTTP \(code): \(msg)"
        case .parsingError(let msg):
            return "Error procesando respuesta: \(msg)"
        case .antiBotDetected(let portal):
            return "Protección anti-bot detectada en \(portal.displayName); petición cancelada respetuosamente."
        }
    }
}

public protocol JobPortalConnector: Sendable {
    var portal: PortalSource { get }
    func search(criteria: SearchCriteria) async throws -> [JobOffer]
}
