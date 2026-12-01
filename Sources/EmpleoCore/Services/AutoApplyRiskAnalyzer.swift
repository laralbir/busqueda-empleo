import Foundation

public enum AutoApplyRiskAnalyzer {
    public static func assess(
        offer: JobOffer,
        viabilityScore: Double,
        policy: AutoApplyPolicy
    ) -> AutoApplyAssessment {
        var reasons: [String] = []
        let corpus = SpainGeoDatabase.normalize(([offer.title, offer.description] + offer.requirements).joined(separator: " "))
        let urlString = offer.url.absoluteString.lowercased()

        // Prohibited checks (anti-bot, CAPTCHA, restricted portals, blocked keywords)
        let restrictedDomains = ["linkedin.com", "indeed.", "glassdoor."]
        if restrictedDomains.contains(where: { urlString.contains($0) }) || offer.applicationChannel == .restrictedWeb {
            reasons.append("Portal con protección anti-bot o envío restringido.")
            return AutoApplyAssessment(
                riskLevel: .prohibited,
                canAutoApply: false,
                reasons: reasons,
                recommendedAction: "Aplicar manualmente en el navegador."
            )
        }

        for kw in policy.blockedKeywords {
            let norm = SpainGeoDatabase.normalize(kw)
            if !norm.isEmpty && corpus.contains(norm) {
                reasons.append("Contiene indicador bloqueante para auto-envío: '\(kw)'.")
                return AutoApplyAssessment(
                    riskLevel: .prohibited,
                    canAutoApply: false,
                    reasons: reasons,
                    recommendedAction: "Requiere revisión humana y envío manual."
                )
            }
        }

        // High risk checks
        if viabilityScore < policy.minimumViabilityScore {
            reasons.append("Viabilidad IA (\(Int(viabilityScore))%) inferior al umbral (\(Int(policy.minimumViabilityScore))%).")
            return AutoApplyAssessment(
                riskLevel: .high,
                canAutoApply: false,
                reasons: reasons,
                recommendedAction: "Revisar encaje antes de decidir aplicar."
            )
        }

        if policy.requireKnownSalary && offer.salaryMinEUR == nil && offer.salaryMaxEUR == nil {
            reasons.append("Salario no especificado en la oferta.")
            return AutoApplyAssessment(
                riskLevel: .high,
                canAutoApply: false,
                reasons: reasons,
                recommendedAction: "Confirmar banda salarial antes de enviar candidatura."
            )
        }

        // Channel evaluation
        let safeChannel = offer.applicationChannel == .officialAPI || offer.applicationChannel == .emailDirect
        if !safeChannel {
            reasons.append("Canal externo sin confirmación automática estructurada (\(offer.portal.displayName)).")
            return AutoApplyAssessment(
                riskLevel: .medium,
                canAutoApply: false,
                reasons: reasons,
                recommendedAction: "Preparar CV PDF y carta y confirmar manualmente el envío."
            )
        }

        if policy.allowOfficialAPIOnly && offer.applicationChannel != .officialAPI && offer.applicationChannel != .emailDirect {
            reasons.append("Política restringida a canales oficiales o correo directo.")
            return AutoApplyAssessment(
                riskLevel: .medium,
                canAutoApply: false,
                reasons: reasons,
                recommendedAction: "Confirmación manual requerida."
            )
        }

        if !policy.enabled {
            reasons.append("Candidatura de bajo riesgo, pero la auto-aplicación está desactivada en configuración.")
            return AutoApplyAssessment(
                riskLevel: .low,
                canAutoApply: false,
                reasons: reasons,
                recommendedAction: "Listo para enviar; activa auto-apply o envía con un clic."
            )
        }

        reasons.append("Canal soportado (\(offer.applicationChannel.rawValue)), salario verificado y viabilidad \(Int(viabilityScore))%.")
        return AutoApplyAssessment(
            riskLevel: .low,
            canAutoApply: true,
            reasons: reasons,
            recommendedAction: "Apto para auto-aplicación segura."
        )
    }
}
