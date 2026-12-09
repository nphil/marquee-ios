/// The OS can pause the engine before announcing an interruption. Remember the transport intent,
/// not the observed rate. A later explicit pause must win over an eventual system resume.
public struct PlaybackAudioInterruption: Sendable {
    private var resumeRequested = false
    public private(set) var needsActivation = false
    public init() {}

    public mutating func began(wantsPlay: Bool) {
        needsActivation = true
        resumeRequested = resumeRequested || wantsPlay
    }

    public mutating func ended(shouldResume: Bool) -> Bool {
        defer { resumeRequested = false }
        return shouldResume && resumeRequested
    }

    public mutating func userActed() { resumeRequested = false }
    public mutating func activated() { needsActivation = false }
}
