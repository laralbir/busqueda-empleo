import Foundation

public enum ActivityLogLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case info
    case warning
    case error

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .info: return "Info"
        case .warning: return "Aviso"
        case .error: return "Error"
        }
    }
}

public enum ActivityLogCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case portals
    case ai
    case daemon
    case offers
    case materials
    case profile
    case system

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .portals: return "Portales"
        case .ai: return "IA y Modelos"
        case .daemon: return "Daemon"
        case .offers: return "Ofertas"
        case .materials: return "CV y Entrevista"
        case .profile: return "Perfil"
        case .system: return "Sistema"
        }
    }
}

public struct ActivityLogEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var level: ActivityLogLevel
    public var category: ActivityLogCategory
    public var action: String
    public var message: String
    public var source: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: ActivityLogLevel = .info,
        category: ActivityLogCategory,
        action: String,
        message: String,
        source: String = "GUI"
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.action = action
        self.message = message
        self.source = source
    }
}
