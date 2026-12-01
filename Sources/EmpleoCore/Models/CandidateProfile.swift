import Foundation

public struct WorkExperience: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var role: String
    public var company: String
    public var location: String
    public var startDate: String
    public var endDate: String?
    public var isCurrent: Bool
    public var summary: String
    public var highlights: [String]
    public var technologies: [String]

    public init(
        id: UUID = UUID(),
        role: String,
        company: String,
        location: String = "España",
        startDate: String,
        endDate: String? = nil,
        isCurrent: Bool = false,
        summary: String = "",
        highlights: [String] = [],
        technologies: [String] = []
    ) {
        self.id = id
        self.role = role
        self.company = company
        self.location = location
        self.startDate = startDate
        self.endDate = endDate
        self.isCurrent = isCurrent
        self.summary = summary
        self.highlights = highlights
        self.technologies = technologies
    }
}

public struct EducationItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var degree: String
    public var institution: String
    public var startYear: String
    public var endYear: String?
    public var details: String

    public init(
        id: UUID = UUID(),
        degree: String,
        institution: String,
        startYear: String,
        endYear: String? = nil,
        details: String = ""
    ) {
        self.id = id
        self.degree = degree
        self.institution = institution
        self.startYear = startYear
        self.endYear = endYear
        self.details = details
    }
}

public struct SkillItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var category: String
    public var yearsOfExperience: Double

    public init(id: UUID = UUID(), name: String, category: String = "Técnica", yearsOfExperience: Double = 1) {
        self.id = id
        self.name = name
        self.category = category
        self.yearsOfExperience = yearsOfExperience
    }
}

public struct PortfolioProject: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var url: String?
    public var description: String
    public var technologies: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        url: String? = nil,
        description: String,
        technologies: [String] = []
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.description = description
        self.technologies = technologies
    }
}

public struct CandidateProfile: Codable, Sendable, Equatable {
    public var fullName: String
    public var headline: String
    public var email: String
    public var phone: String
    public var location: String
    public var contactSchedule: String?
    public var summary: String
    public var personalWebsite: String?
    public var portfolioURL: String?
    public var linkedInURL: String?
    public var gitHubURL: String?
    public var experiences: [WorkExperience]
    public var education: [EducationItem]
    public var skills: [SkillItem]
    public var languages: [LanguageRequirement]
    public var projects: [PortfolioProject]

    public init(
        fullName: String = "",
        headline: String = "",
        email: String = "",
        phone: String = "",
        location: String = "Madrid, España",
        contactSchedule: String? = nil,
        summary: String = "",
        personalWebsite: String? = nil,
        portfolioURL: String? = nil,
        linkedInURL: String? = nil,
        gitHubURL: String? = nil,
        experiences: [WorkExperience] = [],
        education: [EducationItem] = [],
        skills: [SkillItem] = [],
        languages: [LanguageRequirement] = [
            LanguageRequirement(language: "Español", minimumLevel: .c2),
            LanguageRequirement(language: "Inglés", minimumLevel: .b2)
        ],
        projects: [PortfolioProject] = []
    ) {
        self.fullName = fullName
        self.headline = headline
        self.email = email
        self.phone = phone
        self.location = location
        self.contactSchedule = contactSchedule
        self.summary = summary
        self.personalWebsite = personalWebsite
        self.portfolioURL = portfolioURL
        self.linkedInURL = linkedInURL
        self.gitHubURL = gitHubURL
        self.experiences = experiences
        self.education = education
        self.skills = skills
        self.languages = languages
        self.projects = projects
    }
}
