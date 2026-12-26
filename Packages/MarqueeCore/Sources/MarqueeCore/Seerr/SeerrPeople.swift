import Foundation

/// A person as Seerr describes them, from TMDB's record.
public struct SeerrPerson: Sendable, Hashable, Decodable {
    public var name: String
    /// TMDB's department the person is known for, such as `Acting` or `Directing`.
    public var department: String?
    /// `YYYY-MM-DD`.
    public var birthday: String?
    public var deathday: String?
    public var birthplace: String?
    public var biography: String?
    /// A TMDB image path such as `/abc.jpg`.
    public var profilePath: String?

    enum CodingKeys: String, CodingKey {
        case name, birthday, deathday, biography, profilePath, department = "knownForDepartment", birthplace = "placeOfBirth"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let name = c.string(.name), !name.isEmpty else { throw SeerrError.notSeerr }
        self.name = name
        let text = { (key: CodingKeys) in c.string(key).flatMap { $0.isEmpty ? nil : $0 } }
        department = text(.department)
        birthday = text(.birthday)
        deathday = text(.deathday)
        birthplace = text(.birthplace)
        biography = text(.biography)
        profilePath = text(.profilePath)
    }
}

/// Someone in the cast of a film or show as Seerr lists it.
public struct SeerrCastMember: Sendable, Hashable, Codable, Identifiable {
    public var tmdbID: Int
    public var name: String
    public var character: String?
    public var profilePath: String?

    public init(tmdbID: Int, name: String, character: String? = nil, profilePath: String? = nil) {
        self.tmdbID = tmdbID
        self.name = name
        self.character = character
        self.profilePath = profilePath
    }

    public var id: Int { tmdbID }
}

/// One credit of a person: a title and their part in it.
struct SeerrPersonCredit: Sendable, Hashable {
    var title: SeerrTitle
    var character: String?
    /// A crew credit's department; nil for a part in the cast.
    var department: String?
}

struct SeerrPersonCredits: Sendable, Hashable, Decodable {
    var cast: [SeerrPersonCredit]
    var crew: [SeerrPersonCredit]

    var all: [SeerrPersonCredit] { cast + crew }

    private enum CodingKeys: CodingKey { case cast, crew }

    private struct Wire: Decodable {
        var credit: SeerrPersonCredit?

        enum CodingKeys: CodingKey { case character, department }

        init(from decoder: any Decoder) throws {
            guard let title = try SeerrClient.TitleWire(from: decoder).title else { return }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            credit = SeerrPersonCredit(title: title, character: c.string(.character), department: c.string(.department))
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.cast) else { throw SeerrError.notSeerr }
        let cast: [Wire] = c.list(.cast)
        let crew: [Wire] = c.list(.crew)
        self.cast = cast.compactMap(\.credit)
        self.crew = crew.compactMap(\.credit)
    }
}

/// A title's answer, read for its cast alone.
private struct TitleCast: Decodable {
    var members: [SeerrCastMember] = []

    private enum CodingKeys: CodingKey { case id, credits }
    private enum CreditKeys: CodingKey { case cast }

    private struct Wire: Decodable {
        var member: SeerrCastMember?

        enum CodingKeys: CodingKey { case id, name, character, profilePath }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = c.int(.id), id > 0, let name = c.string(.name), !name.isEmpty else { return }
            member = SeerrCastMember(
                tmdbID: id, name: name, character: c.string(.character).flatMap { $0.isEmpty ? nil : $0 },
                profilePath: c.string(.profilePath).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.id) else { throw SeerrError.notSeerr }
        guard let credits = try? c.nestedContainer(keyedBy: CreditKeys.self, forKey: .credits) else { return }
        let cast: [Wire] = credits.list(.cast)
        var seen: Set<Int> = []
        members = cast.compactMap(\.member).filter { seen.insert($0.tmdbID).inserted }
    }
}

extension SeerrClient {
    /// The app is English, so people are asked for in English whatever the Seerr account prefers.
    private static let english = [URLQueryItem(name: "language", value: "en")]

    public func person(_ tmdbID: Int) async throws -> SeerrPerson {
        try await get(SeerrPerson.self, "/api/v1/person/\(tmdbID)", query: Self.english)
    }

    /// The cast of a film or show, in billing order, each with the TMDB id a person page needs.
    public func cast(_ kind: SeerrMediaKind, tmdbID: Int) async throws -> [SeerrCastMember] {
        try await get(TitleCast.self, "/api/v1/\(kind.rawValue)/\(tmdbID)", query: Self.english).members
    }

    func credits(ofPerson tmdbID: Int) async throws -> SeerrPersonCredits {
        try await get(SeerrPersonCredits.self, "/api/v1/person/\(tmdbID)/combined_credits", query: Self.english)
    }
}
