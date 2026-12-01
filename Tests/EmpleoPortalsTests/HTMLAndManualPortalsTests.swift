import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoPortals

@Suite("HTML / JSON-LD Spain Portals & Manual Importer Tests")
struct HTMLAndManualPortalsTests {
    private let sampleJSONLDHTML = """
    <html>
      <head>
        <script type="application/ld+json">
        {
          "@context": "https://schema.org/",
          "@type": "JobPosting",
          "identifier": { "value": "te-888" },
          "title": "Arquitecto Swift macOS",
          "description": "Desarrollo de app nativa en Madrid, modalidad híbrida. Seguro médico y horario flexible.",
          "hiringOrganization": { "name": "Tech España S.L." },
          "jobLocation": {
            "address": { "addressLocality": "Madrid", "addressRegion": "Madrid", "addressCountry": "ES" }
          },
          "baseSalary": {
            "currency": "EUR",
            "value": { "minValue": 52000, "maxValue": 65000, "unitText": "YEAR" }
          },
          "url": "https://www.tecnoempleo.com/oferta/te-888"
        }
        </script>
      </head>
      <body><h1>Oferta</h1></body>
    </html>
    """

    @Test("Tecnoempleo, Manfred and Infoempleo parse JSON-LD JobPosting cleanly with zero delay in tests")
    func jsonLDPortals() async throws {
        let client = MockHTTPClient { _ in
            HTTPResponse(statusCode: 200, body: Data(self.sampleJSONLDHTML.utf8))
        }

        let tecno = TecnoempleoConnector(httpClient: client, requestDelaySeconds: 0)
        let manfred = ManfredConnector(httpClient: client, requestDelaySeconds: 0)
        let infoempleo = InfoempleoConnector(httpClient: client, requestDelaySeconds: 0)

        let criteria = SearchCriteria(targetRoles: ["Swift"], locationQuery: "Madrid")
        let teOffers = try await tecno.search(criteria: criteria)
        let mfOffers = try await manfred.search(criteria: criteria)
        let ieOffers = try await infoempleo.search(criteria: criteria)

        #expect(teOffers.count == 1)
        #expect(teOffers[0].portal == .tecnoempleo)
        #expect(teOffers[0].salaryMinEUR == 52000)
        #expect(teOffers[0].salaryMaxEUR == 65000)
        #expect(teOffers[0].workMode == .hybrid)

        #expect(mfOffers.count == 1)
        #expect(mfOffers[0].portal == .manfred)
        #expect(ieOffers.count == 1)
        #expect(ieOffers[0].portal == .infoempleo)
    }

    @Test("ManualOfferImporter imports pasted job text and extracts salary and work mode")
    func manualImporter() throws {
        let text = """
        Senior macOS Developer
        Empresa: Innovatech Madrid
        Ubicación: Madrid (Híbrido)
        Salario: 55.000€ - 65.000€ bruto anual
        Requisitos: Swift, SwiftUI, inglés B2. Seguro médico privado.
        """
        let offer = try ManualOfferImporter.importFromText(
            text,
            url: URL(string: "https://www.linkedin.com/jobs/view/99999")
        )

        #expect(offer.portal == .manual)
        #expect(offer.title == "Senior macOS Developer")
        #expect(offer.company == "Innovatech Madrid")
        #expect(offer.workMode == .hybrid)
        #expect(offer.salaryMinEUR == 55000)
        #expect(offer.salaryMaxEUR == 65000)
        #expect(offer.applicationChannel == .restrictedWeb)
    }
}
