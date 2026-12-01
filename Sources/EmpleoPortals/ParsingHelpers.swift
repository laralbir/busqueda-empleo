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
            description: desc,
            applicationChannel: .externalATS
        )
    }
}
