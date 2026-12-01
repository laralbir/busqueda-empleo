import CryptoKit
import EmpleoCore
import EmpleoPortals
import Foundation

public struct GitHubReleaseInfo: Codable, Sendable, Equatable {
    public let tagName: String
    public let name: String
    public let body: String
    public let htmlURL: URL
    public let publishedAt: Date?
    public let zipAssetName: String?
    public let zipAssetURL: URL?
    public let checksumsURL: URL?

    public init(
        tagName: String,
        name: String,
        body: String,
        htmlURL: URL,
        publishedAt: Date?,
        zipAssetName: String?,
        zipAssetURL: URL?,
        checksumsURL: URL?
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
        self.zipAssetName = zipAssetName
        self.zipAssetURL = zipAssetURL
        self.checksumsURL = checksumsURL
    }
}

public struct UpdateCheckResult: Sendable, Equatable {
    public let currentVersion: String
    public let latestVersion: String
    public let hasUpdate: Bool
    public let release: GitHubReleaseInfo?

    public init(currentVersion: String, latestVersion: String, hasUpdate: Bool, release: GitHubReleaseInfo?) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.hasUpdate = hasUpdate
        self.release = release
    }
}

public enum UpdaterError: Error, LocalizedError, Sendable {
    case missingAsset
    case downloadFailed(Int)
    case checksumMismatch
    case unsupportedInstallLocation(String)

    public var errorDescription: String? {
        switch self {
        case .missingAsset:
            return "El release de GitHub no contiene paquete .zip descargable."
        case .downloadFailed(let code):
            return "Error descargando actualización (HTTP \(code))."
        case .checksumMismatch:
            return "La verificación SHA-256 del paquete ha fallado; actualización abortada por seguridad."
        case .unsupportedInstallLocation(let msg):
            return msg
        }
    }
}

public struct GitHubReleaseUpdater: Sendable {
    private let httpClient: HTTPClient
    private let owner: String
    private let repo: String
    private let currentVersion: String

    public init(
        httpClient: HTTPClient = URLSessionHTTPClient(),
        owner: String = AppVersion.githubOwner,
        repo: String = AppVersion.githubRepo,
        currentVersion: String = AppVersion.current
    ) {
        self.httpClient = httpClient
        self.owner = owner
        self.repo = repo
        self.currentVersion = currentVersion
    }

    public func checkForUpdate() async throws -> UpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") else {
            throw PortalError.invalidURL
        }
        let response = try await httpClient.send(HTTPRequest(
            url: url,
            headers: [
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28"
            ]
        ))
        if response.statusCode == 404 {
            return UpdateCheckResult(currentVersion: currentVersion, latestVersion: currentVersion, hasUpdate: false, release: nil)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw UpdaterError.downloadFailed(response.statusCode)
        }

        let payload = try JSONDecoder().decode(GHReleaseDTO.self, from: response.body)
        let zipAsset = payload.assets.first { $0.name.hasSuffix(".zip") }
        let checksumAsset = payload.assets.first { $0.name == "checksums.txt" }
        let published = payload.publishedAt.flatMap { ISO8601DateFormatter().date(from: $0) }
        let htmlURL = URL(string: payload.htmlURL) ?? URL(string: "https://github.com/\(owner)/\(repo)/releases")!

        let info = GitHubReleaseInfo(
            tagName: payload.tagName,
            name: payload.name ?? payload.tagName,
            body: payload.body ?? "",
            htmlURL: htmlURL,
            publishedAt: published,
            zipAssetName: zipAsset?.name,
            zipAssetURL: zipAsset.flatMap { URL(string: $0.browserDownloadURL) },
            checksumsURL: checksumAsset.flatMap { URL(string: $0.browserDownloadURL) }
        )

        let cleanLatest = payload.tagName.hasPrefix("v") ? String(payload.tagName.dropFirst()) : payload.tagName
        let hasUpdate: Bool
        if let cur = SemVer(string: currentVersion), let lat = SemVer(string: payload.tagName) {
            hasUpdate = cur < lat
        } else {
            hasUpdate = cleanLatest != currentVersion
        }

        return UpdateCheckResult(
            currentVersion: currentVersion,
            latestVersion: cleanLatest,
            hasUpdate: hasUpdate,
            release: info
        )
    }

    public func downloadAndVerify(release: GitHubReleaseInfo, into directory: URL) async throws -> URL {
        guard let zipURL = release.zipAssetURL, let assetName = release.zipAssetName else {
            throw UpdaterError.missingAsset
        }
        let zipResp = try await httpClient.send(HTTPRequest(url: zipURL))
        guard (200..<300).contains(zipResp.statusCode) else {
            throw UpdaterError.downloadFailed(zipResp.statusCode)
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destinationZip = directory.appendingPathComponent(assetName)
        try zipResp.body.write(to: destinationZip, options: .atomic)

        if let checksumsURL = release.checksumsURL {
            let csResp = try await httpClient.send(HTTPRequest(url: checksumsURL))
            guard (200..<300).contains(csResp.statusCode) else {
                throw UpdaterError.downloadFailed(csResp.statusCode)
            }
            let csText = String(data: csResp.body, encoding: .utf8) ?? ""
            if let expected = Self.extractExpectedSHA256(from: csText, assetName: assetName) {
                let valid = try Self.verifySHA256(fileURL: destinationZip, expectedHex: expected)
                if !valid {
                    try? FileManager.default.removeItem(at: destinationZip)
                    throw UpdaterError.checksumMismatch
                }
            }
        }
        return destinationZip
    }

    public func installDownloadedZip(_ zipURL: URL, targetAppURL: URL? = nil) throws {
        let resolvedTarget: URL
        if let targetAppURL {
            resolvedTarget = targetAppURL
        } else if Bundle.main.bundleURL.pathExtension == "app" {
            resolvedTarget = Bundle.main.bundleURL
        } else {
            resolvedTarget = URL(fileURLWithPath: "/Applications/EmpleoRadar.app")
        }

        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("EmpleoRadarUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-xk", zipURL.path, stagingDir.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else {
            throw UpdaterError.unsupportedInstallLocation("No se pudo descomprimir el paquete de actualización.")
        }

        let extractedApp = stagingDir.appendingPathComponent("EmpleoRadar.app")
        guard FileManager.default.fileExists(atPath: extractedApp.path) else {
            throw UpdaterError.missingAsset
        }

        let scriptURL = stagingDir.appendingPathComponent("apply_update.sh")
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        #!/usr/bin/env bash
        set -euo pipefail
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf "\(resolvedTarget.path)"
        ditto "\(extractedApp.path)" "\(resolvedTarget.path)"
        open "\(resolvedTarget.path)"
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let runner = Process()
        runner.executableURL = URL(fileURLWithPath: "/bin/bash")
        runner.arguments = [scriptURL.path]
        try runner.run()
    }

    public static func extractExpectedSHA256(from checksumText: String, assetName: String) -> String? {
        for line in checksumText.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.contains(assetName) else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if let first = parts.first, first.count == 64 {
                return String(first).lowercased()
            }
        }
        return nil
    }

    public static func verifySHA256(fileURL: URL, expectedHex: String) throws -> Bool {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return digest.lowercased() == expectedHex.lowercased()
    }
}

private struct GHReleaseDTO: Decodable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: String
    let publishedAt: String?
    let assets: [GHAssetDTO]

    enum CodingKeys: String, CodingKey {
        case name, body, assets
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case publishedAt = "published_at"
    }
}

private struct GHAssetDTO: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}
