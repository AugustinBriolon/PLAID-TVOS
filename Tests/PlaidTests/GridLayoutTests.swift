import Testing
@testable import Plaid

struct GridLayoutTests {
    /// The fold of a partially folded iPhone Duo must fall between two columns, never through a poster.
    @Test func wideScreensGetAnEvenColumnCount() {
        #expect(GridLayout.columnCount(width: 900, minimum: 140, spacing: 8, even: false) == 6)
        #expect(GridLayout.columnCount(width: 760, minimum: 140, spacing: 8, even: false) == 5)
        #expect(GridLayout.columnCount(width: 760, minimum: 140, spacing: 8, even: true) == 4)
        // A phone keeps what fits; one or two columns are never cut down.
        #expect(GridLayout.columnCount(width: 340, minimum: 104, spacing: 8, even: false) == 3)
        #expect(GridLayout.columnCount(width: 0, minimum: 140, spacing: 8, even: true) == 1)
    }
}
