import Foundation

extension TrailerVideo {
    /// The videos TMDB lists for a title on the server, by way of Seerr; empty when either does not know it.
    public static func listed(for ratingKey: String, kind: SeerrMediaKind, in library: PlexLibrary, seerr: SeerrClient) async -> [TrailerVideo] {
        guard let ids = try? await library.externalIDs(ratingKey),
              let tmdbID = ids.lazy.filter({ $0.hasPrefix("tmdb://") }).compactMap({ Int($0.dropFirst("tmdb://".count)) }).first
        else { return [] }
        return (try? await seerr.details(kind, tmdbID: tmdbID).trailers) ?? []
    }
}
