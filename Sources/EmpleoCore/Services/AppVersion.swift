import Foundation

public enum AppVersion {
    public static let current = "0.1.0"
    public static let githubOwner = "laralbir"
    public static let githubRepo = "busqueda-empleo"
}

public struct SemVer: Sendable, Equatable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public var description: String {
        if let prerelease, !prerelease.isEmpty {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public init?(string: String) {
        var raw = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("v") || raw.hasPrefix("V") {
            raw.removeFirst()
        }
        let parts = raw.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreParts = parts[0].split(separator: ".")
        guard coreParts.count == 3,
              let maj = Int(coreParts[0]),
              let min = Int(coreParts[1]),
              let pat = Int(coreParts[2]) else {
            return nil
        }
        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = parts.count > 1 ? String(parts[1]) : nil
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (.none, .none): return false
        case (.some, .none): return true
        case (.none, .some): return false
        case (.some(let l), .some(let r)): return l < r
        }
    }
}
