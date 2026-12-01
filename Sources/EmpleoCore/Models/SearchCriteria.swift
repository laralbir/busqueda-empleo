import Foundation

public struct LanguageExclusion: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var language: String
    /// When nil, any requirement for this language triggers rejection.
    /// When set, requirements at or above this CEFR level trigger rejection.
    public var rejectAtOrAboveLevel: LanguageLevel?

    public init(id: UUID = UUID(), language: String, rejectAtOrAboveLevel: LanguageLevel? = nil) {
        self.id = id
        self.language = language
        self.rejectAtOrAboveLevel = rejectAtOrAboveLevel
    }
}

public struct RejectionCriteria: Codable, Sendable, Equatable {
    public var excludedRoles: [String]
    public var excludedLanguages: [LanguageExclusion]
    public var excludedKeywords: [String]
    public var excludedWorkModes: Set<WorkMode>
    public var excludedLocations: [String]
    public var rejectBelowSalaryEUR: Int?
    public var rejectIfSalaryMissing: Bool
    public var rejectIfLanguageExceedsCandidate: Bool
    public var rejectIfOutsideRadius: Bool

    public init(
        excludedRoles: [String] = [],
        excludedLanguages: [LanguageExclusion] = [],
        excludedKeywords: [String] = [],
        excludedWorkModes: Set<WorkMode> = [],
        excludedLocations: [String] = [],
        rejectBelowSalaryEUR: Int? = nil,
        rejectIfSalaryMissing: Bool = false,
        rejectIfLanguageExceedsCandidate: Bool = false,
        rejectIfOutsideRadius: Bool = false
    ) {
        self.excludedRoles = excludedRoles
        self.excludedLanguages = excludedLanguages
        self.excludedKeywords = excludedKeywords
        self.excludedWorkModes = excludedWorkModes
        self.excludedLocations = excludedLocations
        self.rejectBelowSalaryEUR = rejectBelowSalaryEUR
        self.rejectIfSalaryMissing = rejectIfSalaryMissing
        self.rejectIfLanguageExceedsCandidate = rejectIfLanguageExceedsCandidate
        self.rejectIfOutsideRadius = rejectIfOutsideRadius
    }
}

public struct SearchCriteria: Codable, Sendable, Equatable {
    public var targetRoles: [String]
    public var requiredKeywords: [String]
    public var preferredKeywords: [String]
    public var minSalaryEUR: Int?
    public var maxSalaryEUR: Int?
    public var includeUnknownSalary: Bool
    public var allowedWorkModes: Set<WorkMode>
    public var locationQuery: String?
    public var radiusKm: Double
    public var candidateLanguages: [LanguageRequirement]
    public var desiredBenefits: [String]
    public var rejection: RejectionCriteria

    public init(
        targetRoles: [String] = [],
        requiredKeywords: [String] = [],
        preferredKeywords: [String] = [],
        minSalaryEUR: Int? = nil,
        maxSalaryEUR: Int? = nil,
        includeUnknownSalary: Bool = true,
        allowedWorkModes: Set<WorkMode> = [.remote, .hybrid, .onsite],
        locationQuery: String? = "Madrid",
        radiusKm: Double = 30,
        candidateLanguages: [LanguageRequirement] = [
            LanguageRequirement(language: "Español", minimumLevel: .c2),
            LanguageRequirement(language: "Inglés", minimumLevel: .b2)
        ],
        desiredBenefits: [String] = [],
        rejection: RejectionCriteria = RejectionCriteria()
    ) {
        self.targetRoles = targetRoles
        self.requiredKeywords = requiredKeywords
        self.preferredKeywords = preferredKeywords
        self.minSalaryEUR = minSalaryEUR
        self.maxSalaryEUR = maxSalaryEUR
        self.includeUnknownSalary = includeUnknownSalary
        self.allowedWorkModes = allowedWorkModes
        self.locationQuery = locationQuery
        self.radiusKm = radiusKm
        self.candidateLanguages = candidateLanguages
        self.desiredBenefits = desiredBenefits
        self.rejection = rejection
    }
}

public struct FilterMatchResult: Codable, Sendable, Equatable {
    public var isRejected: Bool
    public var rejectionReasons: [String]
    public var matches: Bool
    public var score: Double
    public var positiveReasons: [String]
    public var warnings: [String]

    public init(
        isRejected: Bool,
        rejectionReasons: [String],
        matches: Bool,
        score: Double,
        positiveReasons: [String],
        warnings: [String]
    ) {
        self.isRejected = isRejected
        self.rejectionReasons = rejectionReasons
        self.matches = matches
        self.score = score
        self.positiveReasons = positiveReasons
        self.warnings = warnings
    }
}
