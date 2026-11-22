import CoreGraphics
import Testing
@testable import Plaid

/// "Qui regarde ?": one centred row from one profile to the maximum of six.
struct ProfileGridLayoutTests {
    private let spacing: CGFloat = 40

    @Test func fewProfilesKeepTheFullSizeCard() {
        for slots in 1...4 {
            #expect(ProfileGridLayout.cardWidth(slots: slots, spacing: spacing) == ProfileGridLayout.maxCardWidth, "\(slots)")
        }
    }

    @Test func everyCountUpToTheMaximumFitsOnOneRow() {
        for slots in 1...ProfileStore.maxProfiles {
            let width = ProfileGridLayout.cardWidth(slots: slots, spacing: spacing)
            let row = CGFloat(slots) * width + CGFloat(slots - 1) * spacing
            #expect(row <= ProfileGridLayout.rowWidth, "\(slots) cards take \(row) pt")
            #expect(width - ProfileGridLayout.avatarInset >= 150, "the avatar stays readable with \(slots) cards")
        }
    }

    @Test func aSmallerCardScalesItsContentsAndNoCountBreaksTheMath() {
        #expect(ProfileGridLayout.scale(cardWidth: 130) == 0.5)
        #expect(ProfileGridLayout.cardWidth(slots: 0, spacing: spacing) == ProfileGridLayout.maxCardWidth)
    }
}
