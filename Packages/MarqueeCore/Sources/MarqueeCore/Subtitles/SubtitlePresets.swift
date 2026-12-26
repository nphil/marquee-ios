import Foundation

/// A subtitle look a profile saved under a name of its own.
public struct SubtitlePreset: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public internal(set) var name: String
    public internal(set) var look: SubtitleLook

    init(id: String = UUID().uuidString.lowercased(), name: String, look: SubtitleLook) {
        self.id = id
        self.name = name
        self.look = look
        self.look.savedPreset = nil
    }

    private enum CodingKeys: String, CodingKey { case id, name, look }

    /// A preset is never lost to a part of it that cannot be read: that part falls back.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys) -> T? { try? c.decodeIfPresent(T.self, forKey: key) }
        let id: String? = value(.id)
        let name = SubtitlePresets.tidy(value(.name) ?? "").prefix(SubtitlePresets.nameLimit)
        self.init(
            id: id.flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString.lowercased(),
            name: name.isEmpty ? "Preset" : String(name), look: value(.look) ?? SubtitleLook()
        )
    }
}

/// A profile's own presets, newest first. This is also the stored and backed-up form, the same on every
/// platform: `{"version": 1, "presets": [...]}`.
public struct SubtitlePresets: Sendable, Equatable, Codable {
    public internal(set) var all: [SubtitlePreset] = []

    public static let limit = 10
    public static let nameLimit = 24

    /// Raised only for something an older reader cannot ignore; new fields are added beside the old ones.
    private static let version = 1

    public init() {}

    /// Where they are kept: one blob per profile under `marquee.subtitles.presets.<uuid>`.
    public static func store(_ blobs: any SettingsBlobStore) -> ProfileSettingsStore<SubtitlePresets> {
        ProfileSettingsStore(prefix: storageKey, blobs: blobs) { SubtitlePresets() }
    }

    static let storageKey = "marquee.subtitles.presets."

    public subscript(id: String?) -> SubtitlePreset? { all.first { $0.id == id } }

    public var isFull: Bool { all.count >= Self.limit }

    /// Why a preset cannot be saved or renamed.
    public enum Problem: Error, Sendable, Equatable {
        case empty, tooLong
        /// A built-in preset has the name.
        case builtIn(String)
        /// The profile's preset with this id has the name; it can be replaced.
        case taken(id: String, name: String)
        /// Every place is taken; one of them can be replaced.
        case full

        public var message: String {
            switch self {
            case .empty: "Give the preset a name."
            case .tooLong: "A name has at most \(SubtitlePresets.nameLimit) characters."
            case .builtIn(let name): "“\(name)” is a built-in preset. Choose another name."
            case .taken(_, let name): "There is already a preset called “\(name)”."
            case .full: "You have \(SubtitlePresets.limit) presets, the most a profile can keep. Choose one to replace."
            }
        }
    }

    /// What stands in the way of `name` for a new preset, or for the preset `id` when it is renamed or replaced.
    public func problem(with name: String, for id: String? = nil) -> Problem? {
        let name = Self.tidy(name)
        if name.isEmpty { return .empty }
        if name.count > Self.nameLimit { return .tooLong }
        if let builtIn = SubtitleLook.Preset.allCases.first(where: { Self.isSame($0.title, name) }) { return .builtIn(builtIn.title) }
        if let other = all.first(where: { $0.id != id && Self.isSame($0.name, name) }) { return .taken(id: other.id, name: other.name) }
        return self[id] == nil && isFull ? .full : nil
    }

