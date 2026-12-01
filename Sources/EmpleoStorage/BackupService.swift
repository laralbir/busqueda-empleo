import EmpleoCore
import Foundation

public enum BackupError: Error, LocalizedError, Sendable {
    case unsupportedSchemaVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "Versión de esquema de backup no soportada: v\(version)."
        }
    }
}

public enum BackupService {
    public static func exportBackup(
        from repository: EmpleoRepository,
        includeOffersAndMaterials: Bool = true
    ) async throws -> EmpleoBackupArchive {
        let profile = try await repository.loadCandidateProfile()
        let criteria = try await repository.loadSearchCriteria()
        let portals = try await repository.loadPortalSettings()
        let mcpServers = try await repository.listMCPPortalServers()
        let llmModels = try await repository.listLLMModels()
        let orchestrator = try await repository.loadOrchestratorConfig()
        let daemon = try await repository.loadDaemonConfig()
        let banned = try await repository.listBannedCompanies()

        let offers: [JobOffer]
        let materials: [GeneratedApplicationMaterial]
        let preps: [InterviewPrepGuide]
        let drafts: [ApplicationDraft]

        if includeOffersAndMaterials {
            offers = try await repository.listOffers()
            materials = try await repository.listGeneratedMaterials()
            preps = try await repository.listInterviewPreps()
            drafts = try await repository.listApplicationDrafts()
        } else {
            offers = []
            materials = []
            preps = []
            drafts = []
        }

        return EmpleoBackupArchive(
            schemaVersion: EmpleoBackupArchive.currentSchemaVersion,
            appVersion: AppVersion.current,
            exportedAt: Date(),
            includesOffersAndMaterials: includeOffersAndMaterials,
            profile: profile,
            criteria: criteria,
            portalSettings: portals,
            mcpPortalServers: mcpServers,
            llmModels: llmModels,
            orchestratorConfig: orchestrator,
            daemonConfig: daemon,
            bannedCompanies: banned,
            offers: offers,
            generatedMaterials: materials,
            interviewPreps: preps,
            applicationDrafts: drafts
        )
    }

    public static func encodeBackup(_ archive: EmpleoBackupArchive) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }

    public static func decodeBackup(from data: Data) throws -> EmpleoBackupArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(EmpleoBackupArchive.self, from: data)
        guard archive.schemaVersion >= 1 && archive.schemaVersion <= EmpleoBackupArchive.currentSchemaVersion else {
            throw BackupError.unsupportedSchemaVersion(archive.schemaVersion)
        }
        return archive
    }

    @discardableResult
    public static func writeBackupFile(
        from repository: EmpleoRepository,
        to url: URL,
        includeOffersAndMaterials: Bool = true
    ) async throws -> EmpleoBackupArchive {
        let archive = try await exportBackup(from: repository, includeOffersAndMaterials: includeOffersAndMaterials)
        let data = try encodeBackup(archive)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return archive
    }

    @discardableResult
    public static func restoreBackup(
        from url: URL,
        into repository: EmpleoRepository,
        restoreOffersAndMaterials: Bool = true
    ) async throws -> EmpleoBackupArchive {
        let data = try Data(contentsOf: url)
        let archive = try decodeBackup(from: data)
        try await restoreBackup(archive, into: repository, restoreOffersAndMaterials: restoreOffersAndMaterials)
        return archive
    }

    public static func restoreBackup(
        _ archive: EmpleoBackupArchive,
        into repository: EmpleoRepository,
        restoreOffersAndMaterials: Bool = true
    ) async throws {
        guard archive.schemaVersion >= 1 && archive.schemaVersion <= EmpleoBackupArchive.currentSchemaVersion else {
            throw BackupError.unsupportedSchemaVersion(archive.schemaVersion)
        }

        try await repository.saveCandidateProfile(archive.profile)
        try await repository.saveSearchCriteria(archive.criteria)
        try await repository.savePortalSettings(archive.portalSettings)
        try await repository.saveMCPPortalServers(archive.mcpPortalServers)
        try await repository.saveLLMModels(archive.llmModels)
        try await repository.saveOrchestratorConfig(archive.orchestratorConfig)
        try await repository.saveDaemonConfig(archive.daemonConfig)

        for company in archive.bannedCompanies {
            try await repository.addBannedCompany(company)
        }

        if restoreOffersAndMaterials && archive.includesOffersAndMaterials {
            if !archive.offers.isEmpty {
                try await repository.upsertOffers(archive.offers)
            }
            for material in archive.generatedMaterials {
                try await repository.saveGeneratedMaterial(material)
            }
            for prep in archive.interviewPreps {
                try await repository.saveInterviewPrep(prep)
            }
            for draft in archive.applicationDrafts {
                try await repository.saveApplicationDraft(draft)
            }
        }
    }
}
