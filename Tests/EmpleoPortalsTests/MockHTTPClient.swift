import Foundation
@testable import EmpleoPortals

actor MockHTTPClient: HTTPClient {
    struct RecordedRequest: Sendable {
        let url: URL
        let method: String
        let headers: [String: String]
        let body: Data?
    }

    private var handler: @Sendable (HTTPRequest) async throws -> HTTPResponse
    private(set) var requests: [RecordedRequest] = []

    init(handler: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(RecordedRequest(url: request.url, method: request.method, headers: request.headers, body: request.body))
        return try await handler(request)
    }
}
