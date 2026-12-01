import Foundation

public enum OfferFilterEngine {
    public static func normalizeCompanyName(_ name: String) -> String {
        var cleaned = SpainGeoDatabase.normalize(name)
        let suffixes = [
            " s.l.u.", " s.l.u", " slu",
            " s.l.", " s.l", " sl",
            " s.a.u.", " sau",
            " s.a.", " s.a", " sa",
            " s.coop.", " inc.", " inc", " ltd.", " ltd", " gmbh"
        ]
        cleaned = cleaned.replacingOccurrences(of: ",", with: "")
        for suffix in suffixes where cleaned.hasSuffix(suffix) {
            cleaned.removeLast(suffix.count)
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned
    }

    public static func evaluate(
        offer: JobOffer,
        criteria: SearchCriteria,
        bannedCompanies: [BannedCompany]
    ) -> FilterMatchResult {
        var rejectionReasons: [String] = []
        let normalizedOfferCompany = normalizeCompanyName(offer.company)

        // 1. Banned companies
        if bannedCompanies.contains(where: { normalizeCompanyName($0.name) == normalizedOfferCompany && !normalizedOfferCompany.isEmpty }) {
            rejectionReasons.append("Empresa baneada: \(offer.company)")
        }

        let normalizedTitle = SpainGeoDatabase.normalize(offer.title)
        let searchableCorpus = SpainGeoDatabase.normalize(
            ([offer.title, offer.description] + offer.requirements).joined(separator: " ")
        )

        // 2. Excluded roles
        for excludedRole in criteria.rejection.excludedRoles {
            let norm = SpainGeoDatabase.normalize(excludedRole)
            if !norm.isEmpty && normalizedTitle.contains(norm) {
                rejectionReasons.append("Cargo rechazado: coincide con '\(excludedRole)'")
            }
        }

        // 3. Excluded keywords
        for keyword in criteria.rejection.excludedKeywords {
            let norm = SpainGeoDatabase.normalize(keyword)
            if !norm.isEmpty && searchableCorpus.contains(norm) {
                rejectionReasons.append("Palabra clave rechazada: '\(keyword)'")
            }
        }

        // 4. Excluded languages
        for langRule in criteria.rejection.excludedLanguages {
            let normRuleLang = SpainGeoDatabase.normalize(langRule.language)
            guard !normRuleLang.isEmpty else { continue }
            for req in offer.requiredLanguages {
                let normReqLang = SpainGeoDatabase.normalize(req.language)
                if normReqLang == normRuleLang || normReqLang.contains(normRuleLang) {
                    if let threshold = langRule.rejectAtOrAboveLevel {
                        if req.minimumLevel >= threshold {
                            rejectionReasons.append("Idioma rechazado: requiere \(req.language) (\(req.minimumLevel.rawValue) >= \(threshold.rawValue))")
                        }
                    } else {
                        rejectionReasons.append("Idioma rechazado: requiere \(req.language) (\(req.minimumLevel.rawValue))")
                    }
                }
            }
        }

        // 5. Language exceeds candidate capability (when rejection policy is enabled)
        if criteria.rejection.rejectIfLanguageExceedsCandidate {
            for req in offer.requiredLanguages {
                let normReqLang = SpainGeoDatabase.normalize(req.language)
                if let candidateLang = criteria.candidateLanguages.first(where: { SpainGeoDatabase.normalize($0.language) == normReqLang }) {
                    if req.minimumLevel > candidateLang.minimumLevel {
                        rejectionReasons.append("Nivel de idioma superior al perfil: \(req.language) requiere \(req.minimumLevel.rawValue) (perfil \(candidateLang.minimumLevel.rawValue))")
                    }
                } else {
                    rejectionReasons.append("Idioma requerido no presente en el perfil: \(req.language) (\(req.minimumLevel.rawValue))")
                }
            }
        }

        // 6. Excluded work modes
        if criteria.rejection.excludedWorkModes.contains(offer.workMode) {
            rejectionReasons.append("Modalidad rechazada: \(offer.workMode.displayName)")
        }

        // 7. Excluded locations
        let normalizedOfferLoc = SpainGeoDatabase.normalize(offer.location)
        for excludedLoc in criteria.rejection.excludedLocations {
            let norm = SpainGeoDatabase.normalize(excludedLoc)
            if !norm.isEmpty && normalizedOfferLoc.contains(norm) {
                rejectionReasons.append("Ubicación rechazada: '\(excludedLoc)'")
            }
        }

        // 8. Salary rejection thresholds
        let salaryRange = offer.annualizedSalaryRangeEUR
        if salaryRange.min == nil && salaryRange.max == nil {
            if criteria.rejection.rejectIfSalaryMissing {
                rejectionReasons.append("Salario no especificado (regla de rechazo activa)")
            }
        } else if let rejectBelow = criteria.rejection.rejectBelowSalaryEUR {
            let effectiveMax = salaryRange.max ?? salaryRange.min ?? 0
            if effectiveMax < rejectBelow {
                rejectionReasons.append("Salario inferior al umbral mínimo de rechazo (\(effectiveMax)€ < \(rejectBelow)€)")
            }
        }

        // 9. Outside geographic radius rejection (if configured and non-remote)
        let geoDistance = computeDistanceKm(offer: offer, criteriaLocation: criteria.locationQuery)
        if criteria.rejection.rejectIfOutsideRadius && offer.workMode != .remote {
            if let dist = geoDistance, dist > criteria.radiusKm {
                rejectionReasons.append("Ubicación fuera del radio máximo (\(Int(dist)) km > \(Int(criteria.radiusKm)) km)")
            }
        }

        if !rejectionReasons.isEmpty {
            return FilterMatchResult(
                isRejected: true,
                rejectionReasons: rejectionReasons,
                matches: false,
                score: 0,
                positiveReasons: [],
                warnings: []
            )
        }

        // Positive Matching & Scoring (0..100)
        var score: Double = 0
        var positiveReasons: [String] = []
        var warnings: [String] = []
        var hardFailure = false

        // Role & Keywords (up to 35 pts)
        if criteria.targetRoles.isEmpty {
            score += 20
        } else {
            let matchedRoles = criteria.targetRoles.filter { normalizedTitle.contains(SpainGeoDatabase.normalize($0)) || searchableCorpus.contains(SpainGeoDatabase.normalize($0)) }
            if !matchedRoles.isEmpty {
                score += 25
                positiveReasons.append("Coincide puesto objetivo: \(matchedRoles.joined(separator: ", "))")
            } else {
                warnings.append("El título/descripción no coincide directamente con los puestos objetivo")
            }
        }

        if !criteria.requiredKeywords.isEmpty {
            let missingRequired = criteria.requiredKeywords.filter { !searchableCorpus.contains(SpainGeoDatabase.normalize($0)) }
            if missingRequired.isEmpty {
                score += 10
                positiveReasons.append("Cumple todas las palabras clave obligatorias")
            } else {
                hardFailure = true
                warnings.append("Faltan palabras clave obligatorias: \(missingRequired.joined(separator: ", "))")
            }
        } else {
            score += 5
        }

        let preferredHits = criteria.preferredKeywords.filter { searchableCorpus.contains(SpainGeoDatabase.normalize($0)) }
        if !preferredHits.isEmpty {
            score += min(10, Double(preferredHits.count) * 3.5)
            positiveReasons.append("Incluye keywords preferidas: \(preferredHits.joined(separator: ", "))")
        }

        // Work Mode (up to 15 pts)
        if offer.workMode == .unknown || criteria.allowedWorkModes.isEmpty || criteria.allowedWorkModes.contains(offer.workMode) {
            score += offer.workMode == .unknown ? 8 : 15
            if offer.workMode != .unknown {
                positiveReasons.append("Modalidad compatible: \(offer.workMode.displayName)")
            }
        } else {
            hardFailure = true
            warnings.append("Modalidad \(offer.workMode.displayName) no seleccionada en criterios")
        }

        // Geographic Location & Radius (up to 20 pts)
        if offer.workMode == .remote {
            score += 20
            positiveReasons.append("Trabajo en remoto")
        } else if let targetLoc = criteria.locationQuery, !targetLoc.trimmingCharacters(in: .whitespaces).isEmpty {
            if let dist = geoDistance {
                if dist <= criteria.radiusKm {
                    score += 20
                    positiveReasons.append("Dentro del radio (\(Int(dist)) km <= \(Int(criteria.radiusKm)) km)")
                } else {
                    hardFailure = true
                    warnings.append("Fuera del radio configurado (\(Int(dist)) km > \(Int(criteria.radiusKm)) km)")
                }
            } else if normalizedOfferLoc.contains(SpainGeoDatabase.normalize(targetLoc)) {
                score += 20
                positiveReasons.append("Ubicación coincide con \(targetLoc)")
            } else {
                score += 5
                warnings.append("No se pudo calcular distancia exacta para '\(offer.location)'")
            }
        } else {
            score += 15
        }

        // Salary Range (up to 20 pts)
        if salaryRange.min == nil && salaryRange.max == nil {
            if criteria.includeUnknownSalary {
                score += 10
                warnings.append("Salario no publicado")
            } else {
                hardFailure = true
                warnings.append("Se excluyen ofertas sin salario publicado")
            }
        } else {
            let offerMin = salaryRange.min ?? salaryRange.max ?? 0
            let offerMax = salaryRange.max ?? salaryRange.min ?? 0
            var salaryOK = true
            if let minReq = criteria.minSalaryEUR, offerMax < minReq {
                salaryOK = false
                warnings.append("Salario máximo (\(offerMax)€) inferior al mínimo buscado (\(minReq)€)")
            }
            if let maxReq = criteria.maxSalaryEUR, offerMin > maxReq {
                salaryOK = false
                warnings.append("Salario mínimo (\(offerMin)€) superior al rango máximo (\(maxReq)€)")
            }
            if salaryOK {
                score += 20
                positiveReasons.append("Salario compatible (\(offerMin)–\(offerMax)€)")
            } else {
                hardFailure = true
            }
        }

        // Languages (up to 10 pts)
        if offer.requiredLanguages.isEmpty {
            score += 10
        } else {
            var langScore = 10.0
            for req in offer.requiredLanguages {
                let normReq = SpainGeoDatabase.normalize(req.language)
                if let cand = criteria.candidateLanguages.first(where: { SpainGeoDatabase.normalize($0.language) == normReq }) {
                    if cand.minimumLevel < req.minimumLevel {
                        langScore -= 5
                        warnings.append("Idioma \(req.language) requiere \(req.minimumLevel.rawValue) (tienes \(cand.minimumLevel.rawValue))")
                    }
                } else {
                    langScore -= 5
                    warnings.append("Idioma requerido \(req.language) no configurado en el perfil")
                }
            }
            score += max(0, langScore)
        }

        // Desired Benefits bonus (up to 5 pts)
        if !criteria.desiredBenefits.isEmpty {
            let offerBenefitsNorm = offer.benefits.map { SpainGeoDatabase.normalize($0) }
            let matchedBenefits = criteria.desiredBenefits.filter { desired in
                let norm = SpainGeoDatabase.normalize(desired)
                return offerBenefitsNorm.contains(where: { $0.contains(norm) }) || searchableCorpus.contains(norm)
            }
            if !matchedBenefits.isEmpty {
                score += min(5, Double(matchedBenefits.count) * 2.5)
                positiveReasons.append("Beneficios coincidentes: \(matchedBenefits.joined(separator: ", "))")
            }
        }

        let clampedScore = max(0, min(100, score))
        return FilterMatchResult(
            isRejected: false,
            rejectionReasons: [],
            matches: !hardFailure && clampedScore >= 35,
            score: clampedScore,
            positiveReasons: positiveReasons,
            warnings: warnings
        )
    }

    private static func computeDistanceKm(offer: JobOffer, criteriaLocation: String?) -> Double? {
        guard let criteriaLocation, !criteriaLocation.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil
        }
        guard let targetCoord = SpainGeoDatabase.coordinates(for: criteriaLocation) else {
            return nil
        }
        if let lat = offer.latitude, let lon = offer.longitude {
            return SpainGeoDatabase.distanceKm(from: targetCoord, to: GeoCoordinate(latitude: lat, longitude: lon))
        }
        if let offerCoord = SpainGeoDatabase.coordinates(for: offer.location) {
            return SpainGeoDatabase.distanceKm(from: targetCoord, to: offerCoord)
        }
        return nil
    }
}
