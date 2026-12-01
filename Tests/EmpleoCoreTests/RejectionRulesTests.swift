import Foundation
import Testing
@testable import EmpleoCore

@Suite("Rejection Rules & Banned Companies Tests")
struct RejectionRulesTests {
    private func makeOffer(
        title: String = "Senior Backend Swift Engineer",
        company: String = "Acme Tech",
        location: String = "Madrid",
        workMode: WorkMode = .remote,
        salaryMin: Int? = 50000,
        salaryMax: Int? = 60000,
        languages: [LanguageRequirement] = [.init(language: "Inglés", minimumLevel: .b2)],
        description: String = "Desarrollo de microservicios escalables.",
        requirements: [String] = ["Swift", "Docker"]
    ) -> JobOffer {
        JobOffer(
            portal: .tecnoempleo,
            externalId: "te-1",
            url: URL(string: "https://www.tecnoempleo.com/te-1")!,
            title: title,
            company: company,
            location: location,
            workMode: workMode,
            salaryMinEUR: salaryMin,
            salaryMaxEUR: salaryMax,
            requiredLanguages: languages,
            description: description,
            requirements: requirements
        )
    }

    @Test("Rejects offers from banned companies ignoring case, accents and legal suffixes")
    func bannedCompanyRejection() {
        let criteria = SearchCriteria(targetRoles: ["Backend"])
        let banned = [BannedCompany(name: "Consultora Cárnica S.L.")]
        let offer = makeOffer(company: "consultora carnica")

        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: banned)

        #expect(result.isRejected == true)
        #expect(result.matches == false)
        #expect(result.score == 0)
        #expect(result.rejectionReasons.contains { $0.localizedCaseInsensitiveContains("baneada") })
    }

    @Test("Rejects offers matching excluded roles")
    func excludedRoleRejection() {
        let criteria = SearchCriteria(
            targetRoles: ["Developer"],
            rejection: RejectionCriteria(excludedRoles: ["Becario", "Junior", "Consultor SAP"])
        )
        let offer = makeOffer(title: "Desarrollador Junior Swift")
        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: [])

        #expect(result.isRejected == true)
        #expect(result.matches == false)
        #expect(result.rejectionReasons.contains { $0.localizedCaseInsensitiveContains("Junior") })
    }

    @Test("Rejects offers requiring excluded language at or above threshold while allowing lower levels")
    func excludedLanguageRejection() {
        let criteria = SearchCriteria(
            targetRoles: ["Backend"],
            rejection: RejectionCriteria(
                excludedLanguages: [
                    LanguageExclusion(language: "Alemán", rejectAtOrAboveLevel: nil),
                    LanguageExclusion(language: "Inglés", rejectAtOrAboveLevel: .c2)
                ]
            )
        )

        let germanOffer = makeOffer(languages: [.init(language: "Aleman", minimumLevel: .a2)])
        let germanResult = OfferFilterEngine.evaluate(offer: germanOffer, criteria: criteria, bannedCompanies: [])
        #expect(germanResult.isRejected == true)
        #expect(germanResult.rejectionReasons.contains { $0.localizedCaseInsensitiveContains("alem") })

        let englishC2Offer = makeOffer(languages: [.init(language: "Inglés", minimumLevel: .c2)])
        let englishC2Result = OfferFilterEngine.evaluate(offer: englishC2Offer, criteria: criteria, bannedCompanies: [])
        #expect(englishC2Result.isRejected == true)

        let englishB2Offer = makeOffer(languages: [.init(language: "Inglés", minimumLevel: .b2)])
        let englishB2Result = OfferFilterEngine.evaluate(offer: englishB2Offer, criteria: criteria, bannedCompanies: [])
        #expect(englishB2Result.isRejected == false)
    }

    @Test("Rejects offers when required language exceeds candidate level and policy is enabled")
    func exceedsCandidateLanguageLevel() {
        let criteria = SearchCriteria(
            targetRoles: ["Backend"],
            candidateLanguages: [.init(language: "Inglés", minimumLevel: .b2)],
            rejection: RejectionCriteria(rejectIfLanguageExceedsCandidate: true)
        )
        let offer = makeOffer(languages: [.init(language: "Inglés", minimumLevel: .c1)])
        let result = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: [])

        #expect(result.isRejected == true)
        #expect(!result.rejectionReasons.isEmpty)
    }

    @Test("Rejects offers by excluded keywords, excluded work mode, excluded location and low/missing salary")
    func excludedKeywordsModeLocationAndSalary() {
        let criteria = SearchCriteria(
            targetRoles: ["Backend"],
            rejection: RejectionCriteria(
                excludedKeywords: ["guardias 24x7", "COBOL"],
                excludedWorkModes: [.onsite],
                excludedLocations: ["Andorra"],
                rejectBelowSalaryEUR: 45000,
                rejectIfSalaryMissing: true
            )
        )

        let badOffer = makeOffer(
            location: "Andorra la Vella",
            workMode: .onsite,
            salaryMin: 30000,
            salaryMax: 38000,
            description: "Se requieren guardias 24x7 y mantenimiento COBOL."
        )
        let res1 = OfferFilterEngine.evaluate(offer: badOffer, criteria: criteria, bannedCompanies: [])
        #expect(res1.isRejected == true)
        #expect(res1.rejectionReasons.count >= 4)

        let missingSalaryOffer = makeOffer(salaryMin: nil, salaryMax: nil)
        let res2 = OfferFilterEngine.evaluate(offer: missingSalaryOffer, criteria: criteria, bannedCompanies: [])
        #expect(res2.isRejected == true)
        #expect(res2.rejectionReasons.contains { $0.localizedCaseInsensitiveContains("salario") })
    }
}
