import Foundation
import Testing
@testable import EmpleoCore

@Suite("Criteria Matcher & Spain Geo Tests")
struct CriteriaMatcherTests {
    private func sampleOffer(
        title: String = "Senior Swift Developer",
        company: String = "Tech Iberia SL",
        location: String = "Madrid",
        lat: Double? = nil,
        lon: Double? = nil,
        workMode: WorkMode = .hybrid,
        salaryMin: Int? = 50000,
        salaryMax: Int? = 65000,
        salaryPeriod: SalaryPeriod = .annual,
        languages: [LanguageRequirement] = [.init(language: "Español", minimumLevel: .c1), .init(language: "Inglés", minimumLevel: .b2)],
        benefits: [String] = ["Seguro médico", "Horario flexible"],
        description: String = "Desarrollo de aplicaciones macOS e iOS con Swift 6 y SwiftUI."
    ) -> JobOffer {
        JobOffer(
            portal: .infoJobs,
            externalId: "ij-100",
            url: URL(string: "https://www.infojobs.net/oferta/ij-100")!,
            title: title,
            company: company,
            location: location,
            latitude: lat,
            longitude: lon,
            workMode: workMode,
            salaryMinEUR: salaryMin,
            salaryMaxEUR: salaryMax,
            salaryPeriod: salaryPeriod,
            requiredLanguages: languages,
            benefits: benefits,
            description: description,
            requirements: ["Swift", "SwiftUI"]
        )
    }

    @Test("Matches ideal offer in Spain within salary, language, radius and benefits")
    func idealMatch() {
        let criteria = SearchCriteria(
            targetRoles: ["Swift Developer", "iOS Engineer"],
            requiredKeywords: ["Swift"],
            preferredKeywords: ["SwiftUI", "macOS"],
            minSalaryEUR: 45000,
            maxSalaryEUR: 75000,
            includeUnknownSalary: true,
            allowedWorkModes: [.hybrid, .remote],
            locationQuery: "Madrid",
            radiusKm: 30,
            candidateLanguages: [
                LanguageRequirement(language: "Español", minimumLevel: .c2),
                LanguageRequirement(language: "Inglés", minimumLevel: .c1)
            ],
            desiredBenefits: ["Seguro médico", "Horario flexible"]
        )

        let offer = sampleOffer(location: "Alcobendas")
        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: [])

        #expect(result.isRejected == false)
        #expect(result.matches == true)
        #expect(result.score >= 70)
        #expect(result.warnings.isEmpty)
    }

    @Test("SpainGeoDatabase measures Haversine distance accurately and accent-insensitively")
    func spainGeoDistance() {
        let madridToAlcobendas = SpainGeoDatabase.distanceKm(from: "Madrid", to: "Alcobendas")
        let madridToToledo = SpainGeoDatabase.distanceKm(from: "Madrid", to: "Toledo")
        let malagaNoAccent = SpainGeoDatabase.coordinates(for: "Malaga")
        let malagaAccent = SpainGeoDatabase.coordinates(for: "Málaga")

        #expect(madridToAlcobendas != nil)
        #expect((madridToAlcobendas ?? 999) < 25)
        #expect(madridToToledo != nil)
        #expect((madridToToledo ?? 0) > 60)
        #expect(malagaNoAccent == malagaAccent)
    }

    @Test("Rejects or fails positive match when onsite offer is outside radius")
    func outsideRadius() {
        let criteria = SearchCriteria(
            targetRoles: ["Swift"],
            allowedWorkModes: [.onsite, .hybrid],
            locationQuery: "Madrid",
            radiusKm: 25
        )
        let offer = sampleOffer(location: "Valencia", workMode: .onsite)
        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: [])

        #expect(result.matches == false)
        #expect(!result.warnings.isEmpty)
    }

    @Test("Remote offer matches regardless of geographic radius when remote is allowed")
    func remoteBypassesRadius() {
        let criteria = SearchCriteria(
            targetRoles: ["Swift"],
            allowedWorkModes: [.remote],
            locationQuery: "Madrid",
            radiusKm: 15
        )
        let offer = sampleOffer(location: "Barcelona", workMode: .remote)
        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: [])

        #expect(result.isRejected == false)
        #expect(result.matches == true)
    }

    @Test("Normalizes monthly salary to annual EUR before matching range")
    func monthlySalaryNormalization() {
        let criteria = SearchCriteria(
            targetRoles: ["Swift"],
            minSalaryEUR: 42000,
            maxSalaryEUR: 60000
        )
        let offer = sampleOffer(salaryMin: 4000, salaryMax: 4500, salaryPeriod: .monthly)
        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: [])

        #expect(result.isRejected == false)
        #expect(result.matches == true)
    }
}
