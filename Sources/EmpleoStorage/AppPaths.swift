import Foundation

public enum AppPaths {
    public static let bundleIdentifier = "com.laralbir.busqueda-empleo"
    public static let launchAgentLabel = "com.laralbir.busqueda-empleo.daemon"

    public static var applicationSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("EmpleoRadar", isDirectory: true)
    }

    public static var databaseURL: URL {
        applicationSupportDirectory.appendingPathComponent("empleoradar.sqlite")
    }

    public static var daemonRuntimeURL: URL {
        applicationSupportDirectory.appendingPathComponent("daemon-runtime.json")
    }

    public static var daemonLogURL: URL {
        applicationSupportDirectory.appendingPathComponent("daemon.log")
    }

    public static var activityLogURL: URL {
        applicationSupportDirectory.appendingPathComponent("activity.log")
    }

    public static var exportsDirectory: URL {
        applicationSupportDirectory.appendingPathComponent("exports", isDirectory: true)
    }

    public static var launchAgentsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    public static var launchAgentPlistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(launchAgentLabel).plist")
    }

    public static func ensureDirectoriesExist() throws {
        try FileManager.default.createDirectory(at: applicationSupportDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
    }
}
