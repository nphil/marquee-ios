import Foundation

/// A rectangle with its origin at the top left, in whatever units its owner says.
public struct MRayRect: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public struct MRaySize: Sendable, Hashable, Codable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// The title being watched, as M-Ray knows it: the Plex rating key of a movie or an episode.
public struct MRayTitle: Sendable, Hashable, Codable {
    public let ratingKey: String

    /// Nil when nothing is left after dropping everything but ASCII letters and digits.
    public init?(ratingKey: String) {
        let key = ratingKey.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard !key.isEmpty else { return nil }
        self.ratingKey = key
    }

    /// Nil for anything but a movie or an episode: trailers, previews and Live TV get no M-Ray.
    public init?(_ item: PlexMetadata) {
        guard item.type == .movie || item.type == .episode else { return nil }
        self.init(ratingKey: item.ratingKey)
    }
}

/// The first video keyframe of a conversion that copies the video (a remux): its time as the playhead labels it
/// and its size in bytes. M-Ray finds that frame in the file and corrects the clock. Direct play sends none.
public struct MRayKeyframe: Sendable, Hashable, Codable {
    public var ms: Int
    public var size: Int

    public init(ms: Int, size: Int) {
        self.ms = ms
        self.size = size
    }
}

/// Where a tap on a person goes.
public enum MRayPersonPage: Sendable, Equatable {
    /// The Discover person page, through Seerr.
    case discover(tmdbID: Int)
    /// The Plex person page (`PlexLibrary.titles(ofPerson:)`).
    case library(personID: String)
}

public struct MRayPerson: Sendable, Hashable, Codable, Identifiable {
    /// `tmdb:<id>` from M-Ray, `plex:<id>` from the title's own cast.
    public var id: String
    public var name: String
    public var character: String?
    /// M-Ray's people carry an https headshot; the title's own cast carries Plex's `thumb`, which may be a
    /// server path and is loaded like any other cast photo.
    public var photo: String
    public var tmdbID: Int?
    public var plexPersonID: String?
    /// The subtitles name this character around the paused moment.
    public var mentioned: Bool
    /// A voice role (cartoons).
    public var voice: Bool

    public init(
        id: String, name: String, character: String? = nil, photo: String, tmdbID: Int? = nil,
        plexPersonID: String? = nil, mentioned: Bool = false, voice: Bool = false
    ) {
        self.id = id
        self.name = name
        self.character = character
        self.photo = photo
        self.tmdbID = tmdbID
        self.plexPersonID = plexPersonID
        self.mentioned = mentioned
        self.voice = voice
    }

    public var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }

    /// Nil when there is nowhere to go.
    public func page(seerrConnected: Bool) -> MRayPersonPage? {
        if seerrConnected, let tmdbID, tmdbID > 0 { return .discover(tmdbID: tmdbID) }
        return plexPersonID.map { .library(personID: $0) }
    }

    /// The fallback cast from the loaded Plex detail, in billing order: actors with a photo and a person key.
    /// An episode without any uses its show's. No extra request is made.
    public static func ownCast(_ item: PlexMetadata, show: PlexMetadata? = nil) -> [MRayPerson] {
        let own = people(item.roles)
        return own.isEmpty ? people(show?.roles ?? []) : own
    }

    private static func people(_ roles: [PlexRole]) -> [MRayPerson] {
        var seen: Set<String> = []
        var people: [MRayPerson] = []
        for role in roles where people.count < MRayScene.maxCast {
            guard let id = role.id, !id.isEmpty, let photo = role.thumb, !photo.isEmpty, !role.name.isEmpty,
                  seen.insert(id).inserted else { continue }
            people.append(MRayPerson(id: "plex:\(id)", name: role.name, character: role.character, photo: photo, plexPersonID: id))
        }
        return people
    }
}

/// A recognised face: who, and where in the film picture (0 to 1, origin top left).
public struct MRayFace: Sendable, Hashable, Codable, Identifiable {
    public var person: MRayPerson
    public var confidence: Double
    public var box: MRayRect
    public var id: String { person.id }

    public init(person: MRayPerson, confidence: Double, box: MRayRect) {
        self.person = person
        self.confidence = confidence
        self.box = box
    }
}

public struct MRayTrivia: Sendable, Hashable, Codable {
    /// On screen this long, a fact counts as read.
    public static let readingTime: Duration = .seconds(3)

