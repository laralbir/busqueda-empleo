import Foundation

public struct EmpleoBackupArchive: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var appVersion: String
    public var exportedAt: Date
    public var includesOffersAndMaterials: Bool
    public var profile: CandidateProfile
    public var criteria: SearchCriteria
    public var portalSettings: [PortalSettings]
    public var mcpPortalServers: [MCPPortalServerConfig]
    public var llmModels: [LLMModelConfig]
    public var orchestratorConfig: OrchestratorConfig
    public var daemonConfig: DaemonConfig
    public var bannedCompanies: [BannedCompany]
    public var offers: [JobOffer]
    public var generatedMaterials: [GeneratedApplicationMaterial]
    public var interviewPreps: [InterviewPrepGuide]
    public var applicationDrafts: [ApplicationDraft]

    public init(
        schemaVersion: Int = EmpleoBackupArchive.currentSchemaVersion,
        appVersion: String = AppVersion.current,
        exportedAt: Date = Date(),
        includesOffersAndMaterials: Bool = true,
        profile: CandidateProfile = CandidateProfile(),
        criteria: SearchCriteria = SearchCriteria(),
        portalSettings: [PortalSettings] = PortalSettings.defaults,
        mcpPortalServers: [MCPPortalServerConfig] = [],
        llmModels: [LLMModelConfig] = [],
        orchestratorConfig: OrchestratorConfig = OrchestratorConfig(),
        daemonConfig: DaemonConfig = DaemonConfig(),
        bannedCompanies: [BannedCompany] = [],
        offers: [JobOffer] = [],
        generatedMaterials: [GeneratedApplicationMaterial] = [],
        interviewPreps: [InterviewPrepGuide] = [],
        applicationDrafts: [ApplicationDraft] = []
    ) {
        self.schemaVersion = schemaVersion
        self.appVersion = appVersion
        self.exportedAt = exportedAt
        self.includesOffersAndMaterials = includesOffersAndMaterials
        self.profile = profile
        self.criteria = criteria
        self.portalSettings = portalSettings
        self.mcpPortalServers = mcpPortalServers
        self.llmModels = llmModels
        self.orchestratorConfig = orchestratorConfig
        self.daemonConfig = daemonConfig
        self.bannedCompanies = bannedCompanies
        self.offers = offers
        self.generatedMaterials = generatedMaterials
        self.interviewPreps = interviewPreps
        self.applicationDrafts = applicationDrafts
    }

    public var summaryText: String {
        let expCount = profile.experiences.count
        let modelCount = llmModels.count
        let bannedCount = bannedCompanies.count
        if includesOffersAndMaterials {
            return "Perfil/CV (\(expCount) exp.), \(modelCount) modelos IA, \(bannedCount) empresas baneadas, \(offers.count) ofertas, \(generatedMaterials.count) CVs/cartas y \(interviewPreps.count) guías de entrevista."
        }
        return "Perfil/CV (\(expCount) exp.), \(modelCount) modelos IA, \(bannedCount) empresas baneadas y configuración completa (sin ofertas ni materiales)."
    }
}
