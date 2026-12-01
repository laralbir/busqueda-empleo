import EmpleoStorage
import Foundation

public enum LaunchAgentManager {
    public static func generatePlistXML(
        label: String = AppPaths.launchAgentLabel,
        daemonExecutablePath: String,
        logPath: String = AppPaths.daemonLogURL.path
    ) -> String {
        let escapedExec = xmlEscape(daemonExecutablePath)
        let escapedLog = xmlEscape(logPath)
        let escapedLabel = xmlEscape(label)
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(escapedLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(escapedExec)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardOutPath</key>
            <string>\(escapedLog)</string>
            <key>StandardErrorPath</key>
            <string>\(escapedLog)</string>
        </dict>
        </plist>
        """
    }

    public static func isInstalled() -> Bool {
        FileManager.default.fileExists(atPath: AppPaths.launchAgentPlistURL.path)
    }

    public static func install(daemonExecutablePath: String) throws {
        try FileManager.default.createDirectory(at: AppPaths.launchAgentsDirectory, withIntermediateDirectories: true)
        try AppPaths.ensureDirectoriesExist()
        let xml = generatePlistXML(daemonExecutablePath: daemonExecutablePath)
        try xml.write(to: AppPaths.launchAgentPlistURL, atomically: true, encoding: .utf8)
        _ = runLaunchctl(["unload", AppPaths.launchAgentPlistURL.path])
        _ = runLaunchctl(["load", "-w", AppPaths.launchAgentPlistURL.path])
    }

    public static func uninstall() throws {
        if isInstalled() {
            _ = runLaunchctl(["unload", "-w", AppPaths.launchAgentPlistURL.path])
            try FileManager.default.removeItem(at: AppPaths.launchAgentPlistURL)
        }
    }

    @discardableResult
    private static func runLaunchctl(_ arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = arguments
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
