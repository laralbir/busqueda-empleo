import Foundation
import PDFKit
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("CV Generator, Offer Evaluator & ATS PDF Renderer Tests")
struct CVGeneratorAndPDFTests {
    private func sampleProfile() -> CandidateProfile {
        CandidateProfile(
            fullName: "Carlos García",
            headline: "Senior Swift & macOS Engineer",
            email: "carlos@example.com",
            phone: "+34 600 123 456",
            location: "Madrid, España",
            contactSchedule: "L-V 18:00-20:30",
            summary: "Ingeniero de software con 8 años de experiencia desarrollando apps nativas macOS e iOS en Swift.",
            personalWebsite: "https://carlosgarcia.dev",
            portfolioURL: "https://portfolio.carlosgarcia.dev",
            linkedInURL: "https://linkedin.com/in/carlosgarcia",
            gitHubURL: "https://github.com/carlosgarcia",
            experiences: [
                WorkExperience(
                    role: "Staff Swift Engineer",
                    company: "FinTech Madrid SL",
                    location: "Madrid",
                    startDate: "2022-03",
                    isCurrent: true,
                    summary: "Liderazgo técnico de aplicación macOS nativa.",
                    highlights: ["Reducción del 40% en latencia de arranque", "Arquitectura Swift 6 modular"],
                    technologies: ["Swift", "SwiftUI", "SQLite", "CoreText"]
                )
            ],
            education: [
                EducationItem(degree: "Grado en Ingeniería Informática", institution: "UPM", startYear: "2013", endYear: "2017")
            ],
            skills: [
                SkillItem(name: "Swift", yearsOfExperience: 8),
                SkillItem(name: "SwiftUI", yearsOfExperience: 5),
                SkillItem(name: "macOS AppKit", yearsOfExperience: 6)
            ],
            languages: [
                LanguageRequirement(language: "Español", minimumLevel: .c2),
                LanguageRequirement(language: "Inglés", minimumLevel: .c1)
            ],
            projects: [
                PortfolioProject(name: "EmpleoRadar", url: "https://github.com/laralbir/busqueda-empleo", description: "App nativa macOS")
            ]
        )
    }

    private func sampleOffer() -> JobOffer {
        JobOffer(
            portal: .infoJobs,
            externalId: "ij-500",
            url: URL(string: "https://www.infojobs.net/oferta/ij-500")!,
            title: "Senior macOS Swift Developer",
            company: "Tech Iberia",
            location: "Madrid",
            workMode: .hybrid,
            salaryMinEUR: 58000,
            salaryMaxEUR: 70000,
            description: "Buscamos experto en Swift 6, SwiftUI, SQLite y arquitectura macOS.",
            requirements: ["Swift 6", "SwiftUI", "SQLite"],
            applicationChannel: .officialAPI
        )
    }

    @Test("Evaluates offer viability and generates tailored CV, cover letter and valid selectable ATS PDF")
    func evaluationGenerationAndPDF() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("EmpleoCVTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        let localModel = LLMModelConfig(
            name: "Qwen Local",
            provider: .ollama,
            modelIdentifier: "qwen2.5-coder:14b",
            endpointURL: "http://localhost:11434",
            isLocal: true
        )
        try await repo.saveLLMModels([localModel])

        let httpMock = MockAIHTTPClient { req in
            let bodyStr = req.body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let contentJSON: String
            if bodyStr.contains("viabilityScore") {
                contentJSON = """
                {
                  "viabilityScore": 91,
                  "isViable": true,
                  "summary": "Encaje sobresaliente en Swift 6, SwiftUI y macOS.",
                  "strengths": ["8 años en Swift", "Experiencia directa en macOS y SQLite"],
                  "gaps": [],
                  "atsKeywords": ["Swift 6", "SwiftUI", "macOS", "SQLite"]
                }
                """
            } else {
                contentJSON = """
                {
                  "targetTitle": "Senior macOS Swift Developer",
                  "professionalSummary": "Ingeniero Senior especializado en Swift 6, SwiftUI y aplicaciones nativas macOS con experiencia en SQLite.",
                  "highlightedSkills": ["Swift 6", "SwiftUI", "macOS AppKit", "SQLite"],
                  "atsKeywordsIncluded": ["Swift 6", "SwiftUI", "macOS", "SQLite"],
                  "coverLetter": "Estimado equipo de Tech Iberia,\\n\\nLes escribo para presentar mi candidatura al puesto de Senior macOS Swift Developer..."
                }
                """
            }
            let escaped = contentJSON
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            let resp = """
            {
              "message": { "role": "assistant", "content": "\(escaped)" },
              "prompt_eval_count": 300,
              "eval_count": 200
            }
            """
            return HTTPResponse(statusCode: 200, body: Data(resp.utf8))
        }

        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: httpMock)
        let profile = sampleProfile()
        let offer = sampleOffer()

        let evaluator = OfferEvaluator(orchestrator: orchestrator)
        let analysis = try await evaluator.evaluate(offer: offer, profile: profile, minimumViableScore: 65)
        #expect(analysis.isViable == true)
        #expect(analysis.viabilityScore == 91)
        #expect(analysis.atsKeywords.contains("Swift 6"))

        let generator = ATSCVGenerator(orchestrator: orchestrator)
        let material = try await generator.generate(
            offer: offer,
            profile: profile,
            analysis: analysis,
            autoApplyPolicy: AutoApplyPolicy(enabled: true, minimumViabilityScore: 80)
        )

        #expect(material.tailoredCV.tailoredExperiences.count == 1)
        #expect(material.tailoredCV.tailoredExperiences[0].company == "FinTech Madrid SL")
        #expect(material.markdownCV.contains("Carlos García"))
        #expect(material.markdownCV.contains("L-V 18:00-20:30"))
        #expect(material.htmlCV.contains("<html"))
        #expect(material.htmlCV.contains("L-V 18:00-20:30"))
        #expect(material.autoApplyAssessment.riskLevel == .low)

        let pdfData = try ATSPDFRenderer.render(profile: profile, cv: material.tailoredCV)
        let pdfDoc = PDFDocument(data: pdfData)
        #expect(pdfDoc != nil)
        #expect((pdfDoc?.pageCount ?? 0) >= 1)
        let extractedText = pdfDoc?.string ?? ""
        #expect(extractedText.contains("Carlos García"))
        #expect(extractedText.contains("L-V 18:00-20:30"))
        #expect(extractedText.contains("Swift 6"))
        #expect(extractedText.contains("FinTech Madrid SL"))
    }
}
