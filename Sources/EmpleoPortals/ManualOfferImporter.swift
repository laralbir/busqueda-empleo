import EmpleoCore
import Foundation

public enum ManualOfferImporter {
    public static func importFromText(_ rawText: String, url: URL? = nil) throws -> JobOffer {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw PortalError.parsingError("El texto de la oferta está vacío.")
        }

        // If user pasted HTML containing JSON-LD JobPosting, reuse structured parser
        if trimmed.contains("application/ld+json") {
            let parsed = ParsingHelpers.extractJSONLDJobPostings(
                from: trimmed,
                portal: .manual,
                defaultBaseURL: url?.absoluteString ?? "https://empleoradar.local/manual"
            )
            if var first = parsed.first {
                if let url {
                    first.url = url
                    if isRestrictedURL(url) {
                        first.applicationChannel = .restrictedWeb
                    }
                }
                return first
            }
        }

        let lines = trimmed.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let title = lines.first ?? "Oferta importada"
        var company = "Empresa por confirmar"
        var location = "España"
        for line in lines.dropFirst() {
            let low = SpainGeoDatabase.normalize(line)
            if low.hasPrefix("empresa:") {
                company = line.dropFirst("empresa:".count).trimmingCharacters(in: .whitespaces)
            } else if low.hasPrefix("ubicacion:") || low.hasPrefix("location:") {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 {
                    location = String(parts[1]).trimmingCharacters(in: .whitespaces)
                }
            }
        }

        let salary = ParsingHelpers.parseSpanishSalaryRange(from: trimmed)
        let workMode = ParsingHelpers.inferWorkMode(from: trimmed)
        let langs = ParsingHelpers.extractLanguages(from: trimmed)
        let resolvedURL = url ?? URL(string: "https://empleoradar.local/manual/\(UUID().uuidString)")!
        let channel: ApplicationChannel = isRestrictedURL(resolvedURL) ? .restrictedWeb : .externalATS

        return JobOffer(
            portal: .manual,
            externalId: "manual-\(abs(trimmed.hashValue))",
            url: resolvedURL,
            title: title,
            company: company,
            location: location,
            workMode: workMode,
            salaryMinEUR: salary.min,
            salaryMaxEUR: salary.max,
            salaryPeriod: salary.period,
            requiredLanguages: langs,
            description: trimmed,
            applicationChannel: channel
        )
    }

    private static func isRestrictedURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        return host.contains("linkedin.") || host.contains("indeed.") || host.contains("glassdoor.")
    }
}
