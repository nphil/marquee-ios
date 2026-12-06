import Foundation

/// An address with the user name and password the service wants as HTTP Basic. NZBGet and Yattee are
/// connected this way. Both fields may stay empty for a service that has no login.
public struct BasicLogin: Sendable, Hashable, Codable {
    static let maxCredential = 128

    public var address: URL
    public var username: String
    public var password: String

    public init(address: URL, username: String = "", password: String = "") {
        self.address = address
        self.username = username
        self.password = password
    }

    public enum Problem: Error, Sendable, Equatable {
        case scheme
        case host
        /// Plain http:// to a host outside the home network.
        case plaintext
        /// A name with a colon or a control character, or one that is too long.
        case username
        case password
    }

    /// Checks what was typed into the settings page. The address follows Bazarr's rules and keeps any base path.
    public static func parse(address text: String, username: String = "", password: String = "") -> Result<BasicLogin, Problem> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed), let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return .failure(.scheme) }
        guard let host = components.host, !host.isEmpty, !host.contains(" "), components.user == nil,
              components.query == nil, components.fragment == nil, let url = components.url else { return .failure(.host) }
        if scheme == "http", !HomeNetwork.contains(host) { return .failure(.plaintext) }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= maxCredential, !name.contains(where: { $0.isNewline || $0 == ":" || $0.unicodeScalars.contains { $0.properties.generalCategory == .control } })
        else { return .failure(.username) }
        guard password.count <= maxCredential,
              !password.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { return .failure(.password) }
        return .success(BasicLogin(address: url, username: name, password: password))
    }

    /// The `Authorization` header value, or nil when no name and no password are set.
    public var authorization: String? {
        guard !username.isEmpty || !password.isEmpty else { return nil }
        return "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }
}
