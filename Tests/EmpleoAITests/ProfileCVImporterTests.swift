import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("Profile CV Importer Tests")
struct ProfileCVImporterTests {
    @Test("Extracts text from real CoreText PDF and imports structured profile via AIOrchestrator")
    func importFromPDFWithAI() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ProfileImporterTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sourceProfile = CandidateProfile(
            fullName: "Elena Navarro",
            headline: "Staff iOS & macOS Architect",
            email: "elena@navarro.dev",
            phone: "+34 611 222 333",
            location: "Barcelona, España",
            contactSchedule: "L-V 18:00 a 20:30",
            summary: "10 años en desarrollo Apple.",
            personalWebsite: "https://elenanavarro.dev",
            experiences: [
                WorkExperience(role: "Lead iOS", company: "AppBCN SL", startDate: "2021-01", isCurrent: true)
            ],
            skills: [SkillItem(name: "Swift", yearsOfExperience: 10)]
        )
        let dummyCV = TailoredCV(
            targetTitle: sourceProfile.headline,
            professionalSummary: sourceProfile.summary,
            highlightedSkills: ["Swift"],
            tailoredExperiences: sourceProfile.experiences,
            education: [],
            languages: [LanguageRequirement(language: "Inglés", minimumLevel: .c1)],
            projects: [],
            atsKeywordsIncluded: ["Swift"]
        )
        let pdfData = try ATSPDFRenderer.render(profile: sourceProfile, cv: dummyCV)
        let pdfURL = dir.appendingPathComponent("cv-elena.pdf")
        try pdfData.write(to: pdfURL)

        let extractedText = try ProfileCVImporter.extractText(from: pdfURL)
        let normalizedPDFText = extractedText.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        #expect(normalizedPDFText.contains("Elena Navarro"))
        #expect(normalizedPDFText.contains("L-V 18:00 a 20:30"))

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        try await repo.saveLLMModels([
            LLMModelConfig(name: "Qwen", provider: .ollama, modelIdentifier: "qwen2.5-coder:14b", endpointURL: "http://localhost:11434", isLocal: true)
        ])

        let mockJSON = """
        {
          "fullName": "Elena Navarro",
          "headline": "Staff iOS & macOS Architect",
          "email": "elena@navarro.dev",
          "phone": "+34 611 222 333",
          "location": "Barcelona, España",
          "contactSchedule": "L-V 18:00 a 20:30",
          "summary": "10 años en desarrollo Apple.",
          "personalWebsite": "https://elenanavarro.dev",
          "portfolioURL": null,
          "linkedInURL": null,
          "gitHubURL": null,
          "experiences": [
            { "role": "Lead iOS", "company": "AppBCN SL", "location": "Barcelona", "startDate": "2021-01", "endDate": null, "isCurrent": true, "summary": "Liderazgo técnico", "highlights": [], "technologies": ["Swift"] }
          ],
          "education": [],
          "skills": [{ "name": "Swift", "category": "Técnica", "yearsOfExperience": 10 }],
          "languages": [{ "language": "Inglés", "minimumLevel": "C1" }],
          "projects": []
        }
        """
        let escaped = mockJSON
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        let mockHTTP = MockAIHTTPClient { _ in
            let resp = """
            {"message":{"role":"assistant","content":"\(escaped)"},"prompt_eval_count":200,"eval_count":150}
            """
            return HTTPResponse(statusCode: 200, body: Data(resp.utf8))
        }
        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: mockHTTP)

        let imported = try await ProfileCVImporter.importProfile(from: pdfURL, orchestrator: orchestrator)
        #expect(imported.fullName == "Elena Navarro")
        #expect(imported.contactSchedule == "L-V 18:00 a 20:30")
        #expect(imported.experiences.first?.company == "AppBCN SL")
        #expect(imported.skills.first?.name == "Swift")
    }

    @Test("Heuristic offline parser extracts contact details, schedule and links from Markdown CV")
    func heuristicFallbackFromMarkdown() throws {
        let md = """
        # Carlos Martínez
        Senior Swift Developer
        Madrid, España · carlos@dev.es · +34 600 999 888
        Horario de contacto: Lunes a Viernes de 18:30 a 20:30
        https://github.com/carlosm
        https://linkedin.com/in/carlosm
        Inglés C1, Español C2
        """
        let profile = ProfileCVImporter.parseHeuristically(from: md)
        #expect(profile.fullName == "Carlos Martínez")
        #expect(profile.email == "carlos@dev.es")
        #expect(profile.phone.contains("600"))
        #expect(profile.contactSchedule?.contains("18:30") == true)
        #expect(profile.gitHubURL == "https://github.com/carlosm")
        #expect(profile.linkedInURL == "https://linkedin.com/in/carlosm")
        #expect(profile.languages.contains { $0.language == "Inglés" && $0.minimumLevel == .c1 })
    }
}
