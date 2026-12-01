import EmpleoCore
import Foundation

public struct ATSCVGenerator: Sendable {
    private let orchestrator: AIOrchestrator

    public init(orchestrator: AIOrchestrator) {
        self.orchestrator = orchestrator
    }

    public func generate(
        offer: JobOffer,
        profile: CandidateProfile,
        analysis: OfferAnalysisResult,
        autoApplyPolicy: AutoApplyPolicy
    ) async throws -> GeneratedApplicationMaterial {
        let systemPrompt = """
        Eres un redactor experto en CVs optimizados para filtros ATS y cartas de presentación en España.
        REGLA ESTRICTA DE VERACIDAD: No inventes empresas, puestos, títulos ni fechas que no existan en el perfil del candidato.
        Responde EXCLUSIVAMENTE con JSON válido:
        {
          "targetTitle": "título adaptado",
          "professionalSummary": "resumen profesional adaptado de 3-4 líneas",
          "highlightedSkills": ["..."],
          "atsKeywordsIncluded": ["..."],
          "coverLetter": "carta de presentación completa y profesional"
        }
        """

        let userPrompt = """
        OFERTA:
        Puesto: \(offer.title) en \(offer.company) (\(offer.location))
        Keywords ATS detectadas: \(analysis.atsKeywords.joined(separator: ", "))
        Descripción: \(offer.description)

        PERFIL REAL DEL CANDIDATO:
        Nombre: \(profile.fullName)
        Titular: \(profile.headline)
        Horario preferido de contacto: \(profile.contactSchedule ?? "No especificado")
        Resumen actual: \(profile.summary)
        Web personal: \(profile.personalWebsite ?? "N/A") | Portfolio: \(profile.portfolioURL ?? "N/A")
        Habilidades: \(profile.skills.map(\.name).joined(separator: ", "))
        Experiencia: \(profile.experiences.map { "\($0.role) en \($0.company): \($0.highlights.joined(separator: "; "))" }.joined(separator: "\n"))
        Formación: \(profile.education.map { "\($0.degree) - \($0.institution)" }.joined(separator: "; "))
        Proyectos: \(profile.projects.map { "\($0.name): \($0.description)" }.joined(separator: "; "))
        Instrucción adicional: si se indica un horario preferido de contacto, menciónalo de forma natural al cierre de la carta de presentación.
        """

        let exec = try await orchestrator.execute(task: .cvGeneration, systemPrompt: systemPrompt, userPrompt: userPrompt)
        let jsonStr = LLMCostCalculator.extractJSONObject(from: exec.response.content)
        guard let data = jsonStr.data(using: .utf8),
              let payload = try? JSONDecoder().decode(CVPayload.self, from: data) else {
            throw AIError.invalidResponse("No se pudo parsear JSON de CV y carta ATS.")
        }

        let tailoredCV = TailoredCV(
            targetTitle: payload.targetTitle,
            professionalSummary: payload.professionalSummary,
            highlightedSkills: payload.highlightedSkills,
            tailoredExperiences: profile.experiences,
            education: profile.education,
            languages: profile.languages,
            projects: profile.projects,
            atsKeywordsIncluded: payload.atsKeywordsIncluded
        )

        let markdown = renderMarkdown(profile: profile, cv: tailoredCV)
        let html = renderHTML(profile: profile, cv: tailoredCV)
        let assessment = AutoApplyRiskAnalyzer.assess(
            offer: offer,
            viabilityScore: analysis.viabilityScore,
            policy: autoApplyPolicy
        )

        return GeneratedApplicationMaterial(
            offerId: offer.id,
            offerTitle: offer.title,
            company: offer.company,
            tailoredCV: tailoredCV,
            coverLetter: payload.coverLetter,
            markdownCV: markdown,
            htmlCV: html,
            modelUsed: exec.model.name,
            autoApplyAssessment: assessment
        )
    }

