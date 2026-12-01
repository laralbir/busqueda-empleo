import Foundation

public enum DaemonScheduleMode: String, Codable, Sendable, CaseIterable {
    case interval
    case fixedTimes
}

public struct DailyScheduleTime: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { String(format: "%02d:%02d", hour, minute) }
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = max(0, min(23, hour))
        self.minute = max(0, min(59, minute))
    }

    public var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }
}

public struct PortalSettings: Codable, Sendable, Equatable, Identifiable {
    public var id: String { portal.rawValue }
    public var portal: PortalSource
    public var isEnabled: Bool
    public var rateLimitSeconds: Double
    public var maxPages: Int

    public init(portal: PortalSource, isEnabled: Bool = true, rateLimitSeconds: Double = 2.0, maxPages: Int = 1) {
        self.portal = portal
        self.isEnabled = isEnabled
        self.rateLimitSeconds = rateLimitSeconds
        self.maxPages = max(1, maxPages)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.portal = try c.decode(PortalSource.self, forKey: .portal)
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.rateLimitSeconds = try c.decodeIfPresent(Double.self, forKey: .rateLimitSeconds) ?? 2.0
        self.maxPages = max(1, try c.decodeIfPresent(Int.self, forKey: .maxPages) ?? 1)
    }

    public static var defaults: [PortalSettings] {
        [
            PortalSettings(portal: .infoJobs, isEnabled: true, rateLimitSeconds: 0.5, maxPages: 2),
            PortalSettings(portal: .adzuna, isEnabled: true, rateLimitSeconds: 0.5, maxPages: 2),
            PortalSettings(portal: .jooble, isEnabled: true, rateLimitSeconds: 0.5, maxPages: 1),
            PortalSettings(portal: .tecnoempleo, isEnabled: true, rateLimitSeconds: 2.0, maxPages: 1),
            PortalSettings(portal: .manfred, isEnabled: true, rateLimitSeconds: 2.0, maxPages: 1),
            PortalSettings(portal: .infoempleo, isEnabled: true, rateLimitSeconds: 2.0, maxPages: 1),
            PortalSettings(portal: .remotive, isEnabled: true, rateLimitSeconds: 0.5, maxPages: 1),
            PortalSettings(portal: .arbeitnow, isEnabled: true, rateLimitSeconds: 0.5, maxPages: 1)
        ]
    }
}

public enum MCPTransportType: String, Codable, Sendable, CaseIterable, Identifiable {
    case streamableHTTP
    case stdio

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .streamableHTTP: return "HTTP (Streamable MCP)"
        case .stdio: return "Local (stdio)"
        }
    }
}

public struct MCPPortalServerConfig: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var transport: MCPTransportType
    public var endpointURL: String
    public var command: String
    public var arguments: [String]
    public var searchToolName: String
    public var countryCode: String
    public var authTokenSecretRef: String?

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        transport: MCPTransportType = .streamableHTTP,
        endpointURL: String = "",
        command: String = "",
        arguments: [String] = [],
        searchToolName: String = "search_jobs",
        countryCode: String = "es",
        authTokenSecretRef: String? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.transport = transport
        self.endpointURL = endpointURL
        self.command = command
        self.arguments = arguments
        self.searchToolName = searchToolName
        self.countryCode = countryCode
        self.authTokenSecretRef = authTokenSecretRef
    }
}

public struct AutoApplyPolicy: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var minimumViabilityScore: Double
    public var requireKnownSalary: Bool
    public var allowOfficialAPIOnly: Bool
    public var blockedKeywords: [String]

    public init(
        enabled: Bool = false,
        minimumViabilityScore: Double = 80,
        requireKnownSalary: Bool = true,
        allowOfficialAPIOnly: Bool = true,
        blockedKeywords: [String] = ["captcha", "turnstile", "prueba técnica obligatoria", "video interview"]
    ) {
        self.enabled = enabled
        self.minimumViabilityScore = minimumViabilityScore
        self.requireKnownSalary = requireKnownSalary
        self.allowOfficialAPIOnly = allowOfficialAPIOnly
        self.blockedKeywords = blockedKeywords
    }
}

public struct DaemonConfig: Codable, Sendable, Equatable {
    public var scheduleMode: DaemonScheduleMode
    public var intervalMinutes: Int
    public var fixedTimes: [DailyScheduleTime]
    /// Calendar Gregorian weekdays: 1 = Sunday ... 7 = Saturday
    public var activeWeekdays: Set<Int>
    public var autoAnalyzeWithAI: Bool
    public var autoGenerateMaterials: Bool
    public var minimumMatchScoreForAI: Double
    public var minimumViabilityScoreForCV: Double
    public var autoApplyPolicy: AutoApplyPolicy
    public var launchAtLogin: Bool
    public var notifyOnHighViability: Bool
    public var highViabilityNotificationThreshold: Double

