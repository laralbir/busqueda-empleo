import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage

@Suite("EmpleoRepository SQLite Persistence Tests")
struct EmpleoRepositoryTests {
    private func makeTempRepo() async throws -> (EmpleoRepository, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("EmpleoStorageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let dbURL = tempDir.appendingPathComponent("test.sqlite")
        let repo = try await EmpleoRepository(databaseURL: dbURL)
        return (repo, tempDir)
    }

    @Test("Upserts offers without duplicating portal+externalId and preserves user state")
    func upsertAndStateTransitions() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let offer = JobOffer(
            portal: .infoJobs,
            externalId: "ij-42",
            url: URL(string: "https://www.infojobs.net/oferta/ij-42")!,
            title: "Senior iOS Engineer",
            company: "Iberia Apps SL",
            location: "Madrid",
            workMode: .hybrid,
            salaryMinEUR: 50000,
            salaryMaxEUR: 60000
        )

        try await repo.upsertOffers([offer])
        var all = try await repo.listOffers()
        #expect(all.count == 1)
        let savedId = all[0].id

        try await repo.markViewed(offerId: savedId, viewed: true)
        try await repo.markApplied(offerId: savedId, applied: true)

        // Re-upsert same externalId from portal should not reset viewed/applied
        var updatedOffer = offer
        updatedOffer.title = "Senior iOS Engineer (Swift 6)"
        try await repo.upsertOffers([updatedOffer])

        all = try await repo.listOffers()
        #expect(all.count == 1)
        #expect(all[0].isViewed == true)
        #expect(all[0].isApplied == true)
        #expect(all[0].status == .applied)
        #expect(all[0].title == "Senior iOS Engineer (Swift 6)")
    }

    @Test("Marks offers rejected with reasons and supports restoring them")
    func rejectAndRestoreOffer() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let offer = JobOffer(
            portal: .tecnoempleo,
            externalId: "te-9",
            url: URL(string: "https://www.tecnoempleo.com/te-9")!,
            title: "Junior COBOL",
            company: "Legacy Corp",
            location: "Madrid"
        )
        try await repo.upsertOffers([offer])

        try await repo.markRejected(offerId: offer.id, reasons: ["Cargo rechazado: Junior", "Keyword: COBOL"])
        let rejected = try await repo.listOffers(status: .rejected)
        #expect(rejected.count == 1)
        #expect(rejected[0].rejectionReasons.count == 2)

        try await repo.restoreOffer(offerId: offer.id)
        let restored = try await repo.listOffers()
        #expect(restored.first?.status == .new)
        #expect(restored.first?.rejectionReasons.isEmpty == true)
    }

    @Test("Persists banned companies, profile, criteria with rejection rules, models and token ledger")
    func fullConfigurationAndTokenLedger() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Banned company
        let banned = BannedCompany(name: "Spam Consulting SL", reason: "Malas condiciones")
        try await repo.addBannedCompany(banned)
        let bannedList = try await repo.listBannedCompanies()
        #expect(bannedList.count == 1)
        #expect(bannedList[0].name == "Spam Consulting SL")

        // Profile
        let profile = CandidateProfile(
            fullName: "Carlos Dev",
            headline: "Staff Swift Engineer",
            email: "carlos@example.com",
            contactSchedule: "L-V 18:00 a 20:30",
            personalWebsite: "https://carlos.dev",
            portfolioURL: "https://portfolio.carlos.dev",
            experiences: [
                WorkExperience(role: "Lead iOS", company: "MadridTech", startDate: "2022-01", isCurrent: true)
            ],
            skills: [SkillItem(name: "Swift", yearsOfExperience: 8)]
        )
        try await repo.saveCandidateProfile(profile)
        let loadedProfile = try await repo.loadCandidateProfile()
        #expect(loadedProfile == profile)

        // Criteria with rejection rules
        let criteria = SearchCriteria(
            targetRoles: ["Staff Swift"],
            minSalaryEUR: 55000,
            rejection: RejectionCriteria(
                excludedRoles: ["Becario"],
                excludedLanguages: [LanguageExclusion(language: "Alemán", rejectAtOrAboveLevel: nil)]
            )
        )
        try await repo.saveSearchCriteria(criteria)
        let loadedCriteria = try await repo.loadSearchCriteria()
        #expect(loadedCriteria == criteria)

        // LLM Models & Orchestrator
        let localModel = LLMModelConfig(
            name: "Qwen Local",
            provider: .ollama,
            modelIdentifier: "qwen2.5-coder:14b",
            endpointURL: "http://localhost:11434",
            isLocal: true
        )
        let cloudModel = LLMModelConfig(
            name: "Claude Sonnet",
            provider: .claude,
            modelIdentifier: "claude-sonnet-4-5",
            endpointURL: "https://api.anthropic.com/v1/messages",
            isLocal: false,
            inputCostPerMillionUSD: 3.0,
            outputCostPerMillionUSD: 15.0
        )
        try await repo.saveLLMModels([localModel, cloudModel])
        let loadedModels = try await repo.listLLMModels()
        #expect(loadedModels.count == 2)

        // Token ledger aggregates local vs cloud separately
        try await repo.recordTokenUsage(TokenUsageRecord(
            modelId: localModel.id,
            modelName: localModel.name,
            provider: .ollama,
            taskType: .triage,
            inputTokens: 1000,
            outputTokens: 300,
            estimatedCostUSD: 0,
            isLocal: true
        ))
        try await repo.recordTokenUsage(TokenUsageRecord(
            modelId: cloudModel.id,
            modelName: cloudModel.name,
            provider: .claude,
            taskType: .cvGeneration,
            inputTokens: 2000,
            outputTokens: 1000,
            estimatedCostUSD: 0.021,
            isLocal: false
        ))

        let summary = try await repo.tokenUsageSummary()
        #expect(summary.totalLocalTokens == 1300)
        #expect(summary.dailyCloudTokens == 3000)
        #expect(abs(summary.dailyCloudCostUSD - 0.021) < 0.0001)
    }
}
