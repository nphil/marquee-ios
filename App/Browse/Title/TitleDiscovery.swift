import MarqueeCore
import SwiftUI

/// What Seerr and the services behind it know of one title: its details, how a download of it stands and what
/// this account may still ask for. Nothing is asked while Seerr is off.
@MainActor @Observable
final class TitleDiscovery {
    struct Content: Sendable {
        let clientID: ObjectIdentifier
        let page: TitlePageDetails
        let user: SeerrUser
        let settings: SeerrServerSettings

        var details: SeerrDetails { page.details }
        var media: SeerrMedia? { details.title.media }
    }

    private(set) var content: Content?
    private(set) var error: SeerrError?
    private(set) var isLoading = false
    /// Radarr's, Sonarr's and NZBGet's word on the download, once they have answered.
    private(set) var report: RequestReport?
    private(set) var isSending = false
    /// Why the last press did nothing.
    private(set) var problem: String?
    /// Bumped to read everything again.
    private(set) var attempt = 0
    /// Bumped to ask about the download again now rather than at the next round.
    private(set) var asked = 0
    private var isUnknown = false
    /// A request went out from this page; Seerr can take a moment to show it.
    @ObservationIgnored private var sent = false

    func retry() { attempt += 1 }

    /// Seerr cannot be asked: Plex does not say which title this is.
    func giveUp() { isUnknown = true }

    /// Seerr's word on the title is still to come.
    func isExpected(_ session: AppSession) -> Bool {
        content == nil && session.seerr.client != nil && !isUnknown && (error == nil || isLoading)
    }

    func load(_ kind: SeerrMediaKind, tmdbID: Int, session: AppSession) async {
        guard let client = session.seerr.client else {
            (content, report, error) = (nil, nil, nil)
            return
        }
        let id = ObjectIdentifier(client)
        if content?.clientID != id { (content, report) = (nil, nil) }
        isLoading = true
        defer { isLoading = false }
        do {
            async let page = client.titlePageDetails(kind, tmdbID: tmdbID, scores: session.mdblist.client)
            async let user = client.me()
            async let settings = client.serverSettings()
            let loaded = try await Content(clientID: id, page: page, user: user, settings: settings)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.label) { content = loaded }
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error as? SeerrError ?? .unreachable
        }
    }

    /// Follows the download until the calling task ends. Asks no one about a title nobody requested.
    func follow(_ session: AppSession) async {
        guard let content, sent || content.media?.isAskedFor == true, let monitor = session.requests.monitor else { return }
        let title = content.details.title
        for await reports in monitor.updates(for: [RequestSubject(kind: title.kind, tmdbID: title.tmdbID)]) {
            guard !Task.isCancelled else { return }
            guard let report = reports.first, !(sent && report.status == .notRequested) else { continue }
            if report != self.report { withAnimation(Motion.label) { self.report = report } }
        }
    }

    // MARK: State

    /// How the title's download stands; nil while nothing is under way.
    var underway: RequestStatus? {
        let status = report?.status ?? fromSeerr
        switch status {
        case .notRequested, .declined: return sent ? .requested : nil
        case .partlyAvailable where content?.media?.openRequest(is4K: false) == nil && !sent: return nil
        default: return status
        }
    }

    /// Until the services answer, or when they are not set up.
    private var fromSeerr: RequestStatus {
        switch content?.media?.badge(is4K: false) {
        case .available: .available
        case .partiallyAvailable: .partlyAvailable(have: nil, total: nil)
        case .pending: .awaitingApproval
        case .processing, .approved, .failed: .requested
        case .declined: .declined
        case .blocklisted, nil: .notRequested
        }
    }

    /// The library should have it, wholly or in part.
    var isInLibrary: Bool {
        report?.status == .available || content?.media?.isAvailable == true
    }

    func canDownload(is4K: Bool) -> Bool {
        guard let content else { return false }
        return content.details.canRequest(is4K: is4K, user: content.user, settings: content.settings)
    }

    /// The seasons with what became of each; empty for a film.
    var seasons: [SeerrSeasonChoice] {
        guard let content, content.details.title.kind == .tv else { return [] }
        return content.details.seasonChoices(is4K: false, settings: content.settings)
    }

    /// Seerr takes single seasons; otherwise it always takes all that are missing.
    var choosesSeasons: Bool { content?.settings.partialRequestsEnabled == true }

    // MARK: Actions

    /// Asks for the title; with no seasons named, for every season that is missing.
    func download(seasons: Set<Int> = [], is4K: Bool = false, session: AppSession) {
        guard let content, !isSending else { return }
        let details = content.details
        let missing = Set(details.seasonChoices(is4K: is4K, settings: content.settings).filter(\.isRequestable).map(\.id))
        let order = details.order(seasons: seasons.isEmpty ? missing : seasons, is4K: is4K, settings: content.settings)
        isSending = true
        problem = nil
        Task {
            defer { isSending = false }
            do {
                try await session.seerr.request(order)
                Haptics.success()
                if !is4K { withAnimation(Motion.label) { sent = true } }
            } catch SeerrError.alreadyRequested {
                // What someone else asked for shows once the details are read again.
            } catch {
                Haptics.error()
                problem = SeerrView.text(for: error as? SeerrError ?? .unreachable)
            }
        }
    }

    /// Drops a copy that cannot be finished; Radarr or Sonarr looks for another.
    func lookForAnotherCopy(_ session: AppSession) {
        guard let report, let monitor = session.requests.monitor, !isSending else { return }
        isSending = true
        problem = nil
        Task {
            defer { isSending = false }
            do {
                try await monitor.lookForAnotherCopy(of: report)
                Haptics.success()
                asked += 1
            } catch {
                Haptics.error()
                problem = "\(report.subject.app.appName) didn't answer. Try again in a moment."
            }
        }
    }
}

private extension SeerrMedia {
    /// Someone's request for it is open, or Seerr counts it as on its way.
    var isAskedFor: Bool {
        openRequest(is4K: false) != nil || status == .pending || status == .processing
    }
}