    public func renderMarkdown(profile: CandidateProfile, cv: TailoredCV) -> String {
        var lines: [String] = []
        lines.append("# \(profile.fullName)")
        lines.append("**\(cv.targetTitle)**")
        let contactParts = [profile.location, profile.email, profile.phone, profile.personalWebsite, profile.portfolioURL, profile.gitHubURL, profile.linkedInURL]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        lines.append(contactParts.joined(separator: " · "))
        if let schedule = profile.contactSchedule?.trimmingCharacters(in: .whitespacesAndNewlines), !schedule.isEmpty {
            lines.append("Horario de contacto: \(schedule)")
        }
        lines.append("")
        lines.append("## Resumen Profesional")
        lines.append(cv.professionalSummary)
        lines.append("")
        lines.append("## Habilidades Clave")
        lines.append(cv.highlightedSkills.joined(separator: " · "))
        lines.append("")
        lines.append("## Experiencia Profesional")
        for exp in cv.tailoredExperiences {
            lines.append("### \(exp.role) — \(exp.company) (\(exp.startDate) – \(exp.endDate ?? (exp.isCurrent ? "Actualidad" : "")))")
            if !exp.summary.isEmpty { lines.append(exp.summary) }
            for bullet in exp.highlights {
                lines.append("- \(bullet)")
            }
            lines.append("")
        }
        if !cv.education.isEmpty {
            lines.append("## Formación")
            for edu in cv.education {
                lines.append("- **\(edu.degree)**, \(edu.institution) (\(edu.startYear)–\(edu.endYear ?? ""))")
            }
            lines.append("")
        }
        if !cv.languages.isEmpty {
            lines.append("## Idiomas")
            lines.append(cv.languages.map { "\($0.language): \($0.minimumLevel.rawValue)" }.joined(separator: " · "))
            lines.append("")
        }
        if !cv.projects.isEmpty {
            lines.append("## Proyectos y Portfolio")
            for proj in cv.projects {
                let urlSuffix = proj.url.map { " (\($0))" } ?? ""
                lines.append("- **\(proj.name)**\(urlSuffix): \(proj.description)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public func renderHTML(profile: CandidateProfile, cv: TailoredCV) -> String {
        let esc: (String) -> String = {
            $0.replacingOccurrences(of: "&", with: "&amp;")
              .replacingOccurrences(of: "<", with: "&lt;")
              .replacingOccurrences(of: ">", with: "&gt;")
        }
        let expHTML = cv.tailoredExperiences.map { exp in
            let bullets = exp.highlights.map { "<li>\(esc($0))</li>" }.joined()
            return """
            <section>
              <h3>\(esc(exp.role)) — \(esc(exp.company))</h3>
              <p class="meta">\(esc(exp.location)) · \(esc(exp.startDate)) – \(esc(exp.endDate ?? "Actualidad"))</p>
              <p>\(esc(exp.summary))</p>
              <ul>\(bullets)</ul>
            </section>
            """
        }.joined(separator: "\n")

        let eduHTML = cv.education.map { "<li><strong>\(esc($0.degree))</strong> — \(esc($0.institution)) (\(esc($0.startYear))–\(esc($0.endYear ?? "")))</li>" }.joined()
        var contactItems = [profile.email, profile.phone, profile.location, profile.personalWebsite, profile.portfolioURL]
            .compactMap { $0 }.filter { !$0.isEmpty }
        if let schedule = profile.contactSchedule?.trimmingCharacters(in: .whitespacesAndNewlines), !schedule.isEmpty {
            contactItems.append("Horario de contacto: \(schedule)")
        }
        let contacts = contactItems.map(esc).joined(separator: " | ")

        return """
        <!DOCTYPE html>
        <html lang="es">
        <head>
          <meta charset="utf-8" />
          <title>\(esc(profile.fullName)) - \(esc(cv.targetTitle))</title>
          <style>
            body { font-family: -apple-system, Helvetica, Arial, sans-serif; max-width: 780px; margin: 32px auto; color: #1a1a1a; line-height: 1.45; }
            h1 { margin-bottom: 4px; } h2 { border-bottom: 1px solid #ccc; padding-bottom: 4px; margin-top: 22px; }
            .meta { color: #555; font-size: 0.92em; margin-top: 0; }
          </style>
        </head>
        <body>
          <h1>\(esc(profile.fullName))</h1>
          <p><strong>\(esc(cv.targetTitle))</strong></p>
          <p class="meta">\(contacts)</p>
          <h2>Resumen Profesional</h2>
          <p>\(esc(cv.professionalSummary))</p>
          <h2>Competencias Clave</h2>
          <p>\(esc(cv.highlightedSkills.joined(separator: ", ")))</p>
          <h2>Experiencia</h2>
          \(expHTML)
          <h2>Formación</h2>
          <ul>\(eduHTML)</ul>
          <h2>Idiomas</h2>
          <p>\(esc(cv.languages.map { "\($0.language) (\($0.minimumLevel.rawValue))" }.joined(separator: ", ")))</p>
        </body>
        </html>
        """
    }
}

private struct CVPayload: Decodable {
    let targetTitle: String
    let professionalSummary: String
    let highlightedSkills: [String]
    let atsKeywordsIncluded: [String]
    let coverLetter: String
}
