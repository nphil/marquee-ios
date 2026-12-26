import Foundation

/// Plex's own online trailers: the ones its apps play for a title the server keeps none for. The catalogue lists
/// them and is asked with the account token; the video lives on another host, over plain HTTPS on port 443, and
/// needs no token, so none is sent there.
struct PlexTrailers: Sendable {
    let http: PlexHTTPClient
    let transport: any PlexTransport

    private static let timeout: TimeInterval = 10

    func best(for title: TrailerTitle) async throws -> TrailerStream? {
        guard let key = try await catalogueKey(of: title) else { return nil }
        let listed = try await http.decode(PlexEnvelope.self, from: request("/library/metadata/\(key)/extras")).container.metadata
            .filter { ($0.subtype == "trailer" || $0.extraType == 1) && !TrailerName.isSeason($0.title, of: title) }
            .compactMap { extra in extra.media.first.map { (media: $0, part: $0.parts.first?.key ?? "") } }
            .filter { !$0.part.isEmpty }
        // Plex's first is the main one; an older film may lead with a small copy and have a sharp one further down.
        let sharp = listed.filter { Self.lines($0.media) >= TrailerStream.least }
        let small = listed.filter { Self.lines($0.media) < TrailerStream.least }
            .sorted { Self.lines($0.media) > Self.lines($1.media) }
        var best: TrailerStream?
        var failure: (any Error)?
        for entry in (sharp + small).prefix(3) {
            do {
                guard let stream = try await stream(entry.part, listed: Self.lines(entry.media)) else { continue }
                if stream.lines >= TrailerStream.least { return stream }
                if stream.lines > best?.lines ?? 0 { best = stream }
            } catch PlexError.server(let status, let message) {
                failure = PlexError.server(status: status, message: message)
            }
        }
        if best == nil, let failure { throw failure }
        return best
    }

    private func catalogueKey(of title: TrailerTitle) async throws -> String? {
        if let key = title.catalogueKey { return key }
        guard let id = title.externalID else { return nil }
        let query = [URLQueryItem(name: "type", value: title.kind == .movie ? "1" : "2"), URLQueryItem(name: "guid", value: id)]
        return try await http.decode(PlexEnvelope.self, from: request("/library/metadata/matches", query)).container.metadata
            .first.map(\.ratingKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The catalogue answers a video's address with a redirect to the host that has it.
    private func stream(_ part: String, listed: Int) async throws -> TrailerStream? {
        guard let start = TrailerAddress.absolute(part) ?? PlexURL.make(base: PlexWatchlist.base, path: part) else { return nil }
        let address: URL
        if TrailerAddress.isCatalogue(start) {
            guard let moved = try await http.destination(of: PlexRequest(url: start, timeout: Self.timeout)),
                  let elsewhere = TrailerAddress.absolute(moved.absoluteString), !TrailerAddress.isCatalogue(elsewhere)
            else { return nil }
            address = elsewhere
        } else {
            address = start
        }
        guard address.pathExtension.lowercased() == "m3u8" else {
            return listed <= TrailerStream.most ? TrailerStream(source: .plex, video: address, lines: listed) : nil
        }
        let response = try await transport.send(PlexRequest(url: address, timeout: Self.timeout, restrictToOrigin: true))
        guard (200..<300).contains(response.status) else { throw PlexError.server(status: response.status, message: nil) }
        return HLSVariants.best(in: String(decoding: response.body, as: UTF8.self), at: address)
            .map { TrailerStream(source: .plex, video: $0.url, lines: $0.lines) }
    }

    private func request(_ path: String, _ query: [URLQueryItem] = []) -> PlexRequest {
        PlexRequest(url: PlexURL.make(base: PlexWatchlist.base, path: path, query: query)!, timeout: Self.timeout)
    }

    /// Plex names a size "1080", "480" or "sd".
    private static func lines(_ media: PlexMedia) -> Int {
        media.videoResolution.flatMap { Int($0) } ?? 0
    }
}

public enum TrailerAddress {
    /// `text` as an address of its own rather than a path on the server. A server lists an online trailer with one,
    /// and `PlexURL.make` would join it to the server's address. Only HTTPS counts: the address needs no token
    /// and gets none.
    public static func absolute(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil else { return nil }
        return url
    }

    /// The one host the account token goes to.
    static func isCatalogue(_ url: URL) -> Bool {
        OriginRedirectDelegate.sameOrigin(url, PlexWatchlist.base)
    }
}

/// The versions in an HLS master playlist. A player given the whole list picks by screen and link, which has neither
/// a cap nor a floor, so the trailer plays one version directly.
enum HLSVariants {
    struct Variant: Equatable {
        var url: URL
        var lines: Int
        var bandwidth: Int
    }

    /// The sharpest version up to 1080 lines, the busiest of equals.
    static func best(in playlist: String, at address: URL) -> Variant? {
        var best: Variant?
        var pending: (lines: Int, bandwidth: Int)?
        for line in playlist.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let list = line.dropFirst("#EXT-X-STREAM-INF:".count)
                let size = value("RESOLUTION", in: list)?.lowercased().split(separator: "x").compactMap { Int($0) } ?? []
                let range = value("VIDEO-RANGE", in: list) ?? "SDR"
                // Without a size it is sound only; with an AUDIO group its sound is elsewhere.
                pending = size.count == 2 && range == "SDR" && value("AUDIO", in: list) == nil
                    ? (TrailerStream.lines(width: size[0], height: size[1]), value("BANDWIDTH", in: list).flatMap { Int($0) } ?? 0)
                    : nil
            } else if !line.hasPrefix("#"), let found = pending {
                pending = nil
                guard found.lines <= TrailerStream.most, let joined = URL(string: String(line), relativeTo: address)?.absoluteURL,
                      let url = TrailerAddress.absolute(joined.absoluteString),
                      (found.lines, found.bandwidth) > (best?.lines ?? 0, best?.bandwidth ?? -1) else { continue }
                best = Variant(url: url, lines: found.lines, bandwidth: found.bandwidth)
            }
        }
        return best
    }

    private static func value(_ name: String, in list: Substring) -> String? {
        var rest = list
        while !rest.isEmpty {
            guard let equals = rest.firstIndex(of: "=") else { return nil }
            let key = rest[..<equals].trimmingCharacters(in: .whitespaces)
            var tail = rest[rest.index(after: equals)...]
            let found: Substring
            if tail.first == "\"" {
                tail = tail.dropFirst()
                let end = tail.firstIndex(of: "\"") ?? tail.endIndex
                found = tail[..<end]
                tail = tail[end...].dropFirst()
            } else {
                found = tail.prefix { $0 != "," }
                tail = tail.dropFirst(found.count)
            }
            if key == name { return String(found) }
            rest = tail.first == "," ? tail.dropFirst() : tail
        }
        return nil
    }
}
