import Foundation
import Testing
@testable import MarqueeCore

struct OfferAutomationTests {
    private func delay(_ offer: OfferAutomation.Offer, intro: Int = 5, credits: AutoplayNext.AtCredits = .countdown(seconds: 8), hidden: Bool) -> TimeInterval? {
        OfferAutomation.delay(for: offer, introSkipDelay: intro, atCredits: credits, controlsHidden: hidden)
    }

    @Test func introFollowsItsSettingWhereverTheControlsAre() {
        #expect(delay(.skipIntro(named: false), hidden: false) == 5)
        #expect(delay(.skipIntro(named: false), hidden: true) == 5)
        #expect(delay(.skipIntro(named: false), intro: 0, hidden: true) == nil)
    }

    @Test func namedIntroStaysAButton() {
        #expect(delay(.skipIntro(named: true), hidden: true) == nil)
    }

    @Test func creditsWithStoryAfterThemSkipOnlyOutOfReach() {
        #expect(delay(.skipCredits, hidden: false) == nil)
        #expect(delay(.skipCredits, hidden: true) == 5)
        #expect(delay(.skipCredits, intro: 0, hidden: true) == nil)
    }

    @Test func upNextFollowsAutoplayAtTheEndingCredits() {
        #expect(delay(.upNext, hidden: true) == 8)
        #expect(delay(.upNext, hidden: false) == 8)
        #expect(delay(.upNext, credits: .offer, hidden: true) == nil)
        #expect(delay(.upNext, credits: .playNow, hidden: true) == nil)
    }

    @Test func lowerQualityStaysAButton() {
        #expect(delay(.lowerQuality, hidden: true) == nil)
    }
}