    /// The server's number for the fact, to report it as read. Nil from a server that does not number them.
    public var id: Int?
    public var text: String
    /// `wikipedia`, `fandom`, `reddit`, or `mine` for a line the server's owner wrote.
    public var source: String
    public var url: String?
    /// The source to name under the fact. Nil for the owner's own lines and for a source this version does not know.
    public var sourceName: String? {
        switch source {
        case "wikipedia": "Wikipedia"
        case "fandom": "Fandom"
        case "reddit": "Reddit"
        default: nil
        }
    }

    public init(id: Int? = nil, text: String, source: String, url: String? = nil) {
        self.id = id
        self.text = text
        self.source = source
        self.url = url
    }

    /// A title's list, the best next fact first, without those any screen showed in the last 14 days.
    static func decode(_ body: Data) throws -> [MRayTrivia] {
        guard body.count <= MRayScene.maxBytes, let list = try? JSONDecoder().decode(List.self, from: body), list.status != nil else {
            throw MRayError.notMRay
        }
        return Array(list.trivia.filter(\.fresh).compactMap(\.fact).prefix(MRayScene.maxTrivia))
    }

    private struct List: Decodable {
        var status: String?
        var trivia: [MRayScene.Fact]

        enum CodingKeys: String, CodingKey { case status, trivia }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            status = c.string(.status)
            trivia = c.list(.trivia)
        }
    }
}

/// One scene reply, already filtered: no low-confidence or malformed entries, and within the client's caps.
public struct MRayScene: Sendable, Equatable {
    public enum Status: String, Sendable, Equatable {
        case loading, ready
        case noFaces = "no_faces"
        case unavailable
    }

    public var status: Status
    /// Why it is unavailable: `disabled`, `unknown_item`, `no_cast` or `error`.
    public var reason: String?
    /// The film picture in pixels; 1920x1080 when the server does not know.
    public var frame: MRaySize
    public var faces: [MRayFace]
    /// Everyone else, people the subtitles name first, then billing order.
    public var cast: [MRayPerson]
    public var trivia: [MRayTrivia]

    public static let minConfidence = 0.80
    public static let maxFaces = 5
    public static let maxCast = 40
    public static let maxTrivia = 12
    public static let maxBytes = 256 * 1024

    public init(
        status: Status, reason: String? = nil, frame: MRaySize = MRaySize(width: 1920, height: 1080),
        faces: [MRayFace] = [], cast: [MRayPerson] = [], trivia: [MRayTrivia] = []
    ) {
        self.status = status
        self.reason = reason
        self.frame = frame
        self.faces = faces
        self.cast = cast
        self.trivia = trivia
    }

    /// Throws `MRayError.notMRay` for a body that is too large, unreadable or of an unknown status.
    public static func decode(_ body: Data) throws -> MRayScene {
        guard body.count <= maxBytes, let wire = try? JSONDecoder().decode(Wire.self, from: body),
              let status = wire.status.flatMap(Status.init) else { throw MRayError.notMRay }

        var faces: [MRayFace] = []
        var seen: Set<String> = []
        for entry in wire.faces where faces.count < maxFaces {
            guard let confidence = entry.confidence, confidence >= minConfidence, let box = entry.box, inFrame(box),
                  let person = entry.person, seen.insert(person.id).inserted else { continue }
            faces.append(MRayFace(person: person, confidence: confidence, box: box))
        }

        var listed: [(person: MRayPerson, billing: Int, position: Int)] = []
        for (position, entry) in wire.cast.enumerated() {
            guard let person = entry.person, seen.insert(person.id).inserted else { continue }
            listed.append((person, entry.order ?? Int.max, position))
        }
        listed.sort { ($0.person.mentioned ? 0 : 1, $0.billing, $0.position) < ($1.person.mentioned ? 0 : 1, $1.billing, $1.position) }

        var frame = MRaySize(width: 1920, height: 1080)
        if let width = wire.width, let height = wire.height, width > 0, height > 0 { frame = MRaySize(width: width, height: height) }
        return MRayScene(
            status: status, reason: wire.reason, frame: frame, faces: faces,
            cast: listed.prefix(maxCast).map(\.person), trivia: Array(wire.trivia.compactMap(\.fact).prefix(maxTrivia))
        )
    }

    private static func inFrame(_ box: MRayRect) -> Bool {
        box.x >= 0 && box.y >= 0 && box.width > 0 && box.height > 0 && box.maxX <= 1.001 && box.maxY <= 1.001
    }

