import Foundation

/// When a player offer acts by itself instead of waiting for a tap. The one place the rule lives:
/// a button the viewer can reach acts on its own only where its own setting says so; while the player's
/// controls are out of reach (Picture in Picture, the mini player, the app in the background) a button
/// can never be tapped, so every offer with an automatic setting takes it.
public enum OfferAutomation {
    public enum Offer: Equatable, Sendable {
        /// An intro from Plex's markers, or a chapter the file only calls "Intro" (`named`).
        case skipIntro(named: Bool)
        /// Credits with more of the title after them.
        case skipCredits
        case upNext
        case lowerQuality
    }

    /// Seconds before the offer acts on its own; nil when it waits for a tap.
    /// - Parameters:
    ///   - introSkipDelay: Settings › Video & Playback › Skip Intro, 0 for Manually.
    ///   - atCredits: The profile's autoplay rule at the ending credits.
    ///   - controlsHidden: The player's own controls are not where the viewer can tap them.
    public static func delay(
        for offer: Offer, introSkipDelay: Int, atCredits: AutoplayNext.AtCredits, controlsHidden: Bool
    ) -> TimeInterval? {
        switch offer {
        case .skipIntro(let named):
            // A chapter named "Intro" may be story: a button, even where none can be tapped.
            return named || introSkipDelay <= 0 ? nil : TimeInterval(introSkipDelay)
        case .skipCredits:
            // Credits with story after them never had a countdown while the button could be tapped; out of reach,
            // they follow the intro's setting, and the same episode plays on.
            return controlsHidden && introSkipDelay > 0 ? TimeInterval(introSkipDelay) : nil
        case .upNext:
            // Binge mode starts the next episode with no card, so no offer waits for it.
            if case .countdown(let seconds) = atCredits { return TimeInterval(seconds) }
            return nil
        case .lowerQuality:
            return nil
        }
    }
}
