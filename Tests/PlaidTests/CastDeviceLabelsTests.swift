import Testing
@testable import Plaid

struct CastDeviceLabelsTests {
    @Test func twoTVsOfTheSameModelAreNumbered() {
        let labels = CastDeviceLabels.labels(for: ["49PUS8503/12", "Salon", "49PUS8503/12"])
        #expect(labels == ["49PUS8503/12 (1)", "Salon", "49PUS8503/12 (2)"])
    }

    @Test func distinctNamesStayAsTheyAre() {
        #expect(CastDeviceLabels.labels(for: ["Salon", "Chambre"]) == ["Salon", "Chambre"])
        #expect(CastDeviceLabels.labels(for: []).isEmpty)
    }
}
