import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals

@Suite("Spain Portals Enhancements (Benefits, Email, HTML Fallback & Pagination)")
struct SpainPortalsEnhancementsTests {
    @Test("Extracts Spanish job benefits and direct contact email")
    func benefitsAndEmailExtraction() {
        let text = """
        Ofrecemos seguro médico privado, cheque restaurante, horario flexible y jornada intensiva en verano.
        Envía tu CV a talento@empresa-es.com para aplicar directamente.
        """
        let benefits = ParsingHelpers.extractBenefits(from: text)
        #expect(benefits.contains("Seguro médico"))
        #expect(benefits.contains("Cheque restaurante"))
        #expect(benefits.contains("Horario flexible"))
        #expect(benefits.contains("Jornada intensiva"))

        let email = ParsingHelpers.extractEmail(from: text)
        #expect(email == "talento@empresa-es.com")
    }

    @Test("Tecnoempleo, Manfred and Infoempleo fall back to HTML link extraction when JSON-LD is absent")
    func htmlFallbackParsing() async throws {
        let htmlNoJSONLD = """
        <html>
          <body>
            <article class="job-card">
              <a href="/oferta-empleo/senior-swift-madrid-101">Senior Swift Developer</a>
              <span class="company">Iberia Apps SL</span>
              <span class="location">Madrid (Híbrido) · 55.000 € - 65.000 € · Seguro médico</span>
            </article>
          </body>
        </html>
        """
        let client = MockHTTPClient { _ in HTTPResponse(statusCode: 200, body: Data(htmlNoJSONLD.utf8)) }
        let criteria = SearchCriteria(targetRoles: ["Swift"], locationQuery: "Madrid")

        let tecnoOffers = try await TecnoempleoConnector(httpClient: client, requestDelaySeconds: 0).search(criteria: criteria)
        let manfredOffers = try await ManfredConnector(httpClient: client, requestDelaySeconds: 0).search(criteria: criteria)
        let infoempleoOffers = try await InfoempleoConnector(httpClient: client, requestDelaySeconds: 0).search(criteria: criteria)

        #expect(tecnoOffers.count == 1)
        #expect(tecnoOffers[0].title.contains("Senior Swift"))
        #expect(tecnoOffers[0].benefits.contains("Seguro médico"))

        #expect(manfredOffers.count == 1)
        #expect(infoempleoOffers.count == 1)
    }

    @Test("InfoJobs and Adzuna paginate across maxPages and stop early when page is empty")
    func paginationAcrossPages() async throws {
        let infoJobsClient = MockHTTPClient { req in
            let page = URLComponents(url: req.url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "page" })?.value ?? "1"
            let body: String
            if page == "1" {
                body = """
                {"items":[{"id":"ij-1","title":"Swift 1","link":"https://www.infojobs.net/1","city":"Madrid"}]}
                """
            } else if page == "2" {
                body = """
                {"items":[{"id":"ij-2","title":"Swift 2","link":"https://www.infojobs.net/2","city":"Madrid"}]}
                """
            } else {
                body = "{\"items\":[]}"
            }
            return HTTPResponse(statusCode: 200, body: Data(body.utf8))
        }
        let ijSecrets = InMemorySecretStore(initialValues: [
            PortalSecretKeys.infoJobsClientId: "id",
            PortalSecretKeys.infoJobsClientSecret: "sec"
        ])
        let ijOffers = try await InfoJobsConnector(httpClient: infoJobsClient, secretStore: ijSecrets, maxPages: 3)
            .search(criteria: SearchCriteria(targetRoles: ["Swift"]))
        #expect(ijOffers.count == 2)

        let adzunaClient = MockHTTPClient { req in
            if req.url.path.hasSuffix("/1") {
                return HTTPResponse(statusCode: 200, body: Data("""
                {"results":[{"id":"a1","title":"Swift A1","redirect_url":"https://adzuna.es/1"}]}
                """.utf8))
            } else {
                return HTTPResponse(statusCode: 200, body: Data("""
                {"results":[{"id":"a2","title":"Swift A2","redirect_url":"https://adzuna.es/2"}]}
                """.utf8))
            }
        }
        let adzSecrets = InMemorySecretStore(initialValues: [
            PortalSecretKeys.adzunaAppId: "aid",
            PortalSecretKeys.adzunaAppKey: "akey"
        ])
        let adzOffers = try await AdzunaConnector(httpClient: adzunaClient, secretStore: adzSecrets, maxPages: 2)
            .search(criteria: SearchCriteria(targetRoles: ["Swift"]))
        #expect(adzOffers.count == 2)
    }
}
