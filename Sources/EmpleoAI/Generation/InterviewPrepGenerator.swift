import EmpleoCore
import Foundation

public struct InterviewPrepGenerator: Sendable {
    private let orchestrator: AIOrchestrator

    public init(orchestrator: AIOrchestrator) {
        self.orchestrator = orchestrator
    }

    public func generate(
        offer: JobOffer,
        profile: CandidateProfile,
        gaps: [String] = []
    ) async throws -> InterviewPrepGuide {
        let systemPrompt = """
        Eres un preparador experto de entrevistas técnicas y conductuales en España.
        Basándote EXCLUSIVAMENTE en el perfil real del candidato y en la vacante, genera una guía práctica en español.
        Responde SOLO con un objeto JSON válido:
        {
          "roleSummary": "Resumen del enfoque de la entrevista en 2-3 frases",
          "technicalQuestions": [
            {"category": "Arquitectura / Stack", "question": "...", "suggestedAnswer": "..."}
          ],
          "behavioralQuestions": [
            {"category": "STAR / Liderazgo", "question": "...", "suggestedAnswer": "..."}
          ],
          "questionsToAskCompany": ["Pregunta 1...", "Pregunta 2..."],
          "gapMitigationTips": ["Consejo 1..."],
          "salaryNegotiationTips": ["Consejo salario EUR..."]
        }
        """

        let salaryRange: String
        if offer.salaryMinEUR != nil || offer.salaryMaxEUR != nil {
            salaryRange = "\(offer.salaryMinEUR.map(String.init) ?? "?")-\(offer.salaryMaxEUR.map(String.init) ?? "?") EUR (\(offer.salaryPeriod.rawValue))"
        } else {
            salaryRange = "No especificado"
        }

        let userPrompt = """
        VACANTE: \(offer.title) en \(offer.company) (\(offer.location), \(offer.workMode.displayName))
        SALARIO OFERTA: \(salaryRange)
        REQUISITOS: \(offer.requirements.joined(separator: ", "))
        DESCRIPCIÓN: \(offer.description.prefix(3500))

        CANDIDATO: \(profile.fullName) · \(profile.headline)
        RESUMEN: \(profile.summary)
        SKILLS: \(profile.skills.map(\.name).joined(separator: ", "))
        EXPERIENCIA RECIENTE: \(profile.experiences.prefix(3).map { "\($0.role) en \($0.company): \($0.summary)" }.joined(separator: " | "))
        BRECHAS DETECTADAS: \(gaps.isEmpty ? "Ninguna destacada" : gaps.joined(separator: ", "))
        """

        let execution = try await orchestrator.execute(
            task: .interviewPrep,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt
        )

        let jsonStr = LLMCostCalculator.extractJSONObject(from: execution.response.content)
        if let data = jsonStr.data(using: .utf8),
           let dto = try? JSONDecoder().decode(InterviewPrepDTO.self, from: data) {
            return InterviewPrepGuide(
                offerId: offer.id,
                offerTitle: offer.title,
                company: offer.company,
                roleSummary: dto.roleSummary ?? "Guía de entrevista para \(offer.title) en \(offer.company).",
                technicalQuestions: (dto.technicalQuestions ?? []).map {
                    InterviewQA(category: $0.category ?? "Técnica", question: $0.question, suggestedAnswer: $0.suggestedAnswer)
                },
                behavioralQuestions: (dto.behavioralQuestions ?? []).map {
                    InterviewQA(category: $0.category ?? "STAR", question: $0.question, suggestedAnswer: $0.suggestedAnswer)
                },
                questionsToAskCompany: dto.questionsToAskCompany ?? [],
                gapMitigationTips: dto.gapMitigationTips ?? [],
                salaryNegotiationTips: dto.salaryNegotiationTips ?? [],
                modelUsed: execution.model.name
            )
        }

        return InterviewPrepGuide(
            offerId: offer.id,
            offerTitle: offer.title,
            company: offer.company,
            roleSummary: String(execution.response.content.prefix(900)),
            technicalQuestions: [
                InterviewQA(
                    category: "Técnica",
                    question: "Profundiza en tu experiencia con \(profile.skills.prefix(3).map(\.name).joined(separator: ", ")) aplicada a \(offer.title).",
                    suggestedAnswer: "Explica un proyecto real de tu trayectoria con métricas concretas de impacto."
                )
            ],
            behavioralQuestions: [
                InterviewQA(
                    category: "STAR",
                    question: "Describe un reto técnico complejo reciente y cómo lo resolviste.",
                    suggestedAnswer: "Estructura en Situación, Tarea, Acción tomada y Resultado medible."
                )
            ],
            questionsToAskCompany: ["¿Cómo está organizado el equipo técnico y cuál será mi foco los primeros 90 días?"],
            gapMitigationTips: gaps,
            salaryNegotiationTips: ["Ancla la negociación en valor aportado y banda salarial neta/bruta anual en España."],
            modelUsed: execution.model.name
        )
    }
}

private struct InterviewPrepDTO: Decodable {
    let roleSummary: String?
    let technicalQuestions: [QADTO]?
    let behavioralQuestions: [QADTO]?
    let questionsToAskCompany: [String]?
    let gapMitigationTips: [String]?
    let salaryNegotiationTips: [String]?

    struct QADTO: Decodable {
        let category: String?
        let question: String
        let suggestedAnswer: String
    }
}
