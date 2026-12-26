import MarqueeCore
import Observation

/// What a person's page shows, kept while the pages it opened are on top of it. The Core's `PersonPage`
/// finds everything out; this holds its latest answer for the views.
@MainActor @Observable
final class PersonModel {
    private(set) var state: PersonPageState
    private(set) var photos = PersonPhotosState()
    private(set) var items: [PlexMetadata] = []
    private(set) var others: [SeerrTitle] = []

    let subject: PersonSubject
    @ObservationIgnored private var page: PersonPage?
    @ObservationIgnored private var finished = false

    init(_ subject: PersonSubject) {
        self.subject = subject
        state = PersonPageState(name: subject.name, portrait: subject.portrait, tmdbID: subject.tmdbID)
    }

    /// Fills the page. Coming back to a page that finished loading asks nothing again.
    func run(library: PlexLibrary?, seerr: SeerrClient?, mray: MRayCenter, transport: any PlexTransport) async {
        guard !finished, library != nil else { return }
        let page = PersonPage(
            subject, library: library, seerr: seerr, mray: { await mray.settings }, transport: transport
        )
        self.page = page
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in page.pages { await self.adopt(page) } }
            group.addTask { for await photos in page.galleries { await self.show(photos) } }
            group.addTask {
                await page.run()
                await self.finish(page)
            }
            // The two streams never end by themselves.
            for await _ in group where finished { group.cancelAll() }
        }
    }

    /// Asks everything again, keeping what is on screen until the answers land.
    func reload() async {
        guard let page else { return }
        await page.reload()
        await adopt(page)
        show(await page.photos)
    }

    /// While the photos are open their order stays as it is; photos found meanwhile join on closing.
    func setGalleryOpen(_ open: Bool) async {
        guard let page else { return }
        await page.setGalleryOpen(open)
        if !open { show(await page.photos) }
    }

    private func finish(_ page: PersonPage) async {
        await adopt(page)
        show(await page.photos)
        guard !Task.isCancelled else { return }
        finished = true
    }

    private func show(_ photos: PersonPhotosState) {
        if photos != self.photos { self.photos = photos }
    }

    private func adopt(_ page: PersonPage) async {
        let state = await page.state
        let items = await page.libraryItems
        let others = await page.otherTitles
        // A page asked again after an interruption starts from nothing: the last answer stays until the new one.
        guard !Task.isCancelled, !(state.isLoading && state.library.isEmpty && !self.items.isEmpty) else { return }
        if state != self.state { self.state = state }
        if items != self.items { self.items = items }
        if others != self.others { self.others = others }
    }
}
