import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoPortals

struct FailingConnector: JobPortalConnector {
    let portal: PortalSource = .jooble
    func search(criteria: SearchCriteria) async throws -> [JobOffer] {
        throw PortalError.httpError(statusCode: 503, message: "Service Unavailable")
    }
}

struct StubConnector: JobPortalConnector {
    let portal: PortalSource
    let offers: [JobOffer]
    func search(criteria: SearchCriteria) async throws -> [JobOffer] { offers }
}

@Suite("Portal Aggregator & Deduplicator Tests")
struct PortalAggregatorTests {
    @Test("Aggregates multiple portals concurrently, isolates failures and deduplicates offers")
    func aggregatorResilienceAndDedup() async {
        let offer1 = JobOffer(
            portal: .infoJobs,
            externalId: "1",
            url: URL(string: "https://infojobs.net/1")!,
            title: "Senior Swift Developer",
            company: "Acme España S.L.",
            location: "Madrid",
            salaryMinEUR: 50000,
            salaryMaxEUR: 60000,
            description: "Descripción completa"
        )
        let duplicateFromAdzuna = JobOffer(
            portal: .adzuna,
            externalId: "adz-9",
            url: URL(string: "https://adzuna.es/9")!,
            title: "Senior Swift Developer",
            company: "Acme España",
            location: "Madrid",
            description: "Corta"
        )

        let aggregator = PortalAggregator(connectors: [
            StubConnector(portal: .infoJobs, offers: [offer1]),
            StubConnector(portal: .adzuna, offers: [duplicateFromAdzuna]),
            FailingConnector()
        ])

        let report = await aggregator.fetchAll(
            criteria: SearchCriteria(targetRoles: ["Swift"]),
            enabledPortals: [.infoJobs, .adzuna, .jooble]
        )

        #expect(report.offers.count == 1)
        #expect(report.offers[0].salaryMinEUR == 50000)
        #expect(report.errors.count == 1)
        #expect(report.errors[0].portal == .jooble)
    }
}
