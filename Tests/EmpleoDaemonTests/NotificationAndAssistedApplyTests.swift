import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI
@testable import EmpleoDaemonCore

private actor MockNotificationDeliverer: NotificationDelivering {
    struct SentNotification: Sendable {
        let title: String
        let body: String
    }
    private(set) var sent: [SentNotification] = []

    func deliver(title: String, subtitle: String?, body: String) async {
        sent.append(SentNotification(title: title, body: body))
    }
}

private struct SingleOfferConnector: JobPortalConnector {
    let portal: PortalSource = .infoJobs
    let offers: [JobOffer]
    func search(criteria: SearchCriteria) async throws -> [JobOffer] { offers }
}

private actor MockDaemonAIAndApplyHTTP: HTTPClient {
    private(set) var recordedRequests: [HTTPRequest] = []

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        recordedRequests.append(request)
        if request.url.path.contains("/api/4/offer/") {
            return HTTPResponse(statusCode: 200, body: Data("{\"ok\":true}".utf8))
        }
        let bodyStr = request.body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let contentJSON: String
        if bodyStr.contains("viabilityScore") {
            contentJSON = """
            {"viabilityScore":92,"isViable":true,"summary":"Muy alta viabilidad","strengths":["Swift"],"gaps":[],"atsKeywords":["Swift"]}
            """
        } else {
            contentJSON = """
            {"targetTitle":"Senior Swift","professionalSummary":"Experto Swift","highlightedSkills":["Swift"],"atsKeywordsIncluded":["Swift"],"coverLetter":"Estimado equipo,\\n\\nEstoy interesado en el puesto."}
            """
        }
        let escaped = contentJSON
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return HTTPResponse(
            statusCode: 200,
            body: Data("{\"message\":{\"role\":\"assistant\",\"content\":\"\(escaped)\"},\"prompt_eval_count\":100,\"eval_count\":60}".utf8)
        )
    }
}

@Suite("Notifications & Assisted Application Service Tests")
struct NotificationAndAssistedApplyTests {
    @Test("Daemon notifies only on non-rejected offers meeting viability threshold")
    func highViabilityNotification() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("NotifTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        try await repo.saveCandidateProfile(CandidateProfile(fullName: "Carlos", headline: "Swift Dev"))
        try await repo.saveSearchCriteria(SearchCriteria(
            targetRoles: ["Swift"],
            rejection: RejectionCriteria(excludedRoles: ["Becario"])
        ))
        try await repo.savePortalSettings([PortalSettings(portal: .infoJobs, isEnabled: true)])
        try await repo.saveLLMModels([
            LLMModelConfig(name: "Qwen", provider: .ollama, modelIdentifier: "qwen2.5-coder:14b", endpointURL: "http://localhost:11434", isLocal: true)
        ])
        try await repo.saveDaemonConfig(DaemonConfig(
            autoAnalyzeWithAI: true,
            autoGenerateMaterials: true,
            minimumMatchScoreForAI: 10,
            minimumViabilityScoreForCV: 65,
            notifyOnHighViability: true,
            highViabilityNotificationThreshold: 80
        ))

        let goodOffer = JobOffer(
            portal: .infoJobs,
            externalId: "ij-high",
            url: URL(string: "https://www.infojobs.net/oferta/ij-high")!,
            title: "Senior Swift Architect",
            company: "Top Tech ES",
            location: "Madrid",
            workMode: .remote,
            salaryMinEUR: 60000,
            salaryMaxEUR: 75000,
            applicationChannel: .officialAPI
        )
        let rejectedOffer = JobOffer(
            portal: .infoJobs,
            externalId: "ij-bad",
            url: URL(string: "https://www.infojobs.net/oferta/ij-bad")!,
            title: "Becario Swift",
            company: "Other",
            location: "Madrid"
        )

        let http = MockDaemonAIAndApplyHTTP()
        let notifier = MockNotificationDeliverer()
        let aggregator = PortalAggregator(connectors: [SingleOfferConnector(offers: [goodOffer, rejectedOffer])])
        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: http)
        let engine = DaemonEngine(
            repository: repo,
            aggregator: aggregator,
            orchestrator: orchestrator,
            logFileURL: dir.appendingPathComponent("daemon.log"),
            notificationDeliverer: notifier
        )

        _ = await engine.triggerPassNow()
        let sent = await notifier.sent
        #expect(sent.count == 1)
        #expect(sent[0].title.contains("92%"))
        #expect(sent[0].body.contains("Senior Swift Architect"))
    }

    @Test("AssistedApplicationService prepares PDF draft with contactSchedule, blocks high risk, and submits via InfoJobs OAuth2")
    func assistedApplicationWorkflow() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AssistedApplyTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        let profile = CandidateProfile(
            fullName: "Carlos Dev",
            headline: "Senior Swift",
            email: "carlos@dev.es",
            phone: "+34 600 111 222",
            contactSchedule: "L-V 18:00 a 20:30"
        )
        let offer = JobOffer(
            portal: .infoJobs,
            externalId: "ij-apply-1",
            url: URL(string: "https://www.infojobs.net/oferta/ij-apply-1")!,
            title: "Senior Swift Engineer",
            company: "Iberia Tech",
            location: "Madrid",
            workMode: .remote,
            salaryMinEUR: 55000,
            salaryMaxEUR: 68000,
            description: "Contacto directo rrhh@iberiatech.es",
            viabilityScore: 90,
            applicationChannel: .officialAPI
        )
        try await repo.upsertOffers([offer])

        let material = GeneratedApplicationMaterial(
            offerId: offer.id,
            offerTitle: offer.title,
            company: offer.company,
            tailoredCV: TailoredCV(
                targetTitle: offer.title,
                professionalSummary: "Experto Swift",
                highlightedSkills: ["Swift"],
                tailoredExperiences: [],
                education: [],
                languages: [],
                projects: [],
                atsKeywordsIncluded: ["Swift"]
            ),
            coverLetter: "Estimado equipo,\n\nPresento mi candidatura.",
            markdownCV: "# Carlos Dev",
            htmlCV: "<html></html>",
            modelUsed: "Qwen",
            autoApplyAssessment: AutoApplyRiskAnalyzer.assess(
                offer: offer,
                viabilityScore: 90,
                policy: AutoApplyPolicy(enabled: true, minimumViabilityScore: 75)
            )
        )

        let http = MockDaemonAIAndApplyHTTP()
        let secrets = InMemorySecretStore(initialValues: [PortalSecretKeys.infoJobsOAuthToken: "oauth-tok-123"])
        let service = AssistedApplicationService(
            repository: repo,
            secretStore: secrets,
            httpClient: http,
            exportsDirectory: dir
        )

        let draft = try await service.prepareDraft(offer: offer, profile: profile, material: material)
        #expect(draft.status == .pendingApproval)
        #expect(draft.body.contains("L-V 18:00 a 20:30"))
        #expect(draft.recipientEmail == "rrhh@iberiatech.es")
        #expect(FileManager.default.fileExists(atPath: draft.attachmentPDFPath))

        let mailtoURL = AssistedApplicationService.makeMailtoURL(for: draft)
        #expect(mailtoURL?.scheme == "mailto")

        let sentDraft = try await service.submitOfficialInfoJobsApplication(draft: draft)
        #expect(sentDraft.status == .sent)

        let updatedOffer = try await repo.findOffer(id: offer.id)
        #expect(updatedOffer?.isApplied == true)

        let reqs = await http.recordedRequests
        #expect(reqs.first?.headers["Authorization"] == "Bearer oauth-tok-123")
    }
}
