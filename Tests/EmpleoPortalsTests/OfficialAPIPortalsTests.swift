import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals

@Suite("Official & Open API Spain Portals Tests")
struct OfficialAPIPortalsTests {
    @Test("InfoJobsConnector sends Basic auth and parses items, salary and teleworking")
    func infoJobsParsing() async throws {
        let json = """
        {
          "items": [
            {
              "id": "ij-999",
              "title": "Senior iOS Swift Developer",
              "link": "https://www.infojobs.net/madrid/senior-ios/of-ij-999",
              "city": "Madrid",
              "province": { "value": "Madrid" },
              "author": { "name": "Banco Digital España" },
              "salaryMin": { "value": "55.000 €" },
              "salaryMax": { "value": "68.000 €" },
              "salaryPeriod": { "value": "Bruto/año" },
              "teleworking": { "value": "Híbrido" },
              "requirementMin": "5 años con Swift y SwiftUI. Inglés B2.",
              "published": "2026-11-30T10:00:00Z"
            }
          ]
        }
        """
        let client = MockHTTPClient { _ in
            HTTPResponse(statusCode: 200, body: Data(json.utf8))
        }
        let secrets = InMemorySecretStore(initialValues: [
            PortalSecretKeys.infoJobsClientId: "client-123",
            PortalSecretKeys.infoJobsClientSecret: "secret-456"
        ])
        let connector = InfoJobsConnector(httpClient: client, secretStore: secrets)
        let offers = try await connector.search(criteria: SearchCriteria(targetRoles: ["Swift"], locationQuery: "Madrid"))

        #expect(offers.count == 1)
        let offer = offers[0]
        #expect(offer.portal == .infoJobs)
        #expect(offer.externalId == "ij-999")
        #expect(offer.company == "Banco Digital España")
        #expect(offer.workMode == .hybrid)
        #expect(offer.salaryMinEUR == 55000)
        #expect(offer.salaryMaxEUR == 68000)
        #expect(offer.applicationChannel == .officialAPI)

        let reqs = await client.requests
        #expect(reqs.first?.headers["Authorization"]?.hasPrefix("Basic ") == true)
    }

    @Test("AdzunaConnector parses Spanish job search results with coordinates and salary")
    func adzunaParsing() async throws {
        let json = """
        {
          "results": [
            {
              "id": "49001",
              "title": "Backend Swift Vapor Engineer",
              "company": { "display_name": "Cloud Iberia" },
              "location": { "display_name": "Barcelona, Cataluña" },
              "latitude": 41.3874,
              "longitude": 2.1686,
              "salary_min": 48000,
              "salary_max": 60000,
              "description": "Trabajo remoto en España con salario competitivo.",
              "redirect_url": "https://www.adzuna.es/land/ad/49001",
              "created": "2026-11-29T09:00:00Z"
            }
          ]
        }
        """
        let client = MockHTTPClient { _ in HTTPResponse(statusCode: 200, body: Data(json.utf8)) }
        let secrets = InMemorySecretStore(initialValues: [
            PortalSecretKeys.adzunaAppId: "adz-id",
            PortalSecretKeys.adzunaAppKey: "adz-key"
        ])
        let connector = AdzunaConnector(httpClient: client, secretStore: secrets)
        let offers = try await connector.search(criteria: SearchCriteria(targetRoles: ["Swift"], locationQuery: "Barcelona"))

        #expect(offers.count == 1)
        #expect(offers[0].portal == .adzuna)
        #expect(offers[0].salaryMinEUR == 48000)
        #expect(offers[0].latitude == 41.3874)
        #expect(offers[0].workMode == .remote)
    }

    @Test("JoobleConnector sends POST JSON and parses offers")
    func joobleParsing() async throws {
        let json = """
        {
          "jobs": [
            {
              "id": 7711,
              "title": "Ingeniero macOS",
              "company": "Software Norte",
              "location": "Bilbao",
              "salary": "50.000 - 62.000 €",
              "snippet": "Desarrollo nativo macOS en remoto.",
              "link": "https://es.jooble.org/desc/7711",
              "updated": "2026-11-28T12:00:00.0000000"
            }
          ]
        }
        """
        let client = MockHTTPClient { _ in HTTPResponse(statusCode: 200, body: Data(json.utf8)) }
        let secrets = InMemorySecretStore(initialValues: [PortalSecretKeys.joobleAPIKey: "jbl-key"])
        let connector = JoobleConnector(httpClient: client, secretStore: secrets)
        let offers = try await connector.search(criteria: SearchCriteria(targetRoles: ["macOS"]))

        #expect(offers.count == 1)
        #expect(offers[0].portal == .jooble)
        #expect(offers[0].salaryMinEUR == 50000)
        #expect(offers[0].salaryMaxEUR == 62000)
        let reqs = await client.requests
        #expect(reqs.first?.method == "POST")
    }

    @Test("Remotive and Arbeitnow filter to Spain/Europe/Worldwide remote offers without API keys")
    func remotiveAndArbeitnow() async throws {
        let remotiveJSON = """
        {
          "jobs": [
            {
              "id": 1,
              "url": "https://remotive.com/remote-jobs/1",
              "title": "Senior Swift Developer",
              "company_name": "EuroApp",
              "candidate_required_location": "Spain / Europe",
              "salary": "€60,000 - €75,000",
              "description": "<p>Remote from Spain.</p>"
            },
            {
              "id": 2,
              "url": "https://remotive.com/remote-jobs/2",
              "title": "Senior Swift Developer",
              "company_name": "USOnly",
              "candidate_required_location": "USA Only",
              "salary": "$140,000",
              "description": "<p>Must live in US.</p>"
            }
          ]
        }
        """
        let remotiveClient = MockHTTPClient { _ in HTTPResponse(statusCode: 200, body: Data(remotiveJSON.utf8)) }
        let remotiveOffers = try await RemotiveConnector(httpClient: remotiveClient)
            .search(criteria: SearchCriteria(targetRoles: ["Swift"]))
        #expect(remotiveOffers.count == 1)
        #expect(remotiveOffers[0].company == "EuroApp")

        let arbeitnowJSON = """
        {
          "data": [
            {
              "slug": "swift-madrid-1",
              "company_name": "Berlin-Madrid Hub",
              "title": "iOS / macOS Engineer",
              "description": "English B2 required",
              "remote": true,
              "url": "https://www.arbeitnow.com/jobs/swift-madrid-1",
              "tags": ["Swift", "macOS"],
              "location": "Madrid, Spain"
            }
          ]
        }
        """
        let arbeitnowClient = MockHTTPClient { _ in HTTPResponse(statusCode: 200, body: Data(arbeitnowJSON.utf8)) }
        let arbeitnowOffers = try await ArbeitnowConnector(httpClient: arbeitnowClient)
            .search(criteria: SearchCriteria(targetRoles: ["macOS"]))
        #expect(arbeitnowOffers.count == 1)
        #expect(arbeitnowOffers[0].portal == .arbeitnow)
    }
}
