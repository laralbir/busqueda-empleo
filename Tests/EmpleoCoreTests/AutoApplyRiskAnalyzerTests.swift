import Foundation
import Testing
@testable import EmpleoCore

@Suite("Auto-Apply Risk Analyzer Tests")
struct AutoApplyRiskAnalyzerTests {
    @Test("Prohibits auto-apply when offer has CAPTCHA or anti-bot portal")
    func prohibitsCaptchaOrRestrictedPortal() {
        let offer = JobOffer(
            portal: .manual,
            externalId: "li-1",
            url: URL(string: "https://www.linkedin.com/jobs/view/123")!,
            title: "Senior iOS Engineer",
            company: "Global Corp",
            location: "Madrid",
            workMode: .remote,
            salaryMinEUR: 60000,
            salaryMaxEUR: 70000,
            description: "Please complete the verification captcha and essay questions."
        )
        let policy = AutoApplyPolicy(enabled: true, minimumViabilityScore: 70)
        let assessment = AutoApplyRiskAnalyzer.assess(offer: offer, viabilityScore: 90, policy: policy)

        #expect(assessment.riskLevel == .prohibited)
        #expect(assessment.canAutoApply == false)
    }

    @Test("Marks high risk when salary is unknown")
    func highRiskOnMissingSalary() {
        let offer = JobOffer(
            portal: .infoJobs,
            externalId: "ij-2",
            url: URL(string: "https://www.infojobs.net/oferta/ij-2")!,
            title: "Staff Swift Engineer",
            company: "Startup ES",
            location: "Madrid",
            workMode: .hybrid,
            description: "Gran proyecto"
        )
        let policy = AutoApplyPolicy(enabled: true, minimumViabilityScore: 70, requireKnownSalary: true)
        let assessment = AutoApplyRiskAnalyzer.assess(offer: offer, viabilityScore: 85, policy: policy)

        #expect(assessment.riskLevel == .high)
        #expect(assessment.canAutoApply == false)
    }

    @Test("Allows low-risk auto-apply only when policy enabled, official/mailto channel, high viability and salary known")
    func lowRiskEligible() {
        let offer = JobOffer(
            portal: .infoJobs,
            externalId: "ij-3",
            url: URL(string: "https://www.infojobs.net/oferta/ij-3")!,
            title: "Senior Swift Developer",
            company: "Productos Digitales ES",
            location: "Madrid",
            workMode: .remote,
            salaryMinEUR: 55000,
            salaryMaxEUR: 65000,
            description: "Aplicación directa por API oficial.",
            applicationChannel: .officialAPI
        )
        let policy = AutoApplyPolicy(enabled: true, minimumViabilityScore: 75, requireKnownSalary: true)
        let assessment = AutoApplyRiskAnalyzer.assess(offer: offer, viabilityScore: 88, policy: policy)

        #expect(assessment.riskLevel == .low)
        #expect(assessment.canAutoApply == true)
    }
}
