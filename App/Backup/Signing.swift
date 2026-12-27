import Foundation

/// How this copy of the app was signed. iOS grants lasting access to a file outside the app to the App ID of the
/// provisioning profile. A signer such as Feather can keep the bundle identifier while its certificate's profile names
/// another App ID: the app runs, one-time copies through Files work, but a folder pick never returns and a bookmark
/// to a picked file does not resolve (0.1.93, 0.1.134).
enum Signing {
    enum Match: String {
        case yes, no
        /// The profile takes any identifier.
        case wildcard
        /// No profile in the app: TestFlight, the App Store and the simulator.
        case store
    }

    static let match: Match = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url), let id = Bundle.main.bundleIdentifier,
              let allowed = appID(in: data)
        else { return .store }
        if allowed.hasSuffix("*") { return id.hasPrefix(allowed.dropLast()) ? .wildcard : .no }
        return allowed == id ? .yes : .no
    }()

    /// The App ID without its team prefix. The profile is a signed envelope around a plain property list.
    private static func appID(in profile: Data) -> String? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let full = entitlements["application-identifier"] as? String,
              let dot = full.firstIndex(of: ".")
        else { return nil }
        return String(full[full.index(after: dot)...])
    }
}