    public init(
        scheduleMode: DaemonScheduleMode = .interval,
        intervalMinutes: Int = 120,
        fixedTimes: [DailyScheduleTime] = [
            DailyScheduleTime(hour: 9, minute: 0),
            DailyScheduleTime(hour: 14, minute: 0),
            DailyScheduleTime(hour: 19, minute: 0)
        ],
        activeWeekdays: Set<Int> = [2, 3, 4, 5, 6],
        autoAnalyzeWithAI: Bool = true,
        autoGenerateMaterials: Bool = true,
        minimumMatchScoreForAI: Double = 30,
        minimumViabilityScoreForCV: Double = 65,
        autoApplyPolicy: AutoApplyPolicy = AutoApplyPolicy(),
        launchAtLogin: Bool = false,
        notifyOnHighViability: Bool = true,
        highViabilityNotificationThreshold: Double = 80
    ) {
        self.scheduleMode = scheduleMode
        self.intervalMinutes = max(5, intervalMinutes)
        self.fixedTimes = fixedTimes
        self.activeWeekdays = activeWeekdays
        self.autoAnalyzeWithAI = autoAnalyzeWithAI
        self.autoGenerateMaterials = autoGenerateMaterials
        self.minimumMatchScoreForAI = minimumMatchScoreForAI
        self.minimumViabilityScoreForCV = minimumViabilityScoreForCV
        self.autoApplyPolicy = autoApplyPolicy
        self.launchAtLogin = launchAtLogin
        self.notifyOnHighViability = notifyOnHighViability
        self.highViabilityNotificationThreshold = highViabilityNotificationThreshold
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.scheduleMode = try c.decodeIfPresent(DaemonScheduleMode.self, forKey: .scheduleMode) ?? .interval
        self.intervalMinutes = max(5, try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 120)
        self.fixedTimes = try c.decodeIfPresent([DailyScheduleTime].self, forKey: .fixedTimes) ?? [
            DailyScheduleTime(hour: 9, minute: 0),
            DailyScheduleTime(hour: 14, minute: 0),
            DailyScheduleTime(hour: 19, minute: 0)
        ]
        self.activeWeekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .activeWeekdays) ?? [2, 3, 4, 5, 6]
        self.autoAnalyzeWithAI = try c.decodeIfPresent(Bool.self, forKey: .autoAnalyzeWithAI) ?? true
        self.autoGenerateMaterials = try c.decodeIfPresent(Bool.self, forKey: .autoGenerateMaterials) ?? true
        self.minimumMatchScoreForAI = try c.decodeIfPresent(Double.self, forKey: .minimumMatchScoreForAI) ?? 30
        self.minimumViabilityScoreForCV = try c.decodeIfPresent(Double.self, forKey: .minimumViabilityScoreForCV) ?? 65
        self.autoApplyPolicy = try c.decodeIfPresent(AutoApplyPolicy.self, forKey: .autoApplyPolicy) ?? AutoApplyPolicy()
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        self.notifyOnHighViability = try c.decodeIfPresent(Bool.self, forKey: .notifyOnHighViability) ?? true
        self.highViabilityNotificationThreshold = try c.decodeIfPresent(Double.self, forKey: .highViabilityNotificationThreshold) ?? 80
    }
}

public enum DaemonLifecycleState: String, Codable, Sendable {
    case stopped
    case running
    case paused
    case runningPass
    case error

    public var displayName: String {
        switch self {
        case .stopped: return "Detenido"
        case .running: return "Activo"
        case .paused: return "Pausado"
        case .runningPass: return "Ejecutando pasada"
        case .error: return "Error"
        }
    }
}

public struct DaemonStatusSnapshot: Codable, Sendable, Equatable {
    public var state: DaemonLifecycleState
    public var pid: Int32?
    public var lastRunAt: Date?
    public var nextRunAt: Date?
    public var lastPassNewOffers: Int
    public var lastPassRejectedOffers: Int
    public var lastPassAnalyzedOffers: Int
    public var lastError: String?

    public init(
        state: DaemonLifecycleState = .stopped,
        pid: Int32? = nil,
        lastRunAt: Date? = nil,
        nextRunAt: Date? = nil,
        lastPassNewOffers: Int = 0,
        lastPassRejectedOffers: Int = 0,
        lastPassAnalyzedOffers: Int = 0,
        lastError: String? = nil
    ) {
        self.state = state
        self.pid = pid
        self.lastRunAt = lastRunAt
        self.nextRunAt = nextRunAt
        self.lastPassNewOffers = lastPassNewOffers
        self.lastPassRejectedOffers = lastPassRejectedOffers
        self.lastPassAnalyzedOffers = lastPassAnalyzedOffers
        self.lastError = lastError
    }
}
