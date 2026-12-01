import EmpleoCore
import Foundation

public struct EmbeddingService: Sendable {
    private let orchestrator: AIOrchestrator

    public init(orchestrator: AIOrchestrator) {
        self.orchestrator = orchestrator
    }

    public static func cosineSimilarity(_ a: [Double], _ b: [Double]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 0 }
        var dot = 0.0
        var normA = 0.0
        var normB = 0.0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }
        let denom = sqrt(normA) * sqrt(normB)
        guard denom > 0 else { return 0 }
        let raw = dot / denom
        return min(max(raw, 0.0), 1.0)
    }

    public static func normalizedScore(similarity: Double) -> Double {
        (min(max(similarity, 0.0), 1.0) * 100.0).rounded()
    }

    public static func buildProfileDocument(_ profile: CandidateProfile) -> String {
        let skills = profile.skills.map(\.name).joined(separator: ", ")
        let langs = profile.languages.map { "\($0.language) (\($0.minimumLevel.rawValue))" }.joined(separator: ", ")
        let exps = profile.experiences.prefix(4).map { "\($0.role) en \($0.company): \($0.summary)" }.joined(separator: " | ")
        return """
        Perfil profesional: \(profile.headline)
        Resumen: \(profile.summary)
        Habilidades: \(skills)
        Idiomas: \(langs)
        Experiencia: \(exps)
        """
    }

    public static func buildOfferDocument(_ offer: JobOffer) -> String {
        let langs = offer.requiredLanguages.map { "\($0.language) (\($0.minimumLevel.rawValue))" }.joined(separator: ", ")
        let reqs = offer.requirements.joined(separator: ", ")
        return """
        Puesto: \(offer.title)
        Empresa: \(offer.company) · Ubicación: \(offer.location) (\(offer.workMode.displayName))
        Idiomas requeridos: \(langs)
        Requisitos: \(reqs)
        Descripción: \(offer.description.prefix(3500))
        """
    }

    public func computeSemanticMatch(profile: CandidateProfile, offer: JobOffer) async throws -> Double {
        let profileDoc = Self.buildProfileDocument(profile)
        let offerDoc = Self.buildOfferDocument(offer)
        let profileEmbed = try await orchestrator.embed(text: profileDoc)
        let offerEmbed = try await orchestrator.embed(text: offerDoc)
        let sim = Self.cosineSimilarity(profileEmbed.response.vector, offerEmbed.response.vector)
        return Self.normalizedScore(similarity: sim)
    }
}
