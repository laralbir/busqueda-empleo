import Foundation

public enum PortalSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case infoJobs = "infojobs"
    case adzuna = "adzuna"
    case jooble = "jooble"
    case tecnoempleo = "tecnoempleo"
    case manfred = "manfred"
    case infoempleo = "infoempleo"
    case remotive = "remotive"
    case arbeitnow = "arbeitnow"
    case mcp = "mcp"
    case manual = "manual"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .infoJobs: return "InfoJobs"
        case .adzuna: return "Adzuna España"
        case .jooble: return "Jooble España"
        case .tecnoempleo: return "Tecnoempleo"
        case .manfred: return "Manfred"
        case .infoempleo: return "Infoempleo"
        case .remotive: return "Remotive"
        case .arbeitnow: return "Arbeitnow"
        case .mcp: return "Portal MCP"
        case .manual: return "Importación Manual"
        }
    }

    public var supportsOfficialAPI: Bool {
        switch self {
        case .infoJobs, .adzuna, .jooble, .remotive, .arbeitnow, .mcp:
            return true
        case .tecnoempleo, .manfred, .infoempleo, .manual:
            return false
        }
    }
}

public enum WorkMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case onsite = "onsite"
    case hybrid = "hybrid"
    case remote = "remote"
    case unknown = "unknown"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .onsite: return "Presencial"
        case .hybrid: return "Híbrido"
        case .remote: return "Remoto"
        case .unknown: return "No especificado"
        }
    }
}

public enum SalaryPeriod: String, Codable, Sendable, CaseIterable {
    case annual
    case monthly
    case hourly
}

public enum OfferStatus: String, Codable, Sendable, CaseIterable {
    case new
    case seen
    case saved
    case applied
    case rejected

    public var displayName: String {
        switch self {
        case .new: return "Nueva"
        case .seen: return "Vista"
        case .saved: return "Guardada"
        case .applied: return "Aplicada"
        case .rejected: return "Rechazada"
        }
    }
}

public enum ApplicationChannel: String, Codable, Sendable, CaseIterable {
    case officialAPI
    case emailDirect
    case externalATS
    case restrictedWeb
    case unknown
}

public enum LanguageLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case a1 = "A1"
    case a2 = "A2"
    case b1 = "B1"
    case b2 = "B2"
    case c1 = "C1"
    case c2 = "C2"

    public var rank: Int {
        switch self {
        case .a1: return 1
        case .a2: return 2
        case .b1: return 3
        case .b2: return 4
        case .c1: return 5
        case .c2: return 6
        }
    }

    public static func < (lhs: LanguageLevel, rhs: LanguageLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

public struct LanguageRequirement: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var language: String
    public var minimumLevel: LanguageLevel

    public init(id: UUID = UUID(), language: String, minimumLevel: LanguageLevel) {
        self.id = id
        self.language = language
        self.minimumLevel = minimumLevel
    }
}

public struct JobOffer: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var portal: PortalSource
    public var externalId: String
    public var url: URL
    public var title: String
    public var company: String
    public var location: String
    public var latitude: Double?
    public var longitude: Double?
    public var workMode: WorkMode
    public var salaryMinEUR: Int?
    public var salaryMaxEUR: Int?
    public var salaryPeriod: SalaryPeriod
    public var requiredLanguages: [LanguageRequirement]
    public var benefits: [String]
    public var description: String
    public var requirements: [String]
    public var publishedAt: Date?
    public var fetchedAt: Date
    public var status: OfferStatus
    public var isViewed: Bool
    public var isApplied: Bool
    public var appliedAt: Date?
    public var rejectionReasons: [String]
    public var matchScore: Double?
    public var semanticScore: Double?
    public var viabilityScore: Double?
    public var aiViabilitySummary: String?
    public var applicationChannel: ApplicationChannel

    public init(
        id: UUID = UUID(),
        portal: PortalSource,
        externalId: String,
        url: URL,
        title: String,
        company: String,
        location: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        workMode: WorkMode = .unknown,
        salaryMinEUR: Int? = nil,
        salaryMaxEUR: Int? = nil,
        salaryPeriod: SalaryPeriod = .annual,
        requiredLanguages: [LanguageRequirement] = [],
        benefits: [String] = [],
        description: String = "",
        requirements: [String] = [],
        publishedAt: Date? = nil,
        fetchedAt: Date = Date(),
        status: OfferStatus = .new,
        isViewed: Bool = false,
        isApplied: Bool = false,
        appliedAt: Date? = nil,
        rejectionReasons: [String] = [],
        matchScore: Double? = nil,
        semanticScore: Double? = nil,
        viabilityScore: Double? = nil,
        aiViabilitySummary: String? = nil,
        applicationChannel: ApplicationChannel = .unknown
    ) {
        self.id = id
        self.portal = portal
        self.externalId = externalId
        self.url = url
        self.title = title
        self.company = company
        self.location = location
        self.latitude = latitude
        self.longitude = longitude
        self.workMode = workMode
        self.salaryMinEUR = salaryMinEUR
        self.salaryMaxEUR = salaryMaxEUR
        self.salaryPeriod = salaryPeriod
        self.requiredLanguages = requiredLanguages
        self.benefits = benefits
        self.description = description
        self.requirements = requirements
        self.publishedAt = publishedAt
        self.fetchedAt = fetchedAt
        self.status = status
        self.isViewed = isViewed
        self.isApplied = isApplied
        self.appliedAt = appliedAt
        self.rejectionReasons = rejectionReasons
        self.matchScore = matchScore
        self.semanticScore = semanticScore
        self.viabilityScore = viabilityScore
        self.aiViabilitySummary = aiViabilitySummary
        self.applicationChannel = applicationChannel
    }

    /// Annualized EUR salary range (min, max).
    public var annualizedSalaryRangeEUR: (min: Int?, max: Int?) {
        let factor: Int
        switch salaryPeriod {
        case .annual: factor = 1
        case .monthly: factor = 12
        case .hourly: factor = 1800
        }
        return (salaryMinEUR.map { $0 * factor }, salaryMaxEUR.map { $0 * factor })
    }

    /// Clean city/location display string, avoiding raw placeholders like "Remote job".
    public var displayLocation: String {
        let parts = location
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
        let cleaned = deduplicated.joined(separator: ", ")
        let norm = SpainGeoDatabase.normalize(cleaned)
        let placeholders: Set<String> = [
            "", "remote", "remote job", "remoto", "100% remoto",
            "teletrabajo", "work from home", "wfh", "anywhere",
            "n/a", "na", "unknown", "no especificado", "no especificada"
        ]
        if placeholders.contains(norm) {
            return workMode == .remote ? "Ciudad no especificada (Remoto)" : "Ciudad no especificada"
        }
        return cleaned
    }
}

public struct BannedCompany: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var reason: String?
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, reason: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.reason = reason
        self.createdAt = createdAt
    }
}
