import Testing
@testable import EmpleoCore

@Suite("SemVer AppVersion Tests")
struct AppVersionTests {
    @Test("Parses and compares semantic versions including v prefix")
    func semverCompare() {
        let v1 = SemVer(string: "v0.1.0")
        let v2 = SemVer(string: "0.4.0")
        let v3 = SemVer(string: "1.0.0-beta.1")

        #expect(v1 != nil)
        #expect(v2 != nil)
        #expect(v3 != nil)
        #expect(v1! < v2!)
        #expect(v2! < v3!)
        #expect(AppVersion.current == "0.4.0")
    }
}
