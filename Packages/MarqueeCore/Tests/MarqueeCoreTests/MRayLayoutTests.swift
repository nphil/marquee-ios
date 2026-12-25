import Foundation
import Testing
@testable import MarqueeCore

/// Face boxes and frame shapes from real scenes, on the three screens of the touch design.
private struct Shot: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var frame: MRaySize
    var boxes: [MRayRect]

    static func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> MRayRect { MRayRect(x: x, y: y, width: w, height: h) }

    static let fourFaces = Shot(testDescription: "four faces", frame: MRaySize(width: 1920, height: 1080), boxes: [
        box(0.4279, 0.061, 0.1132, 0.2867), box(0.8849, 0.4278, 0.0959, 0.1862), box(0.7616, 0.1552, 0.0755, 0.1835),
        box(0.6228, 0.3753, 0.076, 0.1793),
    ])
    static let twoFaces = Shot(testDescription: "two faces", frame: MRaySize(width: 1920, height: 1080), boxes: [
        box(0.1736, 0.2722, 0.1671, 0.391), box(0.6135, 0.045, 0.1668, 0.3746),
    ])
    static let narrow = Shot(testDescription: "narrow 4:3", frame: MRaySize(width: 1920, height: 1402), boxes: [
        box(0.5315, 0.3576, 0.1365, 0.2241),
    ])
    static let cartoon = Shot(testDescription: "cartoon", frame: MRaySize(width: 1920, height: 1440), boxes: [])
    static let all = [fourFaces, twoFaces, narrow, cartoon]
}

private enum Screen: CaseIterable, Sendable {
    case phone, upright, tablet

    var size: MRaySize {
        switch self {
        case .phone: MRaySize(width: 874, height: 402)
        case .upright: MRaySize(width: 402, height: 874)
        case .tablet: MRaySize(width: 1280, height: 800)
        }
    }

    var safe: MRayInsets {
        switch self {
        case .phone: MRayInsets(left: 62, bottom: 21, right: 62)
        case .upright: MRayInsets(top: 62, bottom: 34)
        case .tablet: MRayInsets()
        }
    }

    /// The fitted picture: under the title when upright, else centred.
    func picture(_ frame: MRaySize) -> MRayRect {
        let ratio = frame.width / frame.height
        if self == .upright { return MRayRect(x: 0, y: 118, width: size.width, height: size.width / ratio) }
        let width = min(size.width, size.height * ratio)
        return MRayRect(x: (size.width - width) / 2, y: (size.height - width / ratio) / 2, width: width, height: width / ratio)
    }

    /// The time bar, and on the tablet the Cast pill and trivia card above it.
    var controls: [MRayRect] {
        switch self {
        case .phone: [MRayRect(x: 62, y: 329, width: 750, height: 48)]
        case .upright: []
        case .tablet: [
            MRayRect(x: 24, y: 728, width: 1232, height: 48), MRayRect(x: 24, y: 660, width: 200, height: 56),
            MRayRect(x: 796, y: 634, width: 460, height: 82),
        ]
        }
    }

    var request: (full: MRaySize, short: MRaySize, play: Double, style: MRayLayoutRequest.Style) {
        switch self {
        case .phone: (MRaySize(width: 170, height: 42), MRaySize(width: 100, height: 42), 56, .tags)
        case .upright: (MRaySize(width: 60, height: 22), MRaySize(width: 60, height: 22), 56, .chips)
        case .tablet: (MRaySize(width: 220, height: 54), MRaySize(width: 130, height: 54), 80, .tags)
        }
    }

    func layout(_ shot: Shot, castRow: MRayRect? = nil, keepOut: [MRayRect] = []) -> (MRayLayoutRequest, MRayLayoutResult) {
        let picture = picture(shot.frame)
        let (full, short, side, style) = request
        let centre = self == .upright
            ? (x: picture.x + picture.width / 2, y: picture.y + picture.height / 2) : (x: size.width / 2, y: size.height / 2)
        let input = MRayLayoutRequest(
            faces: shot.boxes.enumerated().map { .init(id: "\($0.offset)", box: $0.element, fullSize: full, firstNameSize: short) },
            picture: picture, screen: size, safeArea: safe,
            play: MRayRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side),
            keepOut: controls + keepOut, castRow: castRow, style: style
        )
        return (input, MRayTagLayout.place(input))
    }
}

private func onScreen(_ box: MRayRect, _ picture: MRayRect) -> MRayRect {
    MRayRect(x: picture.x + box.x * picture.width, y: picture.y + box.y * picture.height,
             width: box.width * picture.width, height: box.height * picture.height)
}

/// The placement's promises, whatever it chose.
private func check(_ input: MRayLayoutRequest, _ result: MRayLayoutResult) {
    let faces = input.faces.map { onScreen($0.box, input.picture) }
    let safe = input.safeArea
    for (i, tag) in result.tags.enumerated() {
        let r = tag.rect
        let own = faces[Int(tag.id)!]
        #expect(!faces.contains(where: r.intersects), "tag \(tag.id) is on a face")
        #expect(!input.keepOut.contains(where: r.intersects), "tag \(tag.id) is on a control")
        #expect(r.distance(to: input.play) >= 16, "tag \(tag.id) crowds Play")
        #expect(r.x >= max(safe.left, input.picture.x) && r.maxX <= min(input.screen.width - safe.right, input.picture.maxX))
        #expect(r.y >= max(safe.top, input.picture.y) && r.maxY <= min(input.screen.height - safe.bottom, input.picture.maxY))
        #expect(!result.tags.dropFirst(i + 1).contains { r.intersects($0.rect) })
        #expect(faces.allSatisfy { r.distance(to: own) <= r.distance(to: $0) }, "tag \(tag.id) reads as another face's")
    }
    #expect(result.tags.count + result.fallback.count == input.faces.count)
}

