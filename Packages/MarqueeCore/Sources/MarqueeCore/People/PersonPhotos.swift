import Foundation

/// One photo of a person, ready to draw: its pictures and the words under it.
public struct PersonPhoto: Sendable, Hashable, Codable, Identifiable {
    /// The photo service's id, or `portrait` for the page's portrait when the service does not list it.
    public var id: String
    /// HTTPS addresses as the service gives them. The `portrait` entry holds the page's portrait, which may be a
    /// Plex artwork path.
    public var thumb: String
    public var large: String
    /// Pixels of the picture.
    public var width: Double?
    public var height: Double?
    /// The person's face in fractions of the picture, origin top left, for tight crops.
    public var face: MRayRect?
    /// The event, set in bold.
    public var event: String?
    /// "April 20, 2020", or "Added April 20, 2020" for the day TMDB got the picture.
    public var date: String?
    /// "Photo: name · Wikimedia Commons · licence".
    public var credit: String?
    /// The photo's own page, opened from the credit.
    public var page: String?
    /// The year under the thumbnail strip: on the first of each run of photos taken in one year.
    public var year: String?

    public init(
        id: String, thumb: String, large: String, width: Double? = nil, height: Double? = nil, face: MRayRect? = nil,
        event: String? = nil, date: String? = nil, credit: String? = nil, page: String? = nil, year: String? = nil
    ) {
        self.id = id
        self.thumb = thumb
        self.large = large
        self.width = width
        self.height = height
        self.face = face
        self.event = event
        self.date = date
        self.credit = credit
        self.page = page
        self.year = year
    }
}

/// A person's photos, the portrait first. One or none means there is nothing more to show.
public struct PersonPhotosState: Sendable, Hashable, Codable {
    public var photos: [PersonPhoto]
    /// The service is still finding more.
    public var isBuilding: Bool

    public init(photos: [PersonPhoto] = [], isBuilding: Bool = false) {
        self.photos = photos
        self.isBuilding = isBuilding
    }
}

/// Whom the photo service is asked about.
enum MRayPhotoQuery: Sendable, Hashable {
    case tmdb(Int)
    case named(String, born: String)

    var items: [URLQueryItem] {
        switch self {
        case .tmdb(let id): [URLQueryItem(name: "person", value: String(id))]
        case .named(let name, let born): [URLQueryItem(name: "name", value: name), URLQueryItem(name: "born", value: born)]
        }
    }
}

/// `GET /v1/photos`.
struct MRayPhotoReply: Sendable, Decodable {
    struct Photo: Sendable, Decodable {
        var id = ""
        var source = ""
        var date = ""
        /// `taken` or `added`.
        var dated = ""
        var caption = ""
        var credit = ""
        var license = ""
        var width: Double?
        var height: Double?
        var face: [Double] = []
        var thumb = ""
        var url = ""

        enum CodingKeys: String, CodingKey { case id, source, date, dated, caption, credit, license, face, thumb, url, width = "w", height = "h" }

