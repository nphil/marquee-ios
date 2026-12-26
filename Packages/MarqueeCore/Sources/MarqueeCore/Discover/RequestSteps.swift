import Foundation

/// One step between asking for a title and playing it, for the title page's details.
public struct RequestStep: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case requested, approved, released, found, downloaded, unpacked, inLibrary
    }

    public enum State: Sendable, Hashable {
        case done, now, ahead, failed
    }

    public let kind: Kind
    public let state: State
    public var id: Kind { kind }
}

extension RequestStatus {
    /// The way to the library with what is behind it, what is happening and what is still to come; empty for a
    /// title nobody asked for. `isImport` says that a download needing attention arrived and could not be taken in.
    /// Approval and release only appear while they are what the title waits for or has just waited for.
    public func steps(isImport: Bool = false) -> [RequestStep] {
        let way: [RequestStep.Kind]
        let current: RequestStep.Kind
        var fails = false
        switch self {
        case .notRequested, .declined:
            return []
        case .awaitingApproval:
            (way, current) = ([.requested, .approved, .found, .downloaded, .inLibrary], .approved)
        case .waitingForRelease:
            (way, current) = ([.requested, .approved, .released, .found, .downloaded, .inLibrary], .released)
        case .requested, .searching, .partlyAvailable:
            (way, current) = ([.requested, .approved, .found, .downloaded, .inLibrary], .found)
        case .downloading(let progress):
            way = [.requested, .found, .downloaded, .unpacked, .inLibrary]
            current = switch progress.phase {
            case .downloading, .queued, .paused: .downloaded
            case .finishing: .unpacked
            case .importing: .inLibrary
            }
        case .needsAttention:
            way = [.requested, .found, .downloaded, .inLibrary]
            current = isImport ? .inLibrary : .downloaded
            fails = true
        case .available:
            (way, current) = ([.requested, .found, .downloaded, .inLibrary], .inLibrary)
        }
        let index = way.firstIndex(of: current) ?? 0
        return way.enumerated().map { place, kind in
            RequestStep(kind: kind, state: place < index ? .done : place > index ? .ahead : fails ? .failed : .now)
        }
    }
}
