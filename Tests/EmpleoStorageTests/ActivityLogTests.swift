import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage

@Suite("Activity Log Storage Tests")
struct ActivityLogTests {
    @Test("Persists, filters by level and category, trims maxEntries, and clears logs")
    func activityLogCRUD() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ActivityLogTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        try await repo.appendActivityLog(ActivityLogEntry(timestamp: t0, level: .info, category: .portals, action: "Buscar", message: "Todo ok", source: "GUI"), maxEntries: 3)
        try await repo.appendActivityLog(ActivityLogEntry(timestamp: t0.addingTimeInterval(1), level: .warning, category: .portals, action: "Timeout", message: "Arbeitnow lento", source: "Daemon"), maxEntries: 3)
        try await repo.appendActivityLog(ActivityLogEntry(timestamp: t0.addingTimeInterval(2), level: .error, category: .ai, action: "Error IA", message: "Sin API Key", source: "GUI"), maxEntries: 3)
        try await repo.appendActivityLog(ActivityLogEntry(timestamp: t0.addingTimeInterval(3), level: .info, category: .offers, action: "Importar", message: "Oferta añadida", source: "GUI"), maxEntries: 3)

        let all = try await repo.listActivityLogs()
        #expect(all.count == 3)
        #expect(all.first?.action == "Importar")

        let errorsOnly = try await repo.listActivityLogs(level: .error)
        #expect(errorsOnly.count == 1)
        #expect(errorsOnly.first?.message == "Sin API Key")

        let portalsOnly = try await repo.listActivityLogs(category: .portals)
        #expect(portalsOnly.count == 1)
        #expect(portalsOnly.first?.source == "Daemon")

        try await repo.clearActivityLogs()
        let empty = try await repo.listActivityLogs()
        #expect(empty.isEmpty)
    }
}
