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

    public init(portal: PortalSource, isEnabled: Bool = true, rateLimitSeconds: Double = 2.0) {
        self.portal = portal
        self.isEnabled = isEnabled
        self.rateLimitSeconds = rateLimitSeconds
    }

    public static var defaults: [PortalSettings] {
        [
            PortalSettings(portal: .infoJobs, isEnabled: true, rateLimitSeconds: 0.5),
            PortalSettings(portal: .adzuna, isEnabled: true, rateLimitSeconds: 0.5),
            PortalSettings(portal: .jooble, isEnabled: true, rateLimitSeconds: 0.5),
            PortalSettings(portal: .tecnoempleo, isEnabled: true, rateLimitSeconds: 2.0),
            PortalSettings(portal: .manfred, isEnabled: true, rateLimitSeconds: 2.0),
            PortalSettings(portal: .infoempleo, isEnabled: true, rateLimitSeconds: 2.0),
            PortalSettings(portal: .remotive, isEnabled: true, rateLimitSeconds: 0.5),
            PortalSettings(portal: .arbeitnow, isEnabled: true, rateLimitSeconds: 0.5)
        ]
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
        launchAtLogin: Bool = false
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