        init(from decoder: any Decoder) throws {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            let text = { (key: CodingKeys) in (c.string(key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            id = text(.id)
            source = text(.source)
            date = text(.date)
            dated = text(.dated)
            caption = text(.caption)
            credit = text(.credit)
            license = text(.license)
            width = c.double(.width)
            height = c.double(.height)
            face = (try? c.decodeIfPresent([Double].self, forKey: .face)) ?? []
            thumb = text(.thumb)
            url = text(.url)
        }
    }

    var isBuilding: Bool
    var photos: [Photo]

    private enum CodingKeys: CodingKey { case status, photos }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let status = c.string(.status)
        guard status == "ready" || status == "building" else { throw MRayError.notMRay }
        isBuilding = status == "building"
        photos = c.list(.photos)
    }

    static func decode(_ body: Data) throws -> MRayPhotoReply {
        guard body.count <= MRayScene.maxBytes, let reply = try? JSONDecoder().decode(Self.self, from: body) else {
            throw MRayError.notMRay
        }
        return reply
    }
}

enum PersonPhotos {
    /// The photos in the order they are shown: the portrait first and not repeated, then those taken, newest
    /// first, then those only dated by when TMDB got them, then the undated.
    static func gallery(_ found: [MRayPhotoReply.Photo], portrait: String?) -> [PersonPhoto] {
        var seen: Set<String> = []
        let usable = found.filter { isUsable($0) && seen.insert($0.id).inserted }
        var ordered = usable.enumerated().sorted { a, b in
            let (rankA, rankB) = (rank(a.element), rank(b.element))
            if rankA != rankB { return rankA < rankB }
            if a.element.date != b.element.date { return a.element.date > b.element.date }
            return a.offset < b.offset
        }.map(\.element)

        var first: PersonPhoto?
        if let portrait, !portrait.isEmpty {
            if let file = tmdbFile(portrait), let index = ordered.firstIndex(where: { tmdbFile($0.url) == file }) {
                first = photo(ordered.remove(at: index))
            } else {
                let thumb = tmdbFile(portrait).map { "https://image.tmdb.org/t/p/w185/\($0)" } ?? portrait
                first = PersonPhoto(id: "portrait", thumb: thumb, large: portrait)
            }
        }

        var photos = (first.map { [$0] } ?? []) + ordered.map(photo)
        // Years are set only on the photos that were taken; a run of one year names it once.
        var run: String?
        for index in photos.indices {
            let year = photos[index].year
            if year == run { photos[index].year = nil }
            run = year
        }
        return photos
    }

    private static func rank(_ photo: MRayPhotoReply.Photo) -> Int {
        if PersonDate(photo.date) == nil { return 2 }
        return switch photo.dated {
        case "taken": 0
        case "added": 1
        default: 2
        }
    }

    /// With pictures the app may load, and, for a Commons photo, either a name to credit or a licence that needs
    /// none.
    private static func isUsable(_ photo: MRayPhotoReply.Photo) -> Bool {
        guard !photo.id.isEmpty, isAllowed(photo.thumb), isAllowed(photo.url) else { return false }
        guard photo.source == "commons", photo.credit.isEmpty else { return true }
        let license = photo.license.lowercased()
        return license.contains("public domain") || ["cc0", "cc-zero", "cc-pd", "pd"].contains { license.hasPrefix($0) }
    }

    /// TMDB's image server, or a resized copy on Wikimedia's: never an original there.
    static func isAllowed(_ address: String) -> Bool {
        guard let parts = URLComponents(string: address), parts.scheme == "https", parts.user == nil, parts.port == nil else {
            return false
        }
        return switch parts.host?.lowercased() {
        case "image.tmdb.org": true
        case "upload.wikimedia.org", "thumb.wikimedia.org": parts.path.contains("/thumb/")
        default: false
        }
    }

    /// The picture's file name at TMDB, the same at every size.
    private static func tmdbFile(_ address: String) -> String? {
        guard let parts = URLComponents(string: address), parts.host == "image.tmdb.org" else { return nil }
        return parts.path.split(separator: "/").last.map(String.init)
    }

    /// `year` is the year the photo was taken; `gallery` then keeps one per run.
    private static func photo(_ found: MRayPhotoReply.Photo) -> PersonPhoto {
        let date = PersonDate(found.date)
        let words: String? = switch found.dated {
        case "taken": date?.words
        case "added": date.map { "Added \($0.words)" }
        default: nil
        }
        let isCommons = found.source == "commons"
        let credit = [
            found.credit.isEmpty ? nil : "Photo: \(found.credit)",
            isCommons ? "Wikimedia Commons" : nil,
            found.license.isEmpty ? nil : found.license,
        ].compactMap { $0 }.joined(separator: " · ")
        let pageID = isCommons && found.id.hasPrefix("c:") ? Int(found.id.dropFirst(2)) : nil
        let face = found.face.count == 4
            ? MRayRect(x: found.face[0], y: found.face[1], width: found.face[2], height: found.face[3]) : nil
        return PersonPhoto(
            id: found.id, thumb: found.thumb, large: found.url, width: found.width, height: found.height, face: face,
            event: found.caption.isEmpty ? nil : found.caption, date: words, credit: credit.isEmpty ? nil : credit,
            page: pageID.map { "https://commons.wikimedia.org/?curid=\($0)" },
            year: found.dated == "taken" ? date.map { String($0.year) } : nil
        )
    }
}
