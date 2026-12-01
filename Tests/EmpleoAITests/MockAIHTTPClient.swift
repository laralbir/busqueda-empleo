import Foundation
@testable import EmpleoPortals

actor MockAIHTTPClient: HTTPClient {
    struct RecordedCall: Sendable {
        let url: URL
        let method: String
        let headers: [String: String]
        let bodyText: String
        let timeoutInterval: TimeInterval
    }

    private let handler: @Sendable (HTTPRequest) async throws -> HTTPResponse
    private(set) var calls: [RecordedCall] = []

    init(handler: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let bodyStr = request.body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        calls.append(RecordedCall(url: request.url, method: request.method, headers: request.headers, bodyText: bodyStr, timeoutInterval: request.timeoutInterval))
        return try await handler(request)
    }
}