struct MRayLayoutTests {
    @Test(arguments: Shot.all, [Screen.phone, .tablet])
    fileprivate func everyFaceGetsATag(shot: Shot, screen: Screen) {
        let (input, result) = screen.layout(shot)
        check(input, result)
        #expect(result.fallback.isEmpty)
    }

    /// Four faces crowd a sideways phone: with full names the only room for the last is by another man's cheek, so
    /// all go by first name. A tablet has room for everyone's full name.
    @Test(arguments: [MRaySize(width: 891, height: 411), MRaySize(width: 874, height: 402), MRaySize(width: 1280, height: 800)])
    func aTagNeverReadsAsAnothersEvenAtTheCostOfFullNames(screen: MRaySize) {
        let tablet = screen.height > 500
        let scale = tablet ? 1.29 : 1
        let height = min(screen.height, screen.width * 9 / 16), width = height * 16 / 9
        // Tag widths as drawn on the phones: name and role, then the first name alone.
        let widths: [(full: Double, short: Double)] = [(155, 96), (175, 98), (131, 84), (128, 95)]
        let play = tablet ? 80.0 : 56
        let input = MRayLayoutRequest(
            faces: zip(Shot.fourFaces.boxes, widths).enumerated().map { index, face in
                .init(
                    id: "\(index)", box: face.0, fullSize: MRaySize(width: face.1.full * scale, height: 42 * scale),
                    firstNameSize: MRaySize(width: face.1.short * scale, height: 42 * scale)
                )
            },
            picture: MRayRect(x: (screen.width - width) / 2, y: (screen.height - height) / 2, width: width, height: height),
            screen: screen, safeArea: tablet ? MRayInsets() : MRayInsets(left: 62, bottom: 21, right: 62),
            play: MRayRect(x: (screen.width - play) / 2, y: (screen.height - play) / 2, width: play, height: play),
            keepOut: tablet ? Screen.tablet.controls : [MRayRect(x: 62, y: screen.height - 73, width: screen.width - 124, height: 48)]
        )
        let result = MRayTagLayout.place(input)
        check(input, result)
        #expect(result.fallback.isEmpty)
        #expect(result.usesFirstNames == !tablet)
    }

    /// The upright picture is 226 points tall with Play in its middle, so a chip may have no room; the list
    /// under the picture names everyone.
    @Test(arguments: Shot.all)
    fileprivate func uprightChipsStayClear(shot: Shot) {
        let (input, result) = Screen.upright.layout(shot)
        check(input, result)
        #expect(result.usesFirstNames)
        #expect(result.fallback.count <= (shot.boxes.count == 4 ? 1 : 0))
    }

    @Test func aBusyFrameSwitchesEveryTagToTheFirstName() {
        // A keep-out leaves only a narrow strip beside the face, too narrow for name and role.
        let shot = Shot(testDescription: "edge", frame: MRaySize(width: 1920, height: 1080), boxes: [Shot.box(0.4, 0.3, 0.2, 0.4)])
        let picture = Screen.phone.picture(shot.frame)
        let walls = [
            MRayRect(x: 0, y: 0, width: 874, height: picture.y + 0.3 * picture.height - 1),
            MRayRect(x: 0, y: picture.y + 0.7 * picture.height + 1, width: 874, height: 200),
            MRayRect(x: 0, y: 0, width: picture.x + 0.4 * picture.width - 1, height: 402),
            MRayRect(x: picture.x + 0.6 * picture.width + 160, y: 0, width: 400, height: 402),
        ]
        let (input, result) = Screen.phone.layout(shot, keepOut: walls)
        check(input, result)
        #expect(result.usesFirstNames)
        #expect(result.tags.first?.rect.width == 100)
    }

    @Test func aMostlyHiddenFaceJoinsTheCastRowAndTheTagsStayOffIt() {
        // Zoomed so that the rightmost face of the four is off the screen.
        var (input, _) = Screen.phone.layout(.fourFaces)
        input.picture = MRayRect(x: -30, y: -45, width: 1010, height: 568)
        let zoomed = MRayTagLayout.place(input)
        #expect(zoomed.fallback == ["1"])
        input.castRow = MRayRect(x: 62, y: 240, width: 750, height: 80)
        let result = MRayTagLayout.place(input)
        #expect(result.fallback.contains("1"))
        #expect(!result.tags.contains { $0.rect.intersects(input.castRow!) })
    }

    @Test func theCastRowPutsTheUntaggedAfterNamedPeople() {
        func person(_ id: String, mentioned: Bool = false) -> MRayPerson {
            MRayPerson(id: id, name: id, photo: "https://x", mentioned: mentioned)
        }
        let state = MRayState(
            phase: .ready, faces: [MRayFace(person: person("face"), confidence: 1, box: Shot.box(0, 0, 0.1, 0.1))],
            cast: [person("named", mentioned: true), person("billed")]
        )
        #expect(state.castRow(unplaced: ["face"]).map(\.id) == ["named", "face", "billed"])
        #expect(state.castRow(unplaced: []).map(\.id) == ["named", "billed"])
    }

    @Test func theStateAndLayoutCrossAsJSON() throws {
        let (input, result) = Screen.tablet.layout(.twoFaces)
        #expect(try JSONDecoder().decode(MRayLayoutRequest.self, from: JSONEncoder().encode(input)) == input)
        #expect(try JSONDecoder().decode(MRayLayoutResult.self, from: JSONEncoder().encode(result)) == result)
        let state = MRayState(phase: .noFaces, cast: [MRayPerson(id: "a", name: "A", photo: "https://x")])
        #expect(try JSONDecoder().decode(MRayState.self, from: JSONEncoder().encode(state)) == state)
    }
}
