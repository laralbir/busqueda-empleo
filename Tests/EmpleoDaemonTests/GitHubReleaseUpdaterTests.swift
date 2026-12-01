import CryptoKit
import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoPortals
@testable import EmpleoDaemonCore

private actor MockReleaseHTTPClient: HTTPClient {
    let responses: [String: HTTPResponse]
    init(responses: [String: HTTPResponse]) { self.responses = responses }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        if let resp = responses[request.url.absoluteString] {
            return resp
        }
        return HTTPResponse(statusCode: 404, body: Data())
    }
}

@Suite("GitHub Release Updater Tests")
struct GitHubReleaseUpdaterTests {
    @Test("Detects newer SemVer GitHub release and verifies SHA-256 checksums")
    func releaseCheckAndChecksumVerification() async throws {
        let assetContent = Data("fake-zip-archive-bytes".utf8)
        let digest = SHA256.hash(data: assetContent).map { String(format: "%02x", $0) }.joined()
        let checksumText = "\(digest)  EmpleoRadar-v0.2.0-macos-arm64.zip\n"

        let releaseJSON = """
        {
          "tag_name": "v0.2.0",
          "name": "EmpleoRadar v0.2.0",
          "body": "- Mejora en filtros de rechazo\\n- Soporte Ollama mejorado",
          "html_url": "https://github.com/laralbir/busqueda-empleo/releases/tag/v0.2.0",
          "published_at": "2026-12-02T10:00:00Z",
          "assets": [
            {
              "name": "EmpleoRadar-v0.2.0-macos-arm64.zip",
              "browser_download_url": "https://github.com/laralbir/busqueda-empleo/releases/download/v0.2.0/EmpleoRadar-v0.2.0-macos-arm64.zip",
              "size": \(assetContent.count)
            },
            {
              "name": "checksums.txt",
              "browser_download_url": "https://github.com/laralbir/busqueda-empleo/releases/download/v0.2.0/checksums.txt",
              "size": \(checksumText.utf8.count)
            }
          ]
        }
        """

        let http = MockReleaseHTTPClient(responses: [
            "https://api.github.com/repos/laralbir/busqueda-empleo/releases/latest": HTTPResponse(statusCode: 200, body: Data(releaseJSON.utf8)),
            "https://github.com/laralbir/busqueda-empleo/releases/download/v0.2.0/EmpleoRadar-v0.2.0-macos-arm64.zip": HTTPResponse(statusCode: 200, body: assetContent),
            "https://github.com/laralbir/busqueda-empleo/releases/download/v0.2.0/checksums.txt": HTTPResponse(statusCode: 200, body: Data(checksumText.utf8))
        ])

        let updater = GitHubReleaseUpdater(httpClient: http, currentVersion: "0.1.0")
        let check = try await updater.checkForUpdate()
        #expect(check.hasUpdate == true)
        #expect(check.latestVersion == "0.2.0")
        #expect(check.release?.zipAssetURL != nil)

        let tempZip = FileManager.default.temporaryDirectory.appendingPathComponent("test-update-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: tempZip) }
        try assetContent.write(to: tempZip)

        let expectedHash = GitHubReleaseUpdater.extractExpectedSHA256(from: checksumText, assetName: "EmpleoRadar-v0.2.0-macos-arm64.zip")
        #expect(expectedHash == digest)
        #expect(try GitHubReleaseUpdater.verifySHA256(fileURL: tempZip, expectedHex: digest) == true)
        #expect(try GitHubReleaseUpdater.verifySHA256(fileURL: tempZip, expectedHex: String(repeating: "0", count: 64)) == false)
    }
}
