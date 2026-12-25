import Foundation

public struct MRayInsets: Sendable, Hashable, Codable {
    public var top: Double
    public var left: Double
    public var bottom: Double
    public var right: Double

    public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }
}

/// Everything the tag placement depends on, in screen points.
public struct MRayLayoutRequest: Sendable, Equatable, Codable {
    public enum Style: String, Sendable, Codable {
        /// Photo, name and role; every tag drops to the first name when that places more of them.
        case tags
        /// First names only, for large text.
        case firstNames
        /// Small first-name text chips under the chins, for the upright phone.
        case chips
    }

    public struct Face: Sendable, Equatable, Codable {
        public var id: String
        /// In the film picture, 0 to 1 (`MRayFace.box`).
        public var box: MRayRect
        /// The measured tag with name and role.
        public var fullSize: MRaySize
        /// The measured tag with the first name alone; for `chips`, the chip.
        public var firstNameSize: MRaySize

        public init(id: String, box: MRayRect, fullSize: MRaySize, firstNameSize: MRaySize) {
            self.id = id
            self.box = box
            self.fullSize = fullSize
            self.firstNameSize = firstNameSize
        }
    }

    public var faces: [Face]
    /// Where the film picture is drawn, black bars excluded; it may reach past the screen when zoomed.
    public var picture: MRayRect
    public var screen: MRaySize
    public var safeArea: MRayInsets
    /// The Play button.
    public var play: MRayRect
    /// Controls, cards and captions that tags stay off.
    public var keepOut: [MRayRect]
    /// Where the cast row would go if a face cannot be tagged; tags then stay off it too.
    public var castRow: MRayRect?
    public var style: Style

    public init(
        faces: [Face], picture: MRayRect, screen: MRaySize, safeArea: MRayInsets = MRayInsets(), play: MRayRect,
        keepOut: [MRayRect] = [], castRow: MRayRect? = nil, style: Style = .tags
    ) {
        self.faces = faces
        self.picture = picture
        self.screen = screen
        self.safeArea = safeArea
        self.play = play
        self.keepOut = keepOut
        self.castRow = castRow
        self.style = style
    }
}

public struct MRayLayoutResult: Sendable, Equatable, Codable {
    public struct Tag: Sendable, Equatable, Codable {
        public var id: String
        public var rect: MRayRect
    }

    public var tags: [Tag]
    /// Faces without a tag (no room, or mostly off the screen), who join the cast row.
    public var fallback: [String]
    /// The tags are to show first names only.
    public var usesFirstNames: Bool
}

/// Places the name tags, all solved together: never on a face, the Play button's surround, a keep-out area or outside
/// the safe part of the film picture, and each reading as its own face's.
public enum MRayTagLayout {
    public static func place(_ request: MRayLayoutRequest) -> MRayLayoutResult {
        let first = solve(request, keepOut: request.keepOut)
        guard !first.fallback.isEmpty, let row = request.castRow else { return first }
        return solve(request, keepOut: request.keepOut + [row])
    }

    /// The cost of leaving a face without a tag.
    private static let unplacedCost = 3000.0

    private static func solve(_ request: MRayLayoutRequest, keepOut: [MRayRect]) -> MRayLayoutResult {
        let picture = request.picture
        let screen = MRayRect(x: 0, y: 0, width: request.screen.width, height: request.screen.height)
        let visible = picture.intersection(screen)
        let faces = request.faces.map {
            MRayRect(
                x: picture.x + $0.box.x * picture.width, y: picture.y + $0.box.y * picture.height,
                width: $0.box.width * picture.width, height: $0.box.height * picture.height
            )
        }
        // A face more than half off the picture as shown gets no tag.
        let taggable = faces.indices.filter { faces[$0].area > 0 && faces[$0].intersection(visible).area >= faces[$0].area / 2 }

        let safe = request.safeArea
        let inner = MRayRect(
            x: safe.left, y: safe.top, width: screen.width - safe.left - safe.right, height: screen.height - safe.top - safe.bottom
        )
        let bounds = picture.intersection(inner).inset(by: 4)
        let chips = request.style == .chips
        let play = request.play.inset(by: chips ? -16 : -18)
        let blocked = keepOut + [play] + faces

        func attempt(firstNames: Bool) -> [Int: MRayRect] {
            let candidates = taggable.map { index in
                let face = request.faces[index]
                return Self.candidates(
                    for: index, faces: faces, size: firstNames ? face.firstNameSize : face.fullSize,
                    bounds: bounds, blocked: blocked, chips: chips
                )
            }
            let rects = search(candidates, spacing: chips ? 4 : 8)
            return Dictionary(uniqueKeysWithValues: zip(taggable, rects).compactMap { index, rect in rect.map { (index, $0) } })
        }

        var firstNames = request.style != .tags
        var placed = attempt(firstNames: firstNames)
        if !firstNames, placed.count < taggable.count {
            let short = attempt(firstNames: true)
            if short.count > placed.count {
                placed = short
                firstNames = true
            }
        }
        return MRayLayoutResult(
            tags: request.faces.indices.compactMap { i in placed[i].map { MRayLayoutResult.Tag(id: request.faces[i].id, rect: $0) } },
            fallback: request.faces.indices.filter { placed[$0] == nil }.map { request.faces[$0].id },
            usesFirstNames: firstNames
        )
    }

