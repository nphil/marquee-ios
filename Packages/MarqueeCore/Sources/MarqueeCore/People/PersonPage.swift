import Foundation

/// Everything a person page shows apart from the photos.
public struct PersonPageState: Sendable, Hashable, Codable {
    public var name: String
    /// A Plex artwork path or an HTTPS picture.
    public var portrait: String?
    /// Nil when the person could not be told apart for certain; the page then has no facts and no biography.
    public var tmdbID: Int?
    /// Role, age or years lived, and birthplace.
    public var facts: [String]
    /// Paragraphs; `PersonWording.biographySource` goes under them.
    public var biography: [String]
    /// Titles in the libraries, newest first.
    public var library: [PersonTitle]
    /// Titles from the person's credits that the libraries' list does not hold.
    public var others: [PersonTitle]
    public var isLoading: Bool
    /// The server did not answer for the library titles.
    public var libraryFailed: Bool

    public init(
        name: String, portrait: String? = nil, tmdbID: Int? = nil, facts: [String] = [], biography: [String] = [],
        library: [PersonTitle] = [], others: [PersonTitle] = [], isLoading: Bool = true, libraryFailed: Bool = false
    ) {
        self.name = name
        self.portrait = portrait
        self.tmdbID = tmdbID
        self.facts = facts
        self.biography = biography
        self.library = library
        self.others = others
        self.isLoading = isLoading
        self.libraryFailed = libraryFailed
    }
}

