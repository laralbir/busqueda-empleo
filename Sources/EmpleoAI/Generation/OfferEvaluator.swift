import EmpleoCore
import Foundation

public struct OfferEvaluator: Sendable {
    private let orchestrator: AIOrchestrator

    public init(orchestrator: AIOrchestrator) {
        self.orchestrator = orchestrator
    }

    public func evaluate(
        offer: JobOffer,
        profile: CandidateProfile,
        minimumViableScore: Double = 65
    ) async throws -> OfferAnalysisResult {
        let systemPrompt = """
        Eres un reclutador técnico senior y especialista en filtros ATS en España.
        Analiza la viabilidad real del candidato para la oferta dada.
        Responde EXCLUSIVAMENTE con un objeto JSON válido con las claves:
        {
          "viabilityScore": 0-100,
          "isViable": true/false,
          "summary": "resumen conciso en español",
          "strengths": ["..."],
          "gaps": ["..."],
          "atsKeywords": ["..."]
        }
        """

        let skillsText = profile.skills.map { "\($0.name) (\($0.yearsOfExperience) años)" }.joined(separator: ", ")
        let expText = profile.experiences.map { "\($0.role) en \($0.company) (\($0.startDate)-\($0.endDate ?? "Actual"))" }.joined(separator: "; ")

        let userPrompt = """
        OFERTA:
        Título: \(offer.title)
        Empresa: \(offer.company)
        Ubicación: \(offer.location) (\(offer.workMode.displayName))
        Salario EUR: \(offer.salaryMinEUR.map(String.init) ?? "?") - \(offer.salaryMaxEUR.map(String.init) ?? "?")
        Descripción: \(offer.description)
        Requisitos: \(offer.requirements.joined(separator: ", "))

        CANDIDATO:
        Nombre: \(profile.fullName) | Titular: \(profile.headline)
        Resumen: \(profile.summary)
        Habilidades: \(skillsText)
        Experiencia: \(expText)
        Idiomas: \(profile.languages.map { "\($0.language) \($0.minimumLevel.rawValue)" }.joined(separator: ", "))
        """

        let execution = try await orchestrator.execute(task: .deepAnalysis, systemPrompt: systemPrompt, userPrompt: userPrompt)
        let jsonStr = LLMCostCalculator.extractJSONObject(from: execution.response.content)
        guard let data = jsonStr.data(using: .utf8),
              let payload = try? JSONDecoder().decode(OfferEvalPayload.self, from: data) else {
            throw AIError.invalidResponse("No se pudo parsear JSON de evaluación de viabilidad.")
        }

        return OfferAnalysisResult(
            viabilityScore: payload.viabilityScore,
            isViable: payload.isViable && payload.viabilityScore >= minimumViableScore,
            summary: payload.summary,
            strengths: payload.strengths ?? [],
            gaps: payload.gaps ?? [],
            atsKeywords: payload.atsKeywords ?? [],
            modelUsed: execution.model.name
        )
    }
}

private struct OfferEvalPayload: Decodable {
    let viabilityScore: Double
    let isViable: Bool
    let summary: String
    let strengths: [String]?
    let gaps: [String]?
    let atsKeywords: [String]?
}
