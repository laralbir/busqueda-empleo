import EmpleoAI
import EmpleoCore
import EmpleoPortals
import EmpleoStorage
import Foundation

public enum AssistedApplyError: Error, LocalizedError, Sendable {
    case blockedByRiskPolicy(AutoApplyRiskLevel, [String])
    case missingOAuthToken
    case invalidOfferForAPI
    case apiError(Int, String)

    public var errorDescription: String? {
        switch self {
        case .blockedByRiskPolicy(let level, let reasons):
            return "Envío bloqueado por riesgo '\(level.displayName)': \(reasons.joined(separator: "; "))"
        case .missingOAuthToken:
            return "Falta el token OAuth2 de InfoJobs en Keychain."
        case .invalidOfferForAPI:
            return "Esta oferta no pertenece al canal oficial de InfoJobs API."
        case .apiError(let code, let body):
            return "Error enviando candidatura InfoJobs API (HTTP \(code)): \(body.prefix(200))"
        }
    }
}

public struct AssistedApplicationService: Sendable {
    private let repository: EmpleoRepository
    private let secretStore: SecretStore
    private let httpClient: HTTPClient
    private let exportsDirectory: URL

    public init(
        repository: EmpleoRepository,
        secretStore: SecretStore,
        httpClient: HTTPClient = URLSessionHTTPClient(),
        exportsDirectory: URL = AppPaths.exportsDirectory
    ) {
        self.repository = repository
        self.secretStore = secretStore
        self.httpClient = httpClient
        self.exportsDirectory = exportsDirectory
    }

    public func prepareDraft(
        offer: JobOffer,
        profile: CandidateProfile,
        material: GeneratedApplicationMaterial
    ) async throws -> ApplicationDraft {
        try FileManager.default.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        let pdfData = try ATSPDFRenderer.render(profile: profile, cv: material.tailoredCV)
        let safeTitle = offer.title.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let pdfURL = exportsDirectory.appendingPathComponent("CV-\(safeTitle)-\(offer.id.uuidString.prefix(8)).pdf")
        try pdfData.write(to: pdfURL, options: .atomic)

        var body = material.coverLetter.trimmingCharacters(in: .whitespacesAndNewlines)
        if let schedule = profile.contactSchedule?.trimmingCharacters(in: .whitespacesAndNewlines),
           !schedule.isEmpty,
           !body.contains(schedule) {
            body += "\n\nHorario preferido de contacto: \(schedule)"
        }
        if let phone = profile.phone.trimmingCharacters(in: .whitespacesAndNewlines) as String?, !phone.isEmpty {
            body += "\nTeléfono: \(phone)"
        }

        let recipientEmail = ParsingHelpers.extractEmail(from: offer.description)
        let channel: ApplicationChannel = recipientEmail != nil ? .emailDirect : offer.applicationChannel
        let infoJobsId = offer.portal == .infoJobs ? offer.externalId : nil

        let draft = ApplicationDraft(
            offerId: offer.id,
            offerTitle: offer.title,
            company: offer.company,
            channel: channel,
            recipientEmail: recipientEmail,
            subject: "Candidatura: \(offer.title) — \(profile.fullName)",
            body: body,
            attachmentPDFPath: pdfURL.path,
            infoJobsOfferId: infoJobsId,
            riskAssessment: material.autoApplyAssessment,
            status: .pendingApproval
        )
        try await repository.saveApplicationDraft(draft)
        return draft
    }

    public static func makeMailtoURL(for draft: ApplicationDraft) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = draft.recipientEmail ?? ""
        components.queryItems = [
            URLQueryItem(name: "subject", value: draft.subject),
            URLQueryItem(name: "body", value: draft.body)
        ]
        return components.url
    }

    public func submitOfficialInfoJobsApplication(draft: ApplicationDraft) async throws -> ApplicationDraft {
        if draft.riskAssessment.riskLevel == .prohibited || draft.riskAssessment.riskLevel == .high {
            throw AssistedApplyError.blockedByRiskPolicy(draft.riskAssessment.riskLevel, draft.riskAssessment.reasons)
        }
        guard let externalId = draft.infoJobsOfferId, !externalId.isEmpty else {
            throw AssistedApplyError.invalidOfferForAPI
        }
        guard let oauthToken = try await secretStore.getSecret(forKey: PortalSecretKeys.infoJobsOAuthToken),
              !oauthToken.isEmpty else {
            throw AssistedApplyError.missingOAuthToken
        }

        guard let url = URL(string: "https://api.infojobs.net/api/4/offer/\(externalId)/application") else {
            throw PortalError.invalidURL
        }
        let payload: [String: Any] = [
            "coverLetter": [
                "text": draft.body
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: [
                "Authorization": "Bearer \(oauthToken)",
                "Content-Type": "application/json",
                "Accept": "application/json"
            ],
            body: bodyData
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AssistedApplyError.apiError(response.statusCode, String(data: response.body, encoding: .utf8) ?? "")
        }

        var updated = draft
        updated.status = .sent
        updated.sentAt = Date()
        try await repository.saveApplicationDraft(updated)
        try await repository.markApplied(offerId: draft.offerId, applied: true, at: Date())
        return updated
    }
}
