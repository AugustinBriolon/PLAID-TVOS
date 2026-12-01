import CoreGraphics
import Testing
@testable import Plaid

struct SourcePickerLayoutTests {
    @Test func theColumnsAlwaysFillTheAreaExactlyAndNeverExceedIt() {
        // 1760 is the cover's width on every Apple TV; the others guard a future change of margins.
        for width in stride(from: CGFloat(900), through: 2400, by: 20) {
            let layout = SourcePickerLayout(available: width)
            #expect(layout.sidebarWidth + layout.gap + layout.listWidth == width, "\(width)")
            #expect(layout.sidebarWidth >= 0 && layout.listWidth > 0, "\(width)")
        }
    }

    @Test func theTelevisionGetsTheWideSidebarAndAListThatFitsItsRows() {
        let layout = SourcePickerLayout(available: 1760)
        #expect(layout.sidebarWidth == 520)
        #expect(layout.listWidth >= SourcePickerLayout.minimumListWidth)
    }

    @Test func aNarrowAreaShrinksTheSidebarBeforeTheList() {
        let layout = SourcePickerLayout(available: 1000)
        #expect(layout.listWidth >= 860 - 1 || layout.sidebarWidth < SourcePickerLayout.sidebarRange.lowerBound)
        #expect(layout.sidebarWidth < 400)
    }
}