    private struct Wire: Decodable {
        var status: String?
        var reason: String?
        var width: Double?
        var height: Double?
        var faces: [Entry]
        var cast: [Entry]
        var trivia: [Fact]

        enum CodingKeys: String, CodingKey { case status, reason, frame, faces, cast, trivia }
        enum FrameKeys: String, CodingKey { case width, height }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            status = c.string(.status)
            reason = c.string(.reason)
            let frame = try? c.nestedContainer(keyedBy: FrameKeys.self, forKey: .frame)
            width = frame?.double(.width)
            height = frame?.double(.height)
            faces = c.list(.faces)
            cast = c.list(.cast)
            trivia = c.list(.trivia)
        }
    }

    /// A face or cast entry. Reading never fails, so one bad entry does not drop its neighbours.
    private struct Entry: Decodable {
        var person: MRayPerson?
        var order: Int?
        var confidence: Double?
        var box: MRayRect?

        enum CodingKeys: String, CodingKey {
            case tmdbPersonID = "tmdb_person_id", headshot = "headshot_url"
            case name, character, order, voice, mentioned, confidence, box
        }
        enum BoxKeys: String, CodingKey { case x, y, w, h }

        init(from decoder: any Decoder) {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            order = c.int(.order)
            confidence = c.double(.confidence)
            if let b = try? c.nestedContainer(keyedBy: BoxKeys.self, forKey: .box),
               let x = b.double(.x), let y = b.double(.y), let w = b.double(.w), let h = b.double(.h) {
                box = MRayRect(x: x, y: y, width: w, height: h)
            }
            guard let id = c.int(.tmdbPersonID), id > 0, let name = c.string(.name), !name.isEmpty,
                  let photo = c.string(.headshot), URL(string: photo)?.scheme == "https" else { return }
            person = MRayPerson(
                id: "tmdb:\(id)", name: name, character: c.string(.character).flatMap { $0.isEmpty ? nil : $0 },
                photo: photo, tmdbID: id, mentioned: c.bool(.mentioned) ?? false, voice: c.bool(.voice) ?? false
            )
        }
    }

    /// A line of trivia, in a scene or in a title's list; nil when it cannot be shown.
    fileprivate struct Fact: Decodable {
        var fact: MRayTrivia?
        /// No screen showed it in the last 14 days. A scene does not say.
        var fresh = true

        enum CodingKeys: String, CodingKey { case id, text, source, url, fresh }

        init(from decoder: any Decoder) {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            fresh = c.bool(.fresh) ?? true
            guard let text = c.string(.text), !text.isEmpty, let source = c.string(.source) else { return }
            fact = MRayTrivia(id: c.int(.id), text: text, source: source, url: c.string(.url))
        }
    }
}

/// The server's state, for the settings page.
public struct MRayStatus: Sendable, Equatable, Codable {
    public struct Amazon: Sendable, Equatable, Codable {
        public var configured: Bool
        public var enabled: Bool
        public var used: Int
        public var limit: Int
        /// The monthly limit or the spend cap is reached.
        public var stopped: Bool

        public var label: String {
            if !configured { "Not set up" } else if stopped { "At the limit" } else if enabled { "On" } else { "Off" }
        }

        public var usageLine: String { "Used this month \(used) of \(limit) frames" }
    }

    public var enabled: Bool
    public var version: String?
    public var amazon: Amazon?

    /// Throws `MRayError.notMRay` for anything that is not M-Ray's status object.
    static func decode(_ body: Data) throws -> MRayStatus {
        guard body.count <= MRayScene.maxBytes, let status = try? JSONDecoder().decode(Wire.self, from: body).status else {
            throw MRayError.notMRay
        }
        return status
    }

    private struct Wire: Decodable {
        var status: MRayStatus

        enum CodingKeys: String, CodingKey { case ok, version, enabled, amazon }
        enum AmazonKeys: String, CodingKey { case configured, enabled, used, limit, stopped }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard c.bool(.ok) != nil, let enabled = c.bool(.enabled) else { throw MRayError.notMRay }
            var amazon: Amazon?
            if let a = try? c.nestedContainer(keyedBy: AmazonKeys.self, forKey: .amazon) {
                amazon = Amazon(
                    configured: a.bool(.configured) ?? false, enabled: a.bool(.enabled) ?? false,
                    used: a.int(.used) ?? 0, limit: a.int(.limit) ?? 0, stopped: a.bool(.stopped) ?? false
                )
            }
            status = MRayStatus(enabled: enabled, version: c.string(.version), amazon: amazon)
        }
    }
}
