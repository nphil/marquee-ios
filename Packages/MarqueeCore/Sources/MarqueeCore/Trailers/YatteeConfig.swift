import Foundation

/// The viewer's Yattee server, which finds and relays YouTube videos, and the login for it. Deliberately not
/// `Codable`, so the password cannot ride along in state, caches or logs; the app keeps the address and the user name
/// in preferences and the password in its secret store.
public struct YatteeConfig: Sendable, Hashable, CustomStringConvertible, CustomReflectable {
    public var address: URL
    public var username: String
    public var password: String

    public init(address: URL, username: String, password: String) {
        self.address = address
        self.username = username
        self.password = password
    }

    /// Checks what was typed into the settings page. The address keeps any base path, without a trailing slash.
    public static func parse(address text: String, username: String, password: String) -> Result<YatteeConfig, Problem> {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let components = URLComponents(string: trimmed), let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return .failure(.scheme) }
        guard let host = components.host, !host.isEmpty, !host.contains(" "), components.user == nil,
              components.query == nil, components.fragment == nil, let url = components.url else { return .failure(.host) }
        if scheme == "http", !HomeNetwork.contains(host) { return .failure(.plaintext) }
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        // The login goes out as "name:password", so a name cannot hold a colon.
        guard (1...256).contains(username.utf8.count), !username.contains(":") else { return .failure(.username) }
        let password = password.trimmingCharacters(in: .newlines)
        guard (1...256).contains(password.utf8.count) else { return .failure(.password) }
        return .success(YatteeConfig(address: url, username: username, password: password))
    }

    public enum Problem: Error, Sendable, Equatable {
        /// Neither https:// nor http://.
        case scheme
        case host
        /// Plain http:// to a host outside the home network.
        case plaintext
        case username
        case password

        /// The settings page's line under the fields.
        public var message: String {
            switch self {
            case .scheme: "The address must start with https:// or http://."
            case .host: "That is not a valid address."
            case .plaintext: "Plain http:// is only for addresses on your home network. Use https:// for any other."
            case .username: "That is not a valid user name."
            case .password: "That is not a valid password."
            }
        }
    }

    public var description: String { "YatteeConfig(\(address.absoluteString))" }
    public var customMirror: Mirror { Mirror(self, children: ["address": address]) }
}

/// YouTube trailers as the app stores them. Off by default, and while off nothing is sent.
public struct YatteeSettings: Sendable, Hashable {
    public var isOn: Bool
    /// Kept while off, so switching on again needs no retyping.
    public var config: YatteeConfig?

    public init(isOn: Bool = false, config: YatteeConfig? = nil) {
        self.isOn = isOn
        self.config = config
    }

    /// The server to ask, or nil when nothing is sent.
    public var activeConfig: YatteeConfig? { isOn ? config : nil }
}

public enum YatteeError: Error, Sendable, Equatable, CustomStringConvertible {
    /// No answer, including a timeout.
    case unreachable
    /// 401 or 403.
    case refusedLogin
    /// Any other status outside 2xx.
    case failed(status: Int)
    /// The address answered, but not like Yattee.
    case notYattee

    /// The settings page's status line.
    public var message: String {
        switch self {
        case .unreachable, .failed: "Can't reach the server."
        case .refusedLogin: "The server refused the login."
        case .notYattee: "That address is not a Yattee server."
        }
    }

    public var description: String {
        switch self {
        case .unreachable: "unreachable"
        case .refusedLogin: "refusedLogin"
        case .failed(let status): "failed \(status)"
        case .notYattee: "notYattee"
        }
    }
}

/// The settings page's fixed wording, the same on every platform.
public enum YatteeWording {
    public static let name = "YouTube Trailers"
    public static let row = "For titles Plex has no trailer for."
    public static let checking = "Checking…"
    public static let connected = "Connected"
    public static let note =
        "Trailers come from YouTube through your own Yattee server. While this is off, the server is never contacted."
}
