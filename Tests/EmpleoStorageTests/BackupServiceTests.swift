import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage

@Suite("BackupService Export & Restore Tests")
struct BackupServiceTests {
    @Test("Exports full config, CV profile, rejection rules, AI models, banned companies, offers, CVs, and interview preps and restores cleanly")
    func fullBackupRoundTrip() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BackupTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sourceRepo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("source.sqlite"))
        let targetRepo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("target.sqlite"))

        let profile = CandidateProfile(
            fullName: "Carlos Test",
            headline: "Staff Swift Architect",
            email: "carlos@example.com",
            phone: "+34 600 123 456",
            location: "Madrid",
            contactSchedule: "L-V 18:00-20:30",
            summary: "12 años desarrollando en Apple Silicon y macOS.",
            experiences: [WorkExperience(role: "Lead macOS", company: "Iberia Tech", startDate: "2022-01", isCurrent: true)],
            skills: [SkillItem(name: "Swift 6", yearsOfExperience: 10)]
        )
        let criteria = SearchCriteria(
            targetRoles: ["Staff Swift"],
            minSalaryEUR: 75000,
            locationQuery: "Madrid",
            rejection: RejectionCriteria(excludedRoles: ["Intern"], excludedKeywords: ["WordPress"])
        )
        let extractModel = LLMModelConfig(
            name: "Ollama qwen3:8b",
            provider: .ollama,
            modelIdentifier: "qwen3:8b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.triage, .extraction]
        )
        let orchestrator = OrchestratorConfig(extractionModelId: extractModel.id)
        let mcp = MCPPortalServerConfig(name: "Manfred MCP", transport: .streamableHTTP, endpointURL: "https://mcp.example.com", searchToolName: "search_jobs")
        let offer = JobOffer(
            portal: .manfred,
            externalId: "mf-bak-1",
            url: URL(string: "https://getmanfred.com/1")!,
            title: "Staff Swift",
            company: "Tech ES",
            location: "Madrid",
            workMode: .hybrid,
            semanticScore: 93.0
        )
        let material = GeneratedApplicationMaterial(
            offerId: offer.id,
            offerTitle: offer.title,
            company: offer.company,
            tailoredCV: TailoredCV(
                targetTitle: "Staff Swift",
                professionalSummary: "Resumen",
                highlightedSkills: ["Swift 6"],
                tailoredExperiences: profile.experiences,
                education: [],
                languages: [],
                projects: [],
                atsKeywordsIncluded: ["Swift 6"]
            ),
            coverLetter: "Estimado equipo...",
            markdownCV: "# Carlos Test",
            htmlCV: "<h1>Carlos Test</h1>",
            modelUsed: "qwen3:8b",
            autoApplyAssessment: AutoApplyAssessment(riskLevel: .medium, canAutoApply: false, reasons: ["ATS externo"], recommendedAction: "Confirmar")
        )
        let prep = InterviewPrepGuide(
            offerId: offer.id,
            offerTitle: offer.title,
            company: offer.company,
            roleSummary: "Entrevista de arquitectura",
            modelUsed: "qwen3:8b"
        )

        try await sourceRepo.saveCandidateProfile(profile)
        try await sourceRepo.saveSearchCriteria(criteria)
        try await sourceRepo.saveMCPPortalServers([mcp])
        try await sourceRepo.saveLLMModels([extractModel])
        try await sourceRepo.saveOrchestratorConfig(orchestrator)
        try await sourceRepo.addBannedCompany(BannedCompany(name: "NoGracias SL", reason: "Malas referencias"))
        try await sourceRepo.upsertOffers([offer])
        try await sourceRepo.saveGeneratedMaterial(material)
        try await sourceRepo.saveInterviewPrep(prep)

        let backupFile = dir.appendingPathComponent("backup.json")
        let exported = try await BackupService.writeBackupFile(from: sourceRepo, to: backupFile, includeOffersAndMaterials: true)
        #expect(exported.includesOffersAndMaterials == true)

        let restoredArchive = try await BackupService.restoreBackup(from: backupFile, into: targetRepo, restoreOffersAndMaterials: true)
        #expect(restoredArchive.profile.fullName == "Carlos Test")
        #expect(restoredArchive.profile.contactSchedule == "L-V 18:00-20:30")

        let loadedProfile = try await targetRepo.loadCandidateProfile()
        #expect(loadedProfile.experiences.count == 1)
        #expect(try await targetRepo.loadSearchCriteria().rejection.excludedKeywords == ["WordPress"])
        #expect(try await targetRepo.listMCPPortalServers().count == 1)
        #expect(try await targetRepo.loadOrchestratorConfig().extractionModelId == extractModel.id)
        #expect(try await targetRepo.listBannedCompanies().map(\.name) == ["NoGracias SL"])
        #expect(try await targetRepo.listOffers().first?.semanticScore == 93.0)
        #expect(try await targetRepo.listGeneratedMaterials().count == 1)
        #expect(try await targetRepo.listInterviewPreps().count == 1)
    }

    @Test("Supports config-only backup excluding offers and materials")
    func configOnlyBackup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BackupCfgOnly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sourceRepo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("src.sqlite"))
        try await sourceRepo.saveCandidateProfile(CandidateProfile(fullName: "Solo Config"))
        try await sourceRepo.upsertOffers([
            JobOffer(portal: .remotive, externalId: "r-1", url: URL(string: "https://example.com")!, title: "Dev", company: "Co", location: "Madrid")
        ])

        let archive = try await BackupService.exportBackup(from: sourceRepo, includeOffersAndMaterials: false)
        #expect(archive.profile.fullName == "Solo Config")
        #expect(archive.includesOffersAndMaterials == false)
        #expect(archive.offers.isEmpty)
        #expect(archive.generatedMaterials.isEmpty)
    }
}