/// One person page: the app makes one when the page opens, runs it for as long as the page is open and draws
/// the two states it publishes. Cancelling `run()` stops everything, the photo polling included.
public actor PersonPage {
    /// Each new page state and photo state, for one consumer each. Only the latest unread one is kept.
    public nonisolated let pages: AsyncStream<PersonPageState>
    public nonisolated let galleries: AsyncStream<PersonPhotosState>
    public private(set) var state: PersonPageState
    public private(set) var photos: PersonPhotosState
    /// The items behind `state.library`, in the same order, for the app's poster cells and menus.
    public private(set) var libraryItems: [PlexMetadata] = []
    /// The titles behind `state.others`, in the same order.
    public private(set) var otherTitles: [SeerrTitle] = []

    /// While a photo service builds, it is asked again this often, for this long after the page first asked.
    static let photoPollMs = 10_000
    static let photoPatienceMs = 600_000

    private let subject: PersonSubject
    private let library: PlexLibrary?
    private let seerr: SeerrClient?
    private let mray: @Sendable () async -> MRaySettings
    private let transport: any PlexTransport
    private let clock: MRayClock
    private let today: @Sendable () -> Date
    private let pageContinuation: AsyncStream<PersonPageState>.Continuation
    private let galleryContinuation: AsyncStream<PersonPhotosState>.Continuation
    private var owned: [IdentifiedItem] = []
    private var found: [MRayPhotoReply.Photo] = []
    private var galleryOpen = false

    /// `seerr` is nil when Seerr is not set up. `mray` is read before every photo request, so nothing is sent
    /// while M-Ray is off; `transport` carries those requests.
    public init(
        _ subject: PersonSubject, library: PlexLibrary?, seerr: SeerrClient?,
        mray: @escaping @Sendable () async -> MRaySettings, transport: any PlexTransport = URLSessionTransport(),
        clock: MRayClock = .steady(), today: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.subject = subject
        self.library = library
        self.seerr = seerr
        self.mray = mray
        self.transport = transport
        self.clock = clock
        self.today = today
        state = PersonPageState(name: subject.name, portrait: subject.portrait, tmdbID: subject.tmdbID)
        photos = PersonPhotosState(photos: PersonPhotos.gallery([], portrait: subject.portrait))
        (pages, pageContinuation) = AsyncStream.makeStream(of: PersonPageState.self, bufferingPolicy: .bufferingNewest(1))
        (galleries, galleryContinuation) = AsyncStream.makeStream(of: PersonPhotosState.self, bufferingPolicy: .bufferingNewest(1))
        pageContinuation.yield(state)
        galleryContinuation.yield(photos)
    }

    /// Loads the page and its photos. Returns once both are complete, or the photo service was given up on.
    public func run() async {
        await load(withPhotos: true)
    }

    /// Loads the titles and facts again, after a pull to refresh or a change in the library.
    public func reload() async {
        await load(withPhotos: false)
    }

    /// While the photos are open they keep their order; a newer list shows once they are closed.
    public func setGalleryOpen(_ open: Bool) {
        galleryOpen = open
        compose()
    }

    // MARK: Page

    private func load(withPhotos: Bool) async {
        state.libraryFailed = false
        // A person the Plex cast already names needs no lookup, so their titles never wait for Seerr.
        async let named: Void = showOwned(subject.plexPersonID.map { [$0] } ?? [], among: nil)
        let tmdbID = await identify()
        state.tmdbID = tmdbID
        publish()
        async let gallery: Void = loadPhotos(withPhotos, of: tmdbID)
        let (department, credits) = await describe(tmdbID)
        await named
        if subject.plexPersonID == nil { await showOwned(await lookUp(), among: credits) }
        if let credits {
            otherTitles = PersonTitles.others(credits, department: department, owned: owned)
            state.others = otherTitles.map { PersonTitle($0) }
        }
        state.isLoading = false
        publish()
        await gallery
    }

    /// The id already known, else the one the person's cast entry has in the credits of the title that listed
    /// them. Never a search by name.
    private func identify() async -> Int? {
        if let id = state.tmdbID, id > 0 { return id }
        guard let seerr, let library, let title = subject.plexTitle else { return nil }
        do {
            let ids = try await library.externalIDs(title.ratingKey)
            guard let tmdbID = ids.first(where: { $0.hasPrefix("tmdb://") }).flatMap({ Int($0.dropFirst(7)) }) else { return nil }
            let cast = try await seerr.cast(title.kind, tmdbID: tmdbID)
            return PersonSubject.match(subject.name, character: subject.character, in: cast)
        } catch {
            note("person.identify.failed", error)
            return nil
        }
    }

    /// Facts and biography, published as they arrive, and the credits.
    private func describe(_ tmdbID: Int?) async -> (String?, SeerrPersonCredits?) {
        guard let seerr, let tmdbID else { return (nil, nil) }
        async let credits = seerr.credits(ofPerson: tmdbID)
        var department: String?
        do {
            let person = try await seerr.person(tmdbID)
            department = person.department
            state.facts = PersonFacts.facts(person, today: today())
            state.biography = PersonFacts.paragraphs(person.biography)
            // A TMDB portrait is this picture already; Plex's gives way to the one the photos can match.
            if !(state.portrait ?? "").hasPrefix("https://image.tmdb.org/"), let portrait = TMDBImage.profile(person.profilePath) {
                state.portrait = portrait
                compose()
            }
            publish()
        } catch {
            note("person.facts.failed", error)
        }
        do {
            return (department, try await credits)
        } catch {
            note("person.credits.failed", error)
            return (department, nil)
        }
    }

    private func lookUp() async -> [String] {
        guard let library else { return [] }
        do {
            return try await library.personIDs(named: subject.name)
        } catch {
            note("person.lookup.failed", error)
            state.libraryFailed = state.library.isEmpty
            return []
        }
    }

    /// The titles of one of `ids`. With the person's credits, only an id whose titles share one with them is taken,
    /// the one sharing the most, so a namesake's titles are never shown; without them, the first.
    private func showOwned(_ ids: [String], among credits: SeerrPersonCredits?) async {
        guard let library, !ids.isEmpty else { return }
        do {
            var best: [IdentifiedItem] = []
            if subject.plexPersonID == nil, let credits {
                var shared = 0
                for id in ids {
                    let items = try await library.identifiedTitles(ofPerson: id)
                    let index = PersonTitles.Owned(items)
                    let count = Set(credits.all.map(\.title).filter(index.holds).map(\.id)).count
                    if count > shared { (best, shared) = (items, count) }
                }
            } else {
                best = try await library.identifiedTitles(ofPerson: ids[0])
            }
            owned = PersonTitles.ownedOrder(best)
            libraryItems = owned.map(\.item)
            state.library = libraryItems.map { PersonTitle($0) }
            publish()
        } catch {
            note("person.library.failed", error)
            state.libraryFailed = state.library.isEmpty
        }
    }

    // MARK: Photos

    private func loadPhotos(_ wanted: Bool, of tmdbID: Int?) async {
        guard wanted, let query = tmdbID.map(MRayPhotoQuery.tmdb)
            ?? subject.born.map({ MRayPhotoQuery.named(subject.name, born: $0) }) else { return }
        let started = clock.now()
        var answered = false
        defer { setBuilding(false) }
        while !Task.isCancelled {
            guard let config = await mray().activeConfig else { return }
            let asking = clock.now()
            do {
                let reply = try await MRayClient(config: config, transport: transport).photos(query)
                // The first answer shows at once, and only the complete list replaces it.
                if !answered || !reply.isBuilding {
                    found = reply.photos
                    compose()
                }
                answered = true
                guard reply.isBuilding else { return }
                setBuilding(true)
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                note("person.photos.failed", error)
                // Without a first answer there is nothing to wait for.
                if !answered || error as? MRayError == .refusedToken { return }
            }
            let next = asking + Self.photoPollMs
            guard next <= started + Self.photoPatienceMs else { return }
            do { try await clock.sleep(next) } catch { return }
        }
    }

    private func setBuilding(_ building: Bool) {
        guard photos.isBuilding != building else { return }
        photos.isBuilding = building
        galleryContinuation.yield(photos)
    }

    private func compose() {
        guard !galleryOpen else { return }
        let gallery = PersonPhotos.gallery(found, portrait: state.portrait)
        guard gallery != photos.photos else { return }
        photos.photos = gallery
        galleryContinuation.yield(photos)
    }

    private func publish() {
        pageContinuation.yield(state)
    }

    private func note(_ event: String, _ error: any Error) {
        guard !(error is CancellationError), !Task.isCancelled else { return }
        DiagHub.emit(.integration, event, ["error": error], level: .notice)
    }
}
