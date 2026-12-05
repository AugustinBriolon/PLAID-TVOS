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

    @Test func libVLCsNameIsMatchedToTheDevicesOwnAnnouncement() {
        #expect(CastDeviceLabels.names("Sarah (Chromecast)", friendlyName: "Sarah", model: "Chromecast"))
        #expect(CastDeviceLabels.names("Salon", friendlyName: "Salon", model: nil))
        #expect(!CastDeviceLabels.names("Sarah (Chromecast)", friendlyName: "Salon", model: "Chromecast"))
        #expect(!CastDeviceLabels.names("Sarah (Chromecast Ultra)", friendlyName: "Sarah", model: "Chromecast"))
    }
}
