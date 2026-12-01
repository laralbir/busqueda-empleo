import Foundation

public enum AutoApplyRiskLevel: String, Codable, Sendable, CaseIterable {
    case low
    case medium
    case high
    case prohibited

    public var displayName: String {
        switch self {
        case .low: return "Bajo"
        case .medium: return "Medio"
        case .high: return "Alto"
        case .prohibited: return "Prohibido"
        }
    }
}

public struct AutoApplyAssessment: Codable, Sendable, Equatable {
    public var riskLevel: AutoApplyRiskLevel
    public var canAutoApply: Bool
    public var reasons: [String]
    public var recommendedAction: String

    public init(
        riskLevel: AutoApplyRiskLevel,
        canAutoApply: Bool,
        reasons: [String],
        recommendedAction: String
    ) {
        self.riskLevel = riskLevel
        self.canAutoApply = canAutoApply
        self.reasons = reasons
        self.recommendedAction = recommendedAction
    }
}

public struct OfferAnalysisResult: Codable, Sendable, Equatable {
    public var viabilityScore: Double
    public var isViable: Bool
    public var summary: String
    public var strengths: [String]
    public var gaps: [String]
    public var atsKeywords: [String]
    public var modelUsed: String

    public init(
        viabilityScore: Double,
        isViable: Bool,
        summary: String,
        strengths: [String] = [],
        gaps: [String] = [],
        atsKeywords: [String] = [],
        modelUsed: String = ""
    ) {
        self.viabilityScore = viabilityScore
        self.isViable = isViable
        self.summary = summary
        self.strengths = strengths
        self.gaps = gaps
        self.atsKeywords = atsKeywords
        self.modelUsed = modelUsed
    }
}

public struct TailoredCV: Codable, Sendable, Equatable {
    public var targetTitle: String
    public var professionalSummary: String
    public var highlightedSkills: [String]
    public var tailoredExperiences: [WorkExperience]
    public var education: [EducationItem]
    public var languages: [LanguageRequirement]
    public var projects: [PortfolioProject]
    public var atsKeywordsIncluded: [String]

    public init(
        targetTitle: String,
        professionalSummary: String,
        highlightedSkills: [String],
        tailoredExperiences: [WorkExperience],
        education: [EducationItem],
        languages: [LanguageRequirement],
        projects: [PortfolioProject],
        atsKeywordsIncluded: [String]
    ) {
        self.targetTitle = targetTitle
        self.professionalSummary = professionalSummary
        self.highlightedSkills = highlightedSkills
        self.tailoredExperiences = tailoredExperiences
        self.education = education
        self.languages = languages
        self.projects = projects
        self.atsKeywordsIncluded = atsKeywordsIncluded
    }
}

public struct GeneratedApplicationMaterial: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var offerId: UUID
    public var offerTitle: String
    public var company: String
    public var tailoredCV: TailoredCV
    public var coverLetter: String
    public var markdownCV: String
    public var htmlCV: String
    public var modelUsed: String
    public var createdAt: Date
    public var autoApplyAssessment: AutoApplyAssessment

    public init(
        id: UUID = UUID(),
        offerId: UUID,
        offerTitle: String,
        company: String,
        tailoredCV: TailoredCV,
        coverLetter: String,
        markdownCV: String,
        htmlCV: String,
        modelUsed: String,
        createdAt: Date = Date(),
        autoApplyAssessment: AutoApplyAssessment
    ) {
        self.id = id
        self.offerId = offerId
        self.offerTitle = offerTitle
        self.company = company
        self.tailoredCV = tailoredCV
        self.coverLetter = coverLetter
        self.markdownCV = markdownCV
        self.htmlCV = htmlCV
        self.modelUsed = modelUsed
        self.createdAt = createdAt
        self.autoApplyAssessment = autoApplyAssessment
    }
}

public enum ApplicationDraftStatus: String, Codable, Sendable, CaseIterable {
    case pendingApproval
    case sent
    case cancelled

    public var displayName: String {
        switch self {
        case .pendingApproval: return "Pendiente de confirmación"
        case .sent: return "Enviado"
        case .cancelled: return "Cancelado"
        }
    }
}

public struct ApplicationDraft: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var offerId: UUID
    public var offerTitle: String
    public var company: String
    public var channel: ApplicationChannel
    public var recipientEmail: String?
    public var subject: String
    public var body: String
    public var attachmentPDFPath: String
    public var infoJobsOfferId: String?
    public var riskAssessment: AutoApplyAssessment
    public var status: ApplicationDraftStatus
    public var createdAt: Date
    public var sentAt: Date?

    public init(
        id: UUID = UUID(),
        offerId: UUID,
        offerTitle: String,
        company: String,
        channel: ApplicationChannel,
        recipientEmail: String? = nil,
        subject: String,
        body: String,
        attachmentPDFPath: String,
        infoJobsOfferId: String? = nil,
        riskAssessment: AutoApplyAssessment,
        status: ApplicationDraftStatus = .pendingApproval,
        createdAt: Date = Date(),
        sentAt: Date? = nil
    ) {
        self.id = id
        self.offerId = offerId
        self.offerTitle = offerTitle
        self.company = company
        self.channel = channel
        self.recipientEmail = recipientEmail
        self.subject = subject
        self.body = body
        self.attachmentPDFPath = attachmentPDFPath
        self.infoJobsOfferId = infoJobsOfferId
        self.riskAssessment = riskAssessment
        self.status = status
        self.createdAt = createdAt
        self.sentAt = sentAt
    }
}

public struct InterviewQA: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var category: String
    public var question: String
    public var suggestedAnswer: String

    public init(
        id: UUID = UUID(),
        category: String,
        question: String,
        suggestedAnswer: String
    ) {
        self.id = id
        self.category = category
        self.question = question
        self.suggestedAnswer = suggestedAnswer
    }
}

public struct InterviewPrepGuide: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var offerId: UUID
    public var offerTitle: String
    public var company: String
    public var roleSummary: String
    public var technicalQuestions: [InterviewQA]
    public var behavioralQuestions: [InterviewQA]
    public var questionsToAskCompany: [String]
    public var gapMitigationTips: [String]
    public var salaryNegotiationTips: [String]
    public var modelUsed: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        offerId: UUID,
        offerTitle: String,
        company: String,
        roleSummary: String,
        technicalQuestions: [InterviewQA] = [],
        behavioralQuestions: [InterviewQA] = [],
        questionsToAskCompany: [String] = [],
        gapMitigationTips: [String] = [],
        salaryNegotiationTips: [String] = [],
        modelUsed: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.offerId = offerId
        self.offerTitle = offerTitle
        self.company = company
        self.roleSummary = roleSummary
        self.technicalQuestions = technicalQuestions
        self.behavioralQuestions = behavioralQuestions
        self.questionsToAskCompany = questionsToAskCompany
        self.gapMitigationTips = gapMitigationTips
        self.salaryNegotiationTips = salaryNegotiationTips
        self.modelUsed = modelUsed
        self.createdAt = createdAt
    }
}
