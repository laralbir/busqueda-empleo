import EmpleoCore
import EmpleoStorage
import Foundation

public struct PortalFetchError: Sendable, Equatable {
    public let portal: PortalSource
    public let message: String

    public init(portal: PortalSource, message: String) {
        self.portal = portal
        self.message = message
    }
}

public struct PortalAggregationReport: Sendable {
    public let offers: [JobOffer]
    public let errors: [PortalFetchError]

    public init(offers: [JobOffer], errors: [PortalFetchError]) {
        self.offers = offers
        self.errors = errors
    }
}

public enum OfferDeduplicator {
    public static func deduplicate(_ offers: [JobOffer]) -> [JobOffer] {
        var seenExternal = Set<String>()
        var byNormalizedKey: [String: JobOffer] = [:]
        var orderedKeys: [String] = []

        for offer in offers {
            let extKey = "\(offer.portal.rawValue)|\(offer.externalId)"
            if seenExternal.contains(extKey) { continue }
            seenExternal.insert(extKey)

            let normCompany = OfferFilterEngine.normalizeCompanyName(offer.company)
            let normTitle = SpainGeoDatabase.normalize(offer.title)
            let semanticKey = "\(normCompany)|\(normTitle)"

            if let existing = byNormalizedKey[semanticKey] {
                if richnessScore(offer) > richnessScore(existing) {
                    byNormalizedKey[semanticKey] = offer
                }
            } else {
                byNormalizedKey[semanticKey] = offer
                orderedKeys.append(semanticKey)
            }
        }

        return orderedKeys.compactMap { byNormalizedKey[$0] }
    }

    private static func richnessScore(_ offer: JobOffer) -> Int {
        var s = 0
        if offer.salaryMinEUR != nil { s += 3 }
        if offer.salaryMaxEUR != nil { s += 2 }
        if offer.workMode != .unknown { s += 2 }
        if offer.portal.supportsOfficialAPI { s += 2 }
        s += min(5, offer.description.count / 100)
        return s
    }
}

public struct PortalAggregator: Sendable {
    private let connectors: [any JobPortalConnector]

    public init(connectors: [any JobPortalConnector]) {
        self.connectors = connectors
    }

    public static func makeDefault(
        httpClient: HTTPClient = URLSessionHTTPClient(),
        secretStore: SecretStore,
        rateLimits: [PortalSource: Double] = [:]
    ) -> PortalAggregator {
        PortalAggregator(connectors: [
            InfoJobsConnector(httpClient: httpClient, secretStore: secretStore),
            AdzunaConnector(httpClient: httpClient, secretStore: secretStore),
            JoobleConnector(httpClient: httpClient, secretStore: secretStore),
            RemotiveConnector(httpClient: httpClient),
            ArbeitnowConnector(httpClient: httpClient),
            TecnoempleoConnector(httpClient: httpClient, requestDelaySeconds: rateLimits[.tecnoempleo] ?? 2.0),
            ManfredConnector(httpClient: httpClient, requestDelaySeconds: rateLimits[.manfred] ?? 2.0),
            InfoempleoConnector(httpClient: httpClient, requestDelaySeconds: rateLimits[.infoempleo] ?? 2.0)
        ])
    }

    public func fetchAll(criteria: SearchCriteria, enabledPortals: Set<PortalSource>) async -> PortalAggregationReport {
        let activeConnectors = connectors.filter { enabledPortals.contains($0.portal) }
        var collectedOffers: [JobOffer] = []
        var collectedErrors: [PortalFetchError] = []

        await withTaskGroup(of: Result<(PortalSource, [JobOffer]), PortalFetchError>.self) { group in
            for connector in activeConnectors {
                group.addTask {
                    do {
                        let offers = try await connector.search(criteria: criteria)
                        return .success((connector.portal, offers))
                    } catch {
                        return .failure(PortalFetchError(portal: connector.portal, message: error.localizedDescription))
                    }
                }
            }

            for await result in group {
                switch result {
                case .success((_, let offers)):
                    collectedOffers.append(contentsOf: offers)
                case .failure(let err):
                    collectedErrors.append(err)
                }
            }
        }

        let deduplicated = OfferDeduplicator.deduplicate(collectedOffers)
        return PortalAggregationReport(offers: deduplicated, errors: collectedErrors)
    }
}

extension PortalFetchError: Error {}
