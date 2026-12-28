import Foundation

/// Where the M-Ray server answers and its access token. Deliberately not `Codable`, so the token cannot ride along
/// in state, caches or logs; the app keeps the address in preferences and the token in its secret store.
public struct MRayConfig: Sendable, Hashable, CustomStringConvertible, CustomReflectable {
    public var address: URL
    public var token: String

    public init(address: URL, token: String) {
        self.address = address
        self.token = token
    }

    /// Checks what was typed into the settings page. The address keeps any base path, without a trailing slash; the
    /// token is up to 256 printable ASCII characters with no spaces.
    public static func parse(address text: String, token: String) -> Result<MRayConfig, Problem> {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let components = URLComponents(string: trimmed), let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return .failure(.scheme) }
        guard let host = components.host, !host.isEmpty, !host.contains(" "), components.user == nil,
              components.query == nil, components.fragment == nil, let url = components.url else { return .failure(.host) }
        if scheme == "http", !HomeNetwork.contains(host) { return .failure(.plaintext) }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...256).contains(token.utf8.count), token.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else {
            return .failure(.token)
        }
        return .success(MRayConfig(address: url, token: token))
    }

    public enum Problem: Error, Sendable, Equatable {
        /// Neither https:// nor http://.
        case scheme
        case host
        /// Plain http:// to a host outside the home network.
        case plaintext
        case token
    }

    public var description: String { "MRayConfig(\(address.absoluteString))" }
    public var customMirror: Mirror { Mirror(self, children: ["address": address]) }
}

/// The integration as the app stores it. Off by default, and while off nothing is sent.
public struct MRaySettings: Sendable, Hashable {
    public var isOn: Bool
    /// Kept while off, so switching on again needs no retyping.
    public var config: MRayConfig?

    public init(isOn: Bool = false, config: MRayConfig? = nil) {
        self.isOn = isOn
        self.config = config
    }

    /// The server to talk to, or nil when M-Ray sends nothing.
    public var activeConfig: MRayConfig? { isOn ? config : nil }
}

public enum MRayError: Error, Sendable, Equatable, CustomStringConvertible {
    /// No answer, including a timeout.
    case unreachable
    /// 401 or 403.
    case refusedToken
    /// Any other status outside 2xx.
    case failed(status: Int)
    /// The address answered, but not like M-Ray.
    case notMRay

    /// The settings page's status line.
    public var message: String {
        switch self {
        case .unreachable, .failed: "Can't reach the server."
        case .refusedToken: "The server refused the token."
        case .notMRay: "That address is not an M-Ray server."
        }
    }

    public var description: String {
        switch self {
        case .unreachable: "unreachable"
        case .refusedToken: "refusedToken"
        case .failed(let status): "failed \(status)"
        case .notMRay: "notMRay"
        }
    }
}

/// The settings page's fixed wording, the same on every platform.
public enum MRayWording {
    public static let name = "M-Ray"
    public static let row = "Who is on screen, when paused."
    public static let checking = "Checking…"
    public static let connected = "Connected"
    /// The switch is on without a server: nothing is asked yet.
    public static let needsServer = "Add the server’s address and token to finish."
    public static let offNote =
        "With M-Ray off, the pause screen is unchanged. Recognition stops at the monthly limit and the NAS carries on alone."
    public static let finding = "Finding who’s on screen…"
}
