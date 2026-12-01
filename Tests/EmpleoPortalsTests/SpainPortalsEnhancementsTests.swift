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

    @Test("Resolves job city/location accurately, parses array jobLocation, rejects Meuse false positive, and extracts Deutsch/English")
    func cityResolutionAndLanguageAndRemotiveFilter() async throws {
        // 1. JobOffer.displayLocation avoids raw "Remote job"
        let legacyOffer = JobOffer(
            portal: .arbeitnow,
            externalId: "arb-1",
            url: URL(string: "https://arbeitnow.com/1")!,
            title: "Software Test Engineer",
            company: "SwissPeak Partners GmbH",
            location: "Remote job",
            workMode: .remote
        )
        #expect(legacyOffer.displayLocation == "Ciudad no especificada (Remoto)")

        // 2. ParsingHelpers.resolveLocation extracts country/city from description or deduplicates
        #expect(ParsingHelpers.resolveLocation(rawLocation: "Madrid, Madrid", title: "Dev", description: "", workMode: .onsite) == "Madrid")
        #expect(ParsingHelpers.resolveLocation(rawLocation: "Remote job", title: "Test Engineer", description: "Find more Jobs in Switzerland on Arbeitnow", workMode: .remote) == "Suiza")
        #expect(ParsingHelpers.resolveLocation(rawLocation: "Remote job", title: "Swift Dev", description: "Equipo distribuido en Barcelona", workMode: .remote) == "Barcelona")
        #expect(ParsingHelpers.resolveLocation(rawLocation: "Remote job", title: "Remote QA", description: "No city mentioned", workMode: .remote) == "Ciudad no especificada (Remoto)")

        // 3. RemotiveConnector.isRelevantToSpain does NOT match "Meuse" as "eu"
        #expect(RemotiveConnector.isRelevantToSpain("Meuse, Grand Est, France") == false)
        #expect(RemotiveConnector.isRelevantToSpain("Europe / EMEA") == true)
        #expect(RemotiveConnector.isRelevantToSpain("Spain") == true)
        #expect(RemotiveConnector.isRelevantToSpain("EU Only") == true)

        // 4. ParsingHelpers.extractLanguages supports German/French/English tokens
        let langs = ParsingHelpers.extractLanguages(from: "Sehr gutes Deutsch und fliessendes Englisch, French B1.")
        #expect(langs.contains(where: { $0.language == "Alemán" }))
        #expect(langs.contains(where: { $0.language == "Inglés" }))
        #expect(langs.contains(where: { $0.language == "Francés" }))

        // 5. JSON-LD with jobLocation array resolves clean city and coordinates
        let jsonLDArrayHTML = """
        <html><head><script type="application/ld+json">
        {
          "@type": "JobPosting",
          "identifier": "ld-arr-1",
          "title": "iOS Architect",
          "description": "Trabajo híbrido",
          "hiringOrganization": {"name": "AppCo"},
          "jobLocation": [{"@type": "Place", "address": {"addressLocality": "Valencia", "addressRegion": "Valencia"}}],
          "url": "https://example.com/job/1"
        }
        </script></head></html>
        """
        let parsed = ParsingHelpers.extractJSONLDJobPostings(from: jsonLDArrayHTML, portal: .tecnoempleo, defaultBaseURL: "https://www.tecnoempleo.com")
        #expect(parsed.count == 1)
        #expect(parsed[0].location == "Valencia")
        #expect(parsed[0].latitude != nil)

        // 6. HTML fallback ignores app store / footer boilerplate links like "Disponible en Google Play"
        let noisyHTML = """
        <html><body>
          <footer>
            <a href="https://play.google.com/store/apps/details?id=es.portal.trabajo">Disponible en Google Play</a>
            <a href="https://apps.apple.com/es/app/empleo/id12345">Descargar en App Store</a>
          </footer>
          <article>
            <a href="/oferta/backend-swift-madrid-42">Backend Swift Developer</a>
            <span>Madrid · 50.000€</span>
          </article>
        </body></html>
        """
        let cleanOffers = ParsingHelpers.extractHTMLFallbackOffers(from: noisyHTML, portal: .infoempleo, baseURL: "https://www.infoempleo.com")
        #expect(cleanOffers.count == 1)
        #expect(cleanOffers[0].title == "Backend Swift Developer")
    }
}