    private struct Candidate {
        var rect: MRayRect
        var score: Double
    }

    /// The places one face's tag may go, cheapest first: beside the face, then leaning, then above or below.
    private static func candidates(
        for index: Int, faces: [MRayRect], size: MRaySize, bounds: MRayRect, blocked: [MRayRect], chips: Bool
    ) -> [Candidate] {
        let f = faces[index]
        let w = size.width, h = size.height
        guard w <= bounds.width, h <= bounds.height else { return [] }
        let midX = f.x + f.width / 2 - w / 2, midY = f.y + f.height / 2 - h / 2
        let spots: [(x: Double, y: Double, cost: Double)]
        if chips {
            spots = [
                (midX, f.maxY + 2, 0), (midX, f.y - h - 2, 10), (f.x - w - 2, midY, 20), (f.maxX + 2, midY, 20),
                (f.x - w, f.maxY, 30), (f.maxX, f.maxY, 30),
            ]
        } else {
            let gap = 8 + 0.12 * f.width, hair = 0.2 * f.width
            let right = f.maxX + gap, left = f.x - gap - w, above = f.y - gap - hair - h, below = f.maxY + gap
            spots = [
                (right, midY, 0), (left, midY, 0), (right, f.y, 10), (left, f.y, 10), (right, f.maxY - h, 15), (left, f.maxY - h, 15),
                (midX, above, 40), (midX, below, 40), (f.x, above, 50), (f.maxX - w, above, 50), (f.x, below, 50),
                (f.maxX - w, below, 50),
            ]
        }
        return spots.compactMap { spot -> Candidate? in
            let x = min(max(spot.x, bounds.x), bounds.maxX - w), y = min(max(spot.y, bounds.y), bounds.maxY - h)
            let rect = MRayRect(x: x, y: y, width: w, height: h)
            guard !blocked.contains(where: rect.intersects) else { return nil }
            let own = rect.distance(to: f)
            // Being pushed in from an edge and straying from the own face both cost.
            var score = spot.cost + 2 * own + 2 * hypot(x - spot.x, y - spot.y)
            for (other, o) in faces.enumerated() where other != index {
                // It would read as the other person's: first names, or the cast row, before that.
                if rect.distance(to: o) < own + 6 { return nil }
                if rect.intersects(MRayRect(x: o.x - o.width * 0.25, y: o.y - o.height * 0.35, width: o.width * 1.5, height: o.height * 1.35)) {
                    score += 600   // on another head
                } else if rect.intersects(MRayRect(x: o.x - o.width * 0.6, y: o.y, width: o.width * 2.2, height: o.height * 2.6)) {
                    score += 200   // on another chest
                }
            }
            return Candidate(rect: rect, score: score)
        }.sorted { $0.score < $1.score }
    }

    /// The cheapest combination, one candidate or none per face, by branch and bound.
    private static func search(_ candidates: [[Candidate]], spacing: Double) -> [MRayRect?] {
        // The most constrained faces first, and the least each remaining face can add, to cut the search early.
        let order = candidates.indices.sorted { candidates[$0].count < candidates[$1].count }
        var least = [Double](repeating: 0, count: order.count + 1)
        for depth in order.indices.reversed() {
            least[depth] = least[depth + 1] + min(candidates[order[depth]].first?.score ?? unplacedCost, unplacedCost)
        }
        var chosen = [MRayRect?](repeating: nil, count: candidates.count)
        var best = chosen
        var bestScore = Double.infinity

        func visit(_ depth: Int, _ score: Double) {
            guard score + least[depth] < bestScore else { return }
            guard depth < order.count else {
                best = chosen
                bestScore = score
                return
            }
            let face = order[depth]
            next: for candidate in candidates[face] {
                var near = 0.0
                for other in chosen {
                    guard let other else { continue }
                    if candidate.rect.intersects(other.inset(by: -spacing)) { continue next }
                    if candidate.rect.intersects(other.inset(by: -2 * spacing)) { near += 100 }
                }
                chosen[face] = candidate.rect
                visit(depth + 1, score + candidate.score + near)
                chosen[face] = nil
            }
            visit(depth + 1, score + unplacedCost)
        }
        visit(0, 0)
        return best
    }
}

extension MRayRect {
    var area: Double { max(0, width) * max(0, height) }

    func inset(by amount: Double) -> MRayRect {
        MRayRect(x: x + amount, y: y + amount, width: width - 2 * amount, height: height - 2 * amount)
    }

    func intersection(_ other: MRayRect) -> MRayRect {
        let left = max(x, other.x), top = max(y, other.y)
        return MRayRect(x: left, y: top, width: max(0, min(maxX, other.maxX) - left), height: max(0, min(maxY, other.maxY) - top))
    }

    /// Touching edges do not count.
    func intersects(_ other: MRayRect) -> Bool {
        x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
    }

    /// The gap between the nearest points; 0 when they touch or overlap.
    func distance(to other: MRayRect) -> Double {
        hypot(max(0, other.x - maxX, x - other.maxX), max(0, other.y - maxY, y - other.maxY))
    }
}
