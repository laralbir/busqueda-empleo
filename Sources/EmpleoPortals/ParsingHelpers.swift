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
        let candidates: [(needle: String, displayName: String)] = [
            ("ingles", "Inglés"),
            ("english", "Inglés"),
            ("englisch", "Inglés"),
            ("espanol", "Español"),
            ("castellano", "Español"),
            ("spanish", "Español"),
            ("spanisch", "Español"),
            ("aleman", "Alemán"),
            ("deutsch", "Alemán"),
            ("german", "Alemán"),
            ("frances", "Francés"),
            ("francais", "Francés"),
            ("french", "Francés"),
            ("franzosisch", "Francés"),
            ("catalan", "Catalán"),
            ("euskera", "Euskera"),
            ("gallego", "Gallego"),
            ("portugues", "Portugués"),
            ("portuguese", "Portugués"),
            ("italiano", "Italiano"),
            ("italian", "Italiano"),
            ("italienisch", "Italiano")
        ]
        var found: [LanguageRequirement] = []

        for entry in candidates {
            guard containsWholeWord(norm, word: entry.needle) else { continue }
            let level = extractNearestCEFRLevel(in: norm, around: entry.needle) ?? .b2
            if !found.contains(where: { $0.language == entry.displayName }) {
                found.append(LanguageRequirement(language: entry.displayName, minimumLevel: level))
            }
        }
        return found
    }

    private static func containsWholeWord(_ text: String, word: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: word)
        guard let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\b", options: [.caseInsensitive]) else {
            return text.contains(word)
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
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
        if window.contains("NATIVO") || window.contains("BILING") || window.contains("MUTTERSPRACH") { return .c2 }
        if window.contains("ALTO") || window.contains("FLUENT") || window.contains("FLIESSEND") || window.contains("SEHR GUT") { return .c1 }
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
        var rawLocation = ""
        let locationNodes: [[String: Any]]
        if let jobLocDict = dict["jobLocation"] as? [String: Any] {
            locationNodes = [jobLocDict]
        } else if let jobLocArray = dict["jobLocation"] as? [[String: Any]] {
            locationNodes = jobLocArray
        } else {
            locationNodes = []
        }

        for node in locationNodes {
            if let addrStr = node["address"] as? String, !addrStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rawLocation = addrStr
                break
            } else if let addr = node["address"] as? [String: Any] {
                let locality = (addr["addressLocality"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let region = (addr["addressRegion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let country = (addr["addressCountry"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let joined = [locality, region, country]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: ", ")
                if !joined.isEmpty {
                    rawLocation = joined
                    break
                }
            }
        }

        let telecommute = (dict["jobLocationType"] as? String)?.uppercased().contains("TELECOMMUTE") == true
        let inferredMode = telecommute ? .remote : inferWorkMode(from: "\(title) \(desc)")
        let location = resolveLocation(rawLocation: rawLocation, title: title, description: desc, workMode: inferredMode)
        let coord = SpainGeoDatabase.coordinates(for: location)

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

        let benefits = extractBenefits(from: desc)
        let directEmail = extractEmail(from: desc)

        return JobOffer(
            portal: portal,
            externalId: externalId.isEmpty ? UUID().uuidString : externalId,
            url: url,
            title: title,
            company: orgName,
            location: location,
            latitude: coord?.latitude,
            longitude: coord?.longitude,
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
            guard !isNonJobBoilerplateLink(url: resolvedURL, title: rawTitle) else { continue }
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

            let resolvedLoc = resolveLocation(rawLocation: nil, title: rawTitle, description: contextText, workMode: workMode)
            let coord = SpainGeoDatabase.coordinates(for: resolvedLoc)

            offers.append(JobOffer(
                portal: portal,
                externalId: resolvedURL.lastPathComponent.isEmpty ? absStr : resolvedURL.lastPathComponent,
                url: resolvedURL,
                title: rawTitle,
                company: company,
                location: resolvedLoc,
                latitude: coord?.latitude,
                longitude: coord?.longitude,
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

    public static func resolveLocation(
        rawLocation: String?,
        title: String,
        description: String,
        workMode: WorkMode
    ) -> String {
        let cleaned = cleanRawLocation(rawLocation ?? "")
        let normCleaned = SpainGeoDatabase.normalize(cleaned)
        let placeholders: Set<String> = [
            "", "remote", "remote job", "remoto", "100% remoto",
            "teletrabajo", "work from home", "wfh", "anywhere",
            "n/a", "na", "unknown", "no especificado", "no especificada"
        ]
        let isGenericCountry = normCleaned == "espana" || normCleaned == "spain" || normCleaned == "es" || normCleaned == "remoto ue" || normCleaned == "europe" || normCleaned == "worldwide"

        if !placeholders.contains(normCleaned) && !isGenericCountry {
            return cleaned
        }

        // 1. Spanish city mentioned in title or description
        if let city = inferSpanishCity(from: title) ?? inferSpanishCity(from: description) {
            return city
        }

        // 2. Pattern like "Teamleiter Steuern in Euskirchen" in title
        if let titleCity = extractCityFromTitle(title) {
            return titleCity
        }

        // 3. Recognized European city or country in description/title (useful for Arbeitnow / Remotive)
        let combinedNorm = SpainGeoDatabase.normalize("\(title) \(description)")
        let europeanHints: [(needle: String, label: String)] = [
            ("zurich", "Zürich, Suiza"),
            ("geneva", "Ginebra, Suiza"),
            ("ginebra", "Ginebra, Suiza"),
            ("basel", "Basilea, Suiza"),
            ("bern", "Berna, Suiza"),
            ("switzerland", "Suiza"),
            ("suiza", "Suiza"),
            ("berlin", "Berlín, Alemania"),
            ("munich", "Múnich, Alemania"),
            ("munchen", "Múnich, Alemania"),
            ("frankfurt", "Fráncfort, Alemania"),
            ("hamburg", "Hamburgo, Alemania"),
            ("germany", "Alemania"),
            ("deutschland", "Alemania"),
            ("alemania", "Alemania"),
            ("paris", "París, Francia"),
            ("lyon", "Lyon, Francia"),
            ("france", "Francia"),
            ("francia", "Francia"),
            ("london", "Londres, Reino Unido"),
            ("londres", "Londres, Reino Unido"),
            ("amsterdam", "Ámsterdam, Países Bajos"),
            ("dublin", "Dublín, Irlanda"),
            ("lisbon", "Lisboa, Portugal"),
            ("lisboa", "Lisboa, Portugal"),
            ("porto", "Oporto, Portugal"),
            ("portugal", "Portugal"),
            ("spain", "España"),
            ("espana", "España")
        ]
        for hint in europeanHints {
            if containsWholeWord(combinedNorm, word: hint.needle) {
                return hint.label
            }
        }

        if isGenericCountry {
            return cleaned
        }
        return workMode == .remote ? "Ciudad no especificada (Remoto)" : "Ciudad no especificada"
    }

    private static func isNonJobBoilerplateLink(url: URL, title: String) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let blockedHosts = [
            "play.google.com", "apps.apple.com", "itunes.apple.com",
            "facebook.com", "twitter.com", "x.com", "instagram.com",
            "youtube.com", "tiktok.com"
        ]
        if blockedHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
            return true
        }
        if host.contains("linkedin.com") && path.contains("/company/") {
            return true
        }
        let blockedPaths = ["/login", "/registro", "/register", "/privacidad", "/privacy", "/cookies", "/aviso-legal", "/contacto", "/contact"]
        if blockedPaths.contains(where: { path.contains($0) }) {
            return true
        }
        let normTitle = SpainGeoDatabase.normalize(title)
        let blockedTitles: Set<String> = [
            "disponible en google play",
            "descargar en app store",
            "descargar en la app store",
            "iniciar sesion",
            "registrate",
            "politica de privacidad",
            "politica de cookies",
            "cookies",
            "aviso legal",
            "buscar empleo",
            "ver mas",
            "ver todas"
        ]
        return blockedTitles.contains(normTitle) || normTitle.contains("google play") || normTitle.contains("app store")
    }

    private static func cleanRawLocation(_ raw: String) -> String {
        let parts = raw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var deduplicated: [String] = []
        for part in parts {
            let normPart = SpainGeoDatabase.normalize(part)
            if !deduplicated.contains(where: { SpainGeoDatabase.normalize($0) == normPart }) {
                deduplicated.append(part)
            }
        }
        return deduplicated.joined(separator: ", ")
    }

    private static func extractCityFromTitle(_ title: String) -> String? {
        let pattern = #"\b(?:in|en)\s+([A-ZÁÉÍÓÚÜÑ][A-Za-zÁÉÍÓÚÜÑáéíóúüñ\-]{2,}(?:\s+[A-ZÁÉÍÓÚÜÑ][A-Za-zÁÉÍÓÚÜÑáéíóúüñ\-]{2,})?)\s*$"#
        guard let captured = firstCapture(in: title, pattern: pattern) else { return nil }
        let norm = SpainGeoDatabase.normalize(captured)
        let stopWords: Set<String> = ["remote", "remoto", "tech", "software", "sales", "team", "home", "office", "english", "spanish", "german"]
        if stopWords.contains(norm) { return nil }
        return captured.trimmingCharacters(in: .whitespacesAndNewlines)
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
            if containsWholeWord(norm, word: SpainGeoDatabase.normalize(city)) {
                return city
            }
        }
        return nil
    }
}
