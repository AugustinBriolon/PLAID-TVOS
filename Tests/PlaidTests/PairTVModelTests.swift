import Foundation
import Testing
@testable import Plaid

@MainActor
private final class StubPairing: PairingApproving {
    var deviceName: Result<String, PairingApproval.Failure> = .success("Salon")
    var answerFailure: PairingApproval.Failure?
    private(set) var lookedUp: [String] = []
    private(set) var answers: [(code: String, approve: Bool)] = []

    func pairingDeviceName(code: String) async throws -> String {
        lookedUp.append(code)
        return try deviceName.get()
    }

    func answerPairing(code: String, approve: Bool) async throws {
        answers.append((code, approve))
        if let answerFailure { throw answerFailure }
    }
}

@MainActor
struct PairTVModelTests {
    private let host = "app.plaidtv.com"

    @Test func typedDigitsAreCleanedAndMakeACode() {
        #expect(PairingApproval.digits(from: "PLAID-4821") == "4821")
        #expect(PairingApproval.digits(from: "48 21 99") == "4821")
        #expect(PairingApproval.digits(from: "٤٨٢١") == "")
        #expect(PairingApproval.code(fromDigits: "4821") == "PLAID-4821")
        #expect(PairingApproval.code(fromDigits: "482") == nil)
    }

    @Test func onlyTheAppleTVQRofThisPortalGivesACode() {
        #expect(PairingApproval.code(fromScanned: "https://app.plaidtv.com/pair?code=PLAID-4821", portalHost: host) == "PLAID-4821")
        #expect(PairingApproval.code(fromScanned: " https://APP.plaidtv.com/pair?code=PLAID-4821\n", portalHost: host) == "PLAID-4821")
        // Another site, plain http, another page, a malformed code, or a QR that is not a link at all.
        #expect(PairingApproval.code(fromScanned: "https://evil.example/pair?code=PLAID-4821", portalHost: host) == nil)
        #expect(PairingApproval.code(fromScanned: "https://app.plaidtv.com.evil.example/pair?code=PLAID-4821", portalHost: host) == nil)
        #expect(PairingApproval.code(fromScanned: "http://app.plaidtv.com/pair?code=PLAID-4821", portalHost: host) == nil)
        #expect(PairingApproval.code(fromScanned: "https://app.plaidtv.com/admin?code=PLAID-4821", portalHost: host) == nil)
        #expect(PairingApproval.code(fromScanned: "https://app.plaidtv.com/pair?code=PLAID-48210", portalHost: host) == nil)
        #expect(PairingApproval.code(fromScanned: "https://app.plaidtv.com/pair?code=4821", portalHost: host) == nil)
        #expect(PairingApproval.code(fromScanned: "WIFI:S:maison;;", portalHost: host) == nil)
    }

    @Test func serverAnswersBecomeMessages() {
        #expect(PairingApproval.Failure(status: 404) == .unknownCode)
        #expect(PairingApproval.Failure(status: 400) == .unknownCode)
        #expect(PairingApproval.Failure(status: 429) == .tooManyAttempts)
        #expect(PairingApproval.Failure(status: 401) == .signedOut)
        #expect(PairingApproval.Failure(status: 503) == .offline)
        #expect(PairingApproval.screenMessage(expiredReason: "denied").contains("refusée"))
        #expect(PairingApproval.screenMessage(expiredReason: nil).contains("expiré"))
    }

    @Test func approvingSaysWhichDeviceThePlanLimitSignsOut() {
        func device(_ name: String, seen: Double, kind: String = "tv", current: Bool = false) -> DeviceSession {
            DeviceSession(id: name, name: name, model: nil, kind: kind, lastSeenAtMs: seen, castSeenAtMs: nil, isCurrent: current)
        }
        let phone = device("iPhone", seen: 300, current: true)
        let salon = device("Salon", seen: 100)
        let web = device("Navigateur web", seen: 1, kind: "browser")

        // Free, one Apple device: the phone that approves is the one signed out.
        let free = PairingApproval.signedOutByApproval(devices: [phone, web], limit: 1)
        #expect(free == [phone])
        #expect(PairingApproval.signedOutWarning(free, limit: 1) == "Votre offre autorise 1 appareil Apple : approuver déconnectera cet appareil.")
        // Pro, three: room left, nothing to say; full, the least recently used goes. Browsers never count.
        #expect(PairingApproval.signedOutByApproval(devices: [phone, salon, web], limit: 3).isEmpty)
        let full = PairingApproval.signedOutByApproval(devices: [phone, salon, device("Chambre", seen: 200), web], limit: 3)
        #expect(full == [salon])
        #expect(PairingApproval.signedOutWarning(full, limit: 3) == "Votre offre autorise 3 appareils Apple : approuver déconnectera « Salon ».")
        // Ultra: no limit.
        #expect(PairingApproval.signedOutByApproval(devices: [phone, salon], limit: nil).isEmpty)
        #expect(PairingApproval.signedOutWarning([], limit: 1) == nil)
    }

    @Test func nothingIsApprovedBeforeTheScreenIsNamedAndTheViewerSaysYes() async {
        let service = StubPairing()
        let model = PairTVModel(service: service, portalHost: host)
        await model.lookUp("PLAID-4821")
        #expect(model.phase == .confirming(deviceName: "Salon"))
        #expect(service.answers.isEmpty)

        await model.approve()
        #expect(model.phase == .approved(deviceName: "Salon"))
        #expect(service.answers.map(\.code) == ["PLAID-4821"])
        #expect(service.answers.map(\.approve) == [true])
        // A second tap answers nothing more.
        await model.approve()
        #expect(service.answers.count == 1)
    }

    @Test func refusingTellsTheServerNo() async {
        let service = StubPairing()
        let model = PairTVModel(service: service, portalHost: host)
        await model.lookUp("PLAID-4821")
        await model.refuse()
        #expect(model.phase == .refused(deviceName: "Salon"))
        #expect(service.answers.map(\.approve) == [false])
    }

    @Test func anUnknownCodeGoesBackToAnEmptyFieldWithTheReason() async {
        let service = StubPairing()
        service.deviceName = .failure(.unknownCode)
        let model = PairTVModel(service: service, portalHost: host)
        await model.lookUp("PLAID-4821")
        #expect(model.phase == .entry)
        #expect(model.failure == .unknownCode)
        // Typing again clears the message.
        model.digits = "1"
        #expect(model.failure == nil)
    }

    @Test func aCodeThatExpiredBetweenLookupAndApprovalIsSaid() async {
        let service = StubPairing()
        let model = PairTVModel(service: service, portalHost: host)
        await model.lookUp("PLAID-4821")
        service.answerFailure = .unknownCode
        await model.approve()
        #expect(model.phase == .entry)
        #expect(model.failure == .unknownCode)
    }

    @Test func aForeignQRIsIgnoredAndTheRightOneIsLookedUp() async {
        let service = StubPairing()
        let model = PairTVModel(service: service, portalHost: host)
        #expect(await model.scanned("https://evil.example/pair?code=PLAID-4821") == false)
        #expect(service.lookedUp.isEmpty)
        #expect(await model.scanned("https://app.plaidtv.com/pair?code=PLAID-4821"))
        #expect(service.lookedUp == ["PLAID-4821"])
        #expect(model.phase == .confirming(deviceName: "Salon"))
    }
}
