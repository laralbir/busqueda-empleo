import Foundation
import Testing
@testable import EmpleoDaemonCore

@Suite("LaunchAgent Manager Tests")
struct LaunchAgentManagerTests {
    @Test("Generates valid launchd plist XML containing label and daemon binary path")
    func plistGeneration() {
        let plist = LaunchAgentManager.generatePlistXML(
            label: "com.laralbir.busqueda-empleo.daemon",
            daemonExecutablePath: "/Applications/EmpleoRadar.app/Contents/MacOS/empleo-daemon",
            logPath: "/Users/carlos/Library/Application Support/EmpleoRadar/daemon.log"
        )

        #expect(plist.contains("com.laralbir.busqueda-empleo.daemon"))
        #expect(plist.contains("/Applications/EmpleoRadar.app/Contents/MacOS/empleo-daemon"))
        #expect(plist.contains("<key>RunAtLoad</key>"))
        #expect(plist.contains("<true/>"))
        #expect(plist.contains("<key>KeepAlive</key>"))
    }
}
