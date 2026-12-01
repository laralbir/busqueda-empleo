import Foundation

public struct GeoCoordinate: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum SpainGeoDatabase {
    private static let cities: [String: GeoCoordinate] = [
        "madrid": GeoCoordinate(latitude: 40.4168, longitude: -3.7038),
        "alcobendas": GeoCoordinate(latitude: 40.5475, longitude: -3.6420),
        "las rozas": GeoCoordinate(latitude: 40.4929, longitude: -3.8737),
        "pozuelo de alarcon": GeoCoordinate(latitude: 40.4329, longitude: -3.8134),
        "getafe": GeoCoordinate(latitude: 40.3082, longitude: -3.7327),
        "leganes": GeoCoordinate(latitude: 40.3272, longitude: -3.7635),
        "alcala de henares": GeoCoordinate(latitude: 40.4818, longitude: -3.3643),
        "tres cantos": GeoCoordinate(latitude: 40.6009, longitude: -3.7081),
        "barcelona": GeoCoordinate(latitude: 41.3874, longitude: 2.1686),
        "hospitalet de llobregat": GeoCoordinate(latitude: 41.3597, longitude: 2.1003),
        "sabadell": GeoCoordinate(latitude: 41.5463, longitude: 2.1086),
        "terrassa": GeoCoordinate(latitude: 41.5632, longitude: 2.0089),
        "sant cugat del valles": GeoCoordinate(latitude: 41.4735, longitude: 2.0852),
        "badalona": GeoCoordinate(latitude: 41.4500, longitude: 2.2474),
        "valencia": GeoCoordinate(latitude: 39.4699, longitude: -0.3763),
        "sevilla": GeoCoordinate(latitude: 37.3891, longitude: -5.9845),
        "zaragoza": GeoCoordinate(latitude: 41.6488, longitude: -0.8891),
        "malaga": GeoCoordinate(latitude: 36.7213, longitude: -4.4214),
        "murcia": GeoCoordinate(latitude: 37.9922, longitude: -1.1307),
        "palma": GeoCoordinate(latitude: 39.5696, longitude: 2.6502),
        "palma de mallorca": GeoCoordinate(latitude: 39.5696, longitude: 2.6502),
        "las palmas": GeoCoordinate(latitude: 28.1235, longitude: -15.4363),
        "las palmas de gran canaria": GeoCoordinate(latitude: 28.1235, longitude: -15.4363),
        "santa cruz de tenerife": GeoCoordinate(latitude: 28.4636, longitude: -16.2518),
        "bilbao": GeoCoordinate(latitude: 43.2630, longitude: -2.9350),
        "alicante": GeoCoordinate(latitude: 38.3452, longitude: -0.4810),
        "cordoba": GeoCoordinate(latitude: 37.8882, longitude: -4.7794),
        "valladolid": GeoCoordinate(latitude: 41.6523, longitude: -4.7245),
        "vigo": GeoCoordinate(latitude: 42.2406, longitude: -8.7207),
        "gijon": GeoCoordinate(latitude: 43.5322, longitude: -5.6611),
        "oviedo": GeoCoordinate(latitude: 43.3619, longitude: -5.8494),
        "a coruna": GeoCoordinate(latitude: 43.3623, longitude: -8.4115),
        "vitoria": GeoCoordinate(latitude: 42.8467, longitude: -2.6716),
        "vitoria-gasteiz": GeoCoordinate(latitude: 42.8467, longitude: -2.6716),
        "granada": GeoCoordinate(latitude: 37.1773, longitude: -3.5986),
        "elche": GeoCoordinate(latitude: 38.2669, longitude: -0.6983),
        "san sebastian": GeoCoordinate(latitude: 43.3183, longitude: -1.9812),
        "donostia": GeoCoordinate(latitude: 43.3183, longitude: -1.9812),
        "pamplona": GeoCoordinate(latitude: 42.8125, longitude: -1.6458),
        "santander": GeoCoordinate(latitude: 43.4623, longitude: -3.8099),
        "toledo": GeoCoordinate(latitude: 39.8628, longitude: -4.0273),
        "salamanca": GeoCoordinate(latitude: 40.9701, longitude: -5.6635),
        "burgos": GeoCoordinate(latitude: 42.3439, longitude: -3.6969),
        "albacete": GeoCoordinate(latitude: 38.9943, longitude: -1.8585),
        "castellon": GeoCoordinate(latitude: 39.9864, longitude: -0.0513),
        "almeria": GeoCoordinate(latitude: 36.8340, longitude: -2.4637),
        "logrono": GeoCoordinate(latitude: 42.4627, longitude: -2.4449),
        "badajoz": GeoCoordinate(latitude: 38.8794, longitude: -6.9707),
        "huelva": GeoCoordinate(latitude: 37.2614, longitude: -6.9447),
        "tarragona": GeoCoordinate(latitude: 41.1189, longitude: 1.2445),
        "lleida": GeoCoordinate(latitude: 41.6176, longitude: 0.6200),
        "girona": GeoCoordinate(latitude: 41.9794, longitude: 2.8214),
        "leon": GeoCoordinate(latitude: 42.5987, longitude: -5.5671),
        "cadiz": GeoCoordinate(latitude: 36.5271, longitude: -6.2886),
        "jaen": GeoCoordinate(latitude: 37.7796, longitude: -3.7849),
        "ourense": GeoCoordinate(latitude: 42.3358, longitude: -7.8639),
        "santiago de compostela": GeoCoordinate(latitude: 42.8782, longitude: -8.5448),
        "marbella": GeoCoordinate(latitude: 36.5101, longitude: -4.8824)
    ]

    public static var availableCities: [String] {
        [
            "Madrid", "Barcelona", "Valencia", "Sevilla", "Zaragoza", "Málaga",
            "Bilbao", "Alicante", "Murcia", "Palma", "Las Palmas", "Valladolid",
            "Vigo", "Gijón", "Oviedo", "A Coruña", "Vitoria-Gasteiz", "Granada",
            "San Sebastián", "Pamplona", "Santander", "Toledo", "Salamanca",
            "Tarragona", "Girona", "Santiago de Compostela", "Alcobendas", "Las Rozas"
        ]
    }

    public static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    public static func coordinates(for locationQuery: String) -> GeoCoordinate? {
        let normalized = normalize(locationQuery)
        if let exact = cities[normalized] {
            return exact
        }
        // Check substrings like "Madrid, España" or "Alcobendas (Madrid)"
        let tokens = normalized
            .replacingOccurrences(of: "(", with: ",")
            .replacingOccurrences(of: ")", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        for token in tokens {
            if let match = cities[token] {
                return match
            }
        }
        for (city, coord) in cities where normalized.contains(city) {
            return coord
        }
        return nil
    }

    public static func distanceKm(from: GeoCoordinate, to: GeoCoordinate) -> Double {
        let earthRadiusKm = 6371.0
        let dLat = (to.latitude - from.latitude) * .pi / 180.0
        let dLon = (to.longitude - from.longitude) * .pi / 180.0
        let lat1 = from.latitude * .pi / 180.0
        let lat2 = to.latitude * .pi / 180.0

        let a = sin(dLat / 2) * sin(dLat / 2)
            + sin(dLon / 2) * sin(dLon / 2) * cos(lat1) * cos(lat2)
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return earthRadiusKm * c
    }

    public static func distanceKm(from source: String, to target: String) -> Double? {
        guard let c1 = coordinates(for: source), let c2 = coordinates(for: target) else {
            return nil
        }
        return distanceKm(from: c1, to: c2)
    }
}
