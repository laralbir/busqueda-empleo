import EmpleoCore
import Foundation

public enum ParsingHelpers {
    public static func stripHTML(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&euro;", with: "€")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func inferWorkMode(from text: String) -> WorkMode {
        let norm = SpainGeoDatabase.normalize(text)
        if norm.contains("hibrid") || norm.contains("teletrabajo posible") || norm.contains("mixto") {
            return .hybrid
        }
        if norm.contains("solo teletrabajo") || norm.contains("100% remoto") || norm.contains("remoto") || norm.contains("remote") || norm.contains("teletrabajo") {
            return .remote
        }
        if norm.contains("presencial") || norm.contains("onsite") || norm.contains("on-site") {
            return .onsite
        }
        return .unknown
    }

    public static func parseSpanishSalaryRange(from text: String) -> (min: Int?, max: Int?, period: SalaryPeriod) {
        let norm = text.lowercased()
        let period: SalaryPeriod
        if norm.contains("mes") || norm.contains("mensual") || norm.contains("month") {
            period = .monthly
        } else if norm.contains("hora") || norm.contains("hour") {
            period = .hourly
        } else {
            period = .annual
        }

        // Match numbers like 55.000, 55,000 or 55000 (or 55k)
        let pattern = #"(\d{1,3}(?:[.,]\d{3})+|\d{2,6})\s*(k)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return (nil, nil, period)
        }
        let range = NSRange(norm.startIndex..., in: norm)
        var values: [Int] = []
        for match in regex.matches(in: norm, range: range) {
            if let numRange = Range(match.range(at: 1), in: norm) {
                let digits = String(norm[numRange]).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
                if var number = Int(digits) {
                    if let kRange = Range(match.range(at: 2), in: norm), !kRange.isEmpty, number < 1000 {
                        number *= 1000
                    }
                    if number >= 500 || period == .hourly {
                        values.append(number)
                    }
                }
            }
        }
        if values.isEmpty { return (nil, nil, period) }
        if values.count == 1 { return (values[0], values[0], period) }
        return (min(values[0], values[1]), max(values[0], values[1]), period)
    }

    public static func extractLanguages(from text: String) -> [LanguageRequirement] {
        let norm = SpainGeoDatabase.normalize(text)
        let candidates = ["ingles", "english", "espanol", "castellano", "aleman", "frances", "catalan", "euskera", "gallego", "portugues", "italiano"]
        var found: [LanguageRequirement] = []

        for lang in candidates {
            guard norm.contains(lang) else { continue }
            let displayName: String
            switch lang {
            case "ingles", "english": displayName = "Inglés"
            case "espanol", "castellano": displayName = "Español"
            case "aleman": displayName = "Alemán"
            case "frances": displayName = "Francés"
            case "catalan": displayName = "Catalán"
            case "euskera": displayName = "Euskera"
            case "gallego": displayName = "Gallego"
            case "portugues": displayName = "Portugués"
            case "italiano": displayName = "Italiano"
            default: displayName = lang.capitalized
            }

            let level = extractNearestCEFRLevel(in: norm, around: lang) ?? .b2
            if !found.contains(where: { $0.language == displayName }) {
                found.append(LanguageRequirement(language: displayName, minimumLevel: level))
            }
        }
        return found
    }

    private static func extractNearestCEFRLevel(in text: String, around keyword: String) -> LanguageLevel? {
        guard let range = text.range(of: keyword) else { return nil }
        let start = text.index(range.lowerBound, offsetBy: -20, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 35, limitedBy: text.endIndex) ?? text.endIndex
        let window = String(text[start..<end]).uppercased()
        for level in LanguageLevel.allCases.reversed() {
            if window.contains(level.rawValue) {
                return level
            }
        }
        if window.contains("NATIVO") || window.contains("BILING") { return .c2 }
        if window.contains("ALTO") || window.contains("FLUENT") { return .c1 }
        if window.contains("MEDIO") || window.contains("INTERMEDIO") { return .b2 }
        return nil
    }

    public static func extractJSONLDJobPostings(
        from html: String,
        portal: PortalSource,
        defaultBaseURL: String
    ) -> [JobOffer] {
        let pattern = #"<script[^>]*type=["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsRange = NSRange(html.startIndex..., in: html)
        var offers: [JobOffer] = []

        for match in regex.matches(in: html, range: nsRange) {
            guard let blockRange = Range(match.range(at: 1), in: html) else { continue }
            let jsonText = String(html[blockRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = jsonText.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { continue }

            let items: [[String: Any]]
            if let dict = obj as? [String: Any] {
                if let graph = dict["@graph"] as? [[String: Any]] {
                    items = graph
                } else {
                    items = [dict]
                }
            } else if let arr = obj as? [[String: Any]] {
                items = arr
            } else {
                items = []
            }

            for item in items {
                let typeVal = (item["@type"] as? String) ?? ""
                guard typeVal.lowercased().contains("jobposting") else { continue }
                if let offer = parseJobPostingDict(item, portal: portal, defaultBaseURL: defaultBaseURL) {
                    offers.append(offer)
                }
            }
        }
        return offers
    }

    private static func parseJobPostingDict(
        _ dict: [String: Any],
        portal: PortalSource,
        defaultBaseURL: String
    ) -> JobOffer? {
        guard let title = dict["title"] as? String, !title.isEmpty else { return nil }
        let rawDesc = (dict["description"] as? String) ?? ""
        let desc = stripHTML(rawDesc)
        let urlString = (dict["url"] as? String) ?? defaultBaseURL
        let url = URL(string: urlString) ?? URL(string: defaultBaseURL)!

        var externalId = url.lastPathComponent
        if let idDict = dict["identifier"] as? [String: Any], let val = idDict["value"] as? String {
            externalId = val
        } else if let idStr = dict["identifier"] as? String {
            externalId = idStr
        }

        let orgName = ((dict["hiringOrganization"] as? [String: Any])?["name"] as? String) ?? "Empresa"
        var location = "España"
        if let jobLoc = dict["jobLocation"] as? [String: Any],
           let addr = jobLoc["address"] as? [String: Any] {
            let locality = addr["addressLocality"] as? String
            let region = addr["addressRegion"] as? String
            location = [locality, region].compactMap { $0 }.joined(separator: ", ")
            if location.isEmpty { location = "España" }
        }

        var salaryMin: Int?
        var salaryMax: Int?
        var period: SalaryPeriod = .annual
        if let baseSalary = dict["baseSalary"] as? [String: Any],
           let val = baseSalary["value"] as? [String: Any] {
            if let minV = val["minValue"] as? NSNumber { salaryMin = minV.intValue }
            if let maxV = val["maxValue"] as? NSNumber { salaryMax = maxV.intValue }
            if let singleV = val["value"] as? NSNumber, salaryMin == nil {
                salaryMin = singleV.intValue
                salaryMax = singleV.intValue
            }
            if let unit = (val["unitText"] as? String)?.uppercased(), unit.contains("MONTH") {
                period = .monthly
            }
        }

        let telecommute = (dict["jobLocationType"] as? String)?.uppercased().contains("TELECOMMUTE") == true
        let inferredMode = telecommute ? .remote : inferWorkMode(from: "\(title) \(desc)")
        let benefits = extractBenefits(from: desc)
        let directEmail = extractEmail(from: desc)

        return JobOffer(
            portal: portal,
            externalId: externalId.isEmpty ? UUID().uuidString : externalId,
            url: url,
            title: title,
            company: orgName,
            location: location,
            workMode: inferredMode,
            salaryMinEUR: salaryMin,
            salaryMaxEUR: salaryMax,
            salaryPeriod: period,
            requiredLanguages: extractLanguages(from: desc),
            benefits: benefits,
            description: desc,
            applicationChannel: directEmail != nil ? .emailDirect : .externalATS
        )
    }

    public static func extractBenefits(from text: String) -> [String] {
        let norm = SpainGeoDatabase.normalize(text)
        let catalog: [(needle: String, label: String)] = [
            ("seguro medico", "Seguro médico"),
            ("seguro de salud", "Seguro médico"),
            ("cheque restaurante", "Cheque restaurante"),
            ("ticket restaurant", "Cheque restaurante"),
            ("horario flexible", "Horario flexible"),
            ("flexibilidad horaria", "Horario flexible"),
            ("jornada intensiva", "Jornada intensiva"),
            ("formacion", "Presupuesto de formación"),
            ("retribucion flexible", "Retribución flexible"),
            ("coche de empresa", "Coche de empresa"),
            ("teletrabajo", "Teletrabajo"),
            ("bonus", "Bonus por objetivos"),
            ("stock options", "Stock options / Equity")
        ]
        var found: [String] = []
        for entry in catalog where norm.contains(entry.needle) {
            if !found.contains(entry.label) {
                found.append(entry.label)
            }
        }
        return found
    }

    public static func extractEmail(from text: String) -> String? {
        let pattern = #"[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    public static func extractHTMLFallbackOffers(
        from html: String,
        portal: PortalSource,
        baseURL: String
    ) -> [JobOffer] {
        let linkPattern = #"<a[^>]*href=["']([^"']*(?:oferta|empleo|job|trabajo|position|vacante)[^"']*)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsRange = NSRange(html.startIndex..., in: html)
        var offers: [JobOffer] = []
        var seenURLs = Set<String>()

        for match in regex.matches(in: html, range: nsRange) {
            guard let hrefRange = Range(match.range(at: 1), in: html),
                  let titleRange = Range(match.range(at: 2), in: html) else { continue }
            let rawHref = String(html[hrefRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTitle = stripHTML(String(html[titleRange]))
            guard rawTitle.count >= 4,
                  let resolvedURL = URL(string: rawHref, relativeTo: URL(string: baseURL))?.absoluteURL else { continue }
            let absStr = resolvedURL.absoluteString
            guard !seenURLs.contains(absStr) else { continue }
            seenURLs.insert(absStr)

            // Context window around anchor for company, salary, location & benefits
            let ctxStart = html.index(hrefRange.lowerBound, offsetBy: -150, limitedBy: html.startIndex) ?? html.startIndex
            let ctxEnd = html.index(titleRange.upperBound, offsetBy: 450, limitedBy: html.endIndex) ?? html.endIndex
            let contextText = stripHTML(String(html[ctxStart..<ctxEnd]))

            let salary = parseSpanishSalaryRange(from: contextText)
            let workMode = inferWorkMode(from: "\(rawTitle) \(contextText)")
            let benefits = extractBenefits(from: contextText)
            let langs = extractLanguages(from: contextText)
            let directEmail = extractEmail(from: contextText)

            var company = "Empresa publicada en \(portal.displayName)"
            if let compMatch = firstCapture(in: String(html[ctxStart..<ctxEnd]), pattern: #"class=["'][^"']*company[^"']*["'][^>]*>([\s\S]*?)</"#) {
                let cleanComp = stripHTML(compMatch)
                if !cleanComp.isEmpty { company = cleanComp }
            }

            offers.append(JobOffer(
                portal: portal,
                externalId: resolvedURL.lastPathComponent.isEmpty ? absStr : resolvedURL.lastPathComponent,
                url: resolvedURL,
                title: rawTitle,
                company: company,
                location: inferSpanishCity(from: contextText) ?? "España",
                workMode: workMode,
                salaryMinEUR: salary.min,
                salaryMaxEUR: salary.max,
                salaryPeriod: salary.period,
                requiredLanguages: langs,
                benefits: benefits,
                description: contextText,
                applicationChannel: directEmail != nil ? .emailDirect : .externalATS
            ))
        }
        return offers
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }

    private static func inferSpanishCity(from text: String) -> String? {
        let norm = SpainGeoDatabase.normalize(text)
        for city in SpainGeoDatabase.availableCities {
            if norm.contains(SpainGeoDatabase.normalize(city)) {
                return city
            }
        }
        return nil
    }
}
