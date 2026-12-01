import EmpleoCore
import Foundation
import PDFKit

public enum ProfileCVImporter {
    public static func extractText(from url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            let data = try Data(contentsOf: url)
            return try extractText(fromPDFData: data)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    public static func extractText(fromPDFData data: Data) throws -> String {
        guard let document = PDFDocument(data: data) else {
            throw AIError.invalidResponse("No se pudo abrir el archivo PDF.")
        }
        var pagesText: [String] = []
        for idx in 0..<document.pageCount {
            if let pageString = document.page(at: idx)?.string, !pageString.isEmpty {
                pagesText.append(pageString)
            }
        }
        return pagesText.joined(separator: "\n")
    }

    public static func importProfile(from url: URL, orchestrator: AIOrchestrator) async throws -> CandidateProfile {
        let rawText = try extractText(from: url)
        return try await importProfile(fromText: rawText, orchestrator: orchestrator)
    }

    public static func importProfile(fromText rawText: String, orchestrator: AIOrchestrator) async throws -> CandidateProfile {
        let systemPrompt = """
        Eres un parser experto de currículums (CV). Extrae la información real del texto sin inventar datos.
        Responde EXCLUSIVAMENTE con JSON válido con esta estructura:
        {
          "fullName": "...",
          "headline": "...",
          "email": "...",
          "phone": "...",
          "location": "...",
          "contactSchedule": "... o null",
          "summary": "...",
          "personalWebsite": "... o null",
          "portfolioURL": "... o null",
          "linkedInURL": "... o null",
          "gitHubURL": "... o null",
          "experiences": [{"role":"...","company":"...","location":"...","startDate":"YYYY-MM","endDate":null,"isCurrent":true,"summary":"...","highlights":["..."],"technologies":["..."]}],
          "education": [{"degree":"...","institution":"...","startYear":"YYYY","endYear":"YYYY","details":""}],
          "skills": [{"name":"...","category":"Técnica","yearsOfExperience":1}],
          "languages": [{"language":"...","minimumLevel":"B2"}],
          "projects": [{"name":"...","url":null,"description":"...","technologies":[]}]
        }
        """

        let userPrompt = "TEXTO DEL CV:\n\(rawText.prefix(16000))"

        do {
            let execution = try await orchestrator.execute(task: .deepAnalysis, systemPrompt: systemPrompt, userPrompt: userPrompt)
            let jsonStr = LLMCostCalculator.extractJSONObject(from: execution.response.content)
            guard let data = jsonStr.data(using: .utf8),
                  let dto = try? JSONDecoder().decode(ImportedProfileDTO.self, from: data) else {
                return parseHeuristically(from: rawText)
            }
            return dto.toCandidateProfile(fallback: parseHeuristically(from: rawText))
        } catch AIError.noEligibleModel {
            return parseHeuristically(from: rawText)
        }
    }

    public static func parseHeuristically(from text: String) -> CandidateProfile {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let fullName = lines.first?
            .replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let headline = lines.dropFirst().first ?? ""

        let email = firstMatch(in: text, pattern: #"[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#) ?? ""
        let phone = firstMatch(in: text, pattern: #"(?:\+?\d{1,3}[\s-]?)?(?:\d[\s-]?){8,12}"#) ?? ""

        var github: String?
        var linkedin: String?
        var website: String?
        let urls = allMatches(in: text, pattern: #"https?://[^\s)\]>,"']+"#)
        for url in urls {
            let low = url.lowercased()
            if low.contains("github.com") {
                github = github ?? url
            } else if low.contains("linkedin.com") {
                linkedin = linkedin ?? url
            } else if website == nil {
                website = url
            }
        }

        var contactSchedule: String?
        for line in lines {
            let low = SpainGeoDatabase.normalize(line)
            if low.contains("horario de contacto") || low.contains("disponibilidad horaria") || low.contains("horario:") {
                if let colon = line.firstIndex(of: ":") {
                    contactSchedule = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    contactSchedule = line
                }
                break
            }
        }

        let detectedLanguages = extractLanguages(from: text)
        return CandidateProfile(
            fullName: fullName,
            headline: headline,
            email: email,
            phone: phone.trimmingCharacters(in: .whitespacesAndNewlines),
            location: "España",
            contactSchedule: contactSchedule,
            summary: lines.prefix(5).joined(separator: " "),
            personalWebsite: website,
            linkedInURL: linkedin,
            gitHubURL: github,
            languages: detectedLanguages.isEmpty
                ? [LanguageRequirement(language: "Español", minimumLevel: .c2)]
                : detectedLanguages
        )
    }

    private static func extractLanguages(from text: String) -> [LanguageRequirement] {
        let norm = SpainGeoDatabase.normalize(text)
        let pairs: [(String, String)] = [
            ("ingles", "Inglés"), ("english", "Inglés"),
            ("espanol", "Español"), ("castellano", "Español"),
            ("aleman", "Alemán"), ("frances", "Francés"),
            ("catalan", "Catalán"), ("euskera", "Euskera")
        ]
        var result: [LanguageRequirement] = []
        for (key, display) in pairs {
            guard let range = norm.range(of: key) else { continue }
            let tailStart = range.upperBound
            let tailEnd = norm.index(tailStart, offsetBy: 25, limitedBy: norm.endIndex) ?? norm.endIndex
            let rawTail = String(norm[tailStart..<tailEnd])
            let segment = rawTail.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" }).first.map(String.init) ?? rawTail
            let upperSegment = segment.uppercased()
            let level = LanguageLevel.allCases.reversed().first { upperSegment.contains($0.rawValue) } ?? .b2
            if !result.contains(where: { $0.language == display }) {
                result.append(LanguageRequirement(language: display, minimumLevel: level))
            }
        }
        return result
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        allMatches(in: text, pattern: pattern).first
    }

    private static func allMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: nsRange).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}

private struct ImportedProfileDTO: Decodable {
    let fullName: String?
    let headline: String?
    let email: String?
    let phone: String?
    let location: String?
    let contactSchedule: String?
    let summary: String?
    let personalWebsite: String?
    let portfolioURL: String?
    let linkedInURL: String?
    let gitHubURL: String?
    let experiences: [ExpDTO]?
    let education: [EduDTO]?
    let skills: [SkillDTO]?
    let languages: [LangDTO]?
    let projects: [ProjDTO]?

    struct ExpDTO: Decodable {
        let role: String
        let company: String
        let location: String?
        let startDate: String?
        let endDate: String?
        let isCurrent: Bool?
        let summary: String?
        let highlights: [String]?
        let technologies: [String]?
    }
    struct EduDTO: Decodable {
        let degree: String
        let institution: String
        let startYear: String?
        let endYear: String?
        let details: String?
    }
    struct SkillDTO: Decodable {
        let name: String
        let category: String?
        let yearsOfExperience: Double?
    }
    struct LangDTO: Decodable {
        let language: String
        let minimumLevel: String?
    }
    struct ProjDTO: Decodable {
        let name: String
        let url: String?
        let description: String?
        let technologies: [String]?
    }

    func toCandidateProfile(fallback: CandidateProfile) -> CandidateProfile {
        CandidateProfile(
            fullName: (fullName?.isEmpty == false) ? fullName! : fallback.fullName,
            headline: (headline?.isEmpty == false) ? headline! : fallback.headline,
            email: (email?.isEmpty == false) ? email! : fallback.email,
            phone: (phone?.isEmpty == false) ? phone! : fallback.phone,
            location: (location?.isEmpty == false) ? location! : fallback.location,
            contactSchedule: contactSchedule ?? fallback.contactSchedule,
            summary: (summary?.isEmpty == false) ? summary! : fallback.summary,
            personalWebsite: personalWebsite ?? fallback.personalWebsite,
            portfolioURL: portfolioURL ?? fallback.portfolioURL,
            linkedInURL: linkedInURL ?? fallback.linkedInURL,
            gitHubURL: gitHubURL ?? fallback.gitHubURL,
            experiences: (experiences ?? []).map {
                WorkExperience(
                    role: $0.role,
                    company: $0.company,
                    location: $0.location ?? "España",
                    startDate: $0.startDate ?? "",
                    endDate: $0.endDate,
                    isCurrent: $0.isCurrent ?? false,
                    summary: $0.summary ?? "",
                    highlights: $0.highlights ?? [],
                    technologies: $0.technologies ?? []
                )
            },
            education: (education ?? []).map {
                EducationItem(
                    degree: $0.degree,
                    institution: $0.institution,
                    startYear: $0.startYear ?? "",
                    endYear: $0.endYear,
                    details: $0.details ?? ""
                )
            },
            skills: (skills ?? []).map {
                SkillItem(name: $0.name, category: $0.category ?? "Técnica", yearsOfExperience: $0.yearsOfExperience ?? 1)
            },
            languages: (languages ?? []).map {
                LanguageRequirement(
                    language: $0.language,
                    minimumLevel: LanguageLevel(rawValue: ($0.minimumLevel ?? "B2").uppercased()) ?? .b2
                )
            },
            projects: (projects ?? []).map {
                PortfolioProject(name: $0.name, url: $0.url, description: $0.description ?? "", technologies: $0.technologies ?? [])
            }
        )
    }
}