    public mutating func rename(_ id: String, to name: String) throws(Problem) {
        if let problem = problem(with: name, for: id) { throw problem }
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].name = Self.tidy(name)
    }

    /// The look in use is left alone: it only stops being a saved one.
    public mutating func delete(_ id: String) {
        all.removeAll { $0.id == id }
    }

    mutating func save(_ look: SubtitleLook, named name: String, replacing id: String?) throws(Problem) -> String {
        if let problem = problem(with: name, for: id) { throw problem }
        let preset = SubtitlePreset(id: id ?? UUID().uuidString.lowercased(), name: Self.tidy(name), look: look)
        all.removeAll { $0.id == id }
        all.insert(preset, at: 0)
        return preset.id
    }

    mutating func update(_ id: String, to look: SubtitleLook) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index] = SubtitlePreset(id: id, name: all[index].name, look: look)
    }

    /// A name for `look` from what stands out in it, free to use: "Large Yellow", then "Large Yellow 2".
    func suggestedName(for look: SubtitleLook) -> String {
        var words: [String] = []
        switch look.size {
        case 175...: words.append("Extra Large")
        case 130...: words.append("Large")
        case ...85: words.append("Small")
        default: break
        }
        if look.colour != .white, look.colour != .softWhite { words.append(look.colour.title) }
        switch look.font {
        case .standard: break
        case .serif: words.append("Serif")
        case .mono: words.append("Mono")
        case .legible: words.append("Legible")
        case .rounded: words.append("Rounded")
        case .avenirNext: words.append("Avenir")
        }
        if look.background != .none { words.append("Boxed") }
        if look.anchor == .top { words.append("Top") }
        if words.isEmpty {
            switch look.edge {
            case .outline: words.append("Outlined")
            case .dropShadow: words.append("Shadow")
            case .raised, .depressed: words.append(look.edge.title)
            case .none, .softShadow: words.append("My Style")
            }
        }
        var name = words.removeFirst()
        for word in words where name.count + 1 + word.count <= Self.nameLimit { name += " \(word)" }

        func isFree(_ name: String) -> Bool {
            switch problem(with: name) {
            case nil, .full?: true
            default: false
            }
        }
        if isFree(name) { return name }
        for number in 2... {
            let end = " \(number)"
            while name.count + end.count > Self.nameLimit, let space = name.lastIndex(of: " ") { name = String(name[..<space]) }
            if isFree(name + end) { return name + end }
        }
        return name
    }

    /// One line, no stray spaces.
    static func tidy(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func isSame(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
    }

    private enum CodingKeys: String, CodingKey { case version, presets }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var ids: Set<String> = []
        all = (try c.decodeIfPresent([Lossy<SubtitlePreset>].self, forKey: .presets) ?? []).compactMap(\.value)
            .filter { ids.insert($0.id).inserted }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version)
        try c.encode(all, forKey: .presets)
    }
}

/// One profile's subtitle style: the look in use and the presets it was saved as. What the style page shows
/// and what each of its actions does.
public struct SubtitleStyle: Sendable, Equatable {
    public var look: SubtitleLook
    public var presets: SubtitlePresets

    public init(look: SubtitleLook = SubtitleLook(), presets: SubtitlePresets = SubtitlePresets()) {
        self.look = look
        self.presets = presets
    }

    public enum Selection: Sendable, Equatable {
        case builtIn(SubtitleLook.Preset)
        case saved(SubtitlePreset)
        /// The look was set to this preset and changed since.
        case changed(SubtitlePreset)
        /// No preset's look.
        case custom
    }

    /// Which preset the look is. A saved preset is its whole look; a built-in one leaves out Reveal as Spoken and
    /// file styling, which stay as they are when it is applied.
    public var selection: Selection {
        let used = presets[look.savedPreset]
        if let used, used.look.isSame(as: look) { return .saved(used) }
        if let used { return .changed(used) }
        if let same = presets.all.first(where: { $0.look.isSame(as: look) }) { return .saved(same) }
        let builtIns = [look.preset] + SubtitleLook.Preset.allCases
        if let same = builtIns.first(where: { SubtitleLook(preset: $0).matches(look) }) { return .builtIn(same) }
        return .custom
    }

    /// The selection in words, for the row that opens the page.
    public var title: String {
        switch selection {
        case .builtIn(let preset): preset.title
        case .saved(let preset): preset.name
        case .changed(let preset): "\(preset.name), changed"
        case .custom: "Custom"
        }
    }

    /// The look differs from every preset, so it can be saved as one. A built-in preset with a reveal or the file's
    /// styling added is such a look too.
    public var offersSave: Bool {
        !presets.all.contains { $0.look.isSame(as: look) }
            && !SubtitleLook.Preset.allCases.contains { SubtitleLook(preset: $0).isSame(as: look) }
    }

    public var suggestedName: String { presets.suggestedName(for: look) }

    /// The preset Reset goes back to; nil while nothing is changed from it.
    public var resetTitle: String? {
        switch selection {
        case .changed(let preset): preset.name
        case .custom: look.preset.title
        case .builtIn, .saved: nil
        }
    }

    public mutating func reset() {
        if let used = presets[look.savedPreset] { apply(used.id) } else { look.apply(look.preset) }
    }

    public mutating func apply(_ preset: SubtitleLook.Preset) {
        look.apply(preset)
    }

    /// Applies the saved preset `id`, every setting of it.
    public mutating func apply(_ id: String) {
        guard let preset = presets[id] else { return }
        look = preset.look
        look.savedPreset = id
    }

    /// Saves the look as a new preset, or in place of the preset `id`, and makes it the one in use.
    public mutating func save(as name: String, replacing id: String? = nil) throws(SubtitlePresets.Problem) {
        look.savedPreset = try presets.save(look, named: name, replacing: id)
    }

    /// Gives the saved preset `id` the look in use.
    public mutating func update(_ id: String) {
        guard presets[id] != nil else { return }
        presets.update(id, to: look)
        look.savedPreset = id
    }
}
