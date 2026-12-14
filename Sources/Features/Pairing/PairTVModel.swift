import Foundation
import Observation

/// Rules of approving an Apple TV sign-in from a signed-in phone (ADR 0098). Pure: no network, no UI.
enum PairingApproval {
    /// Why the phone could not answer a code.
    enum Failure: Error, Equatable {
        case unknownCode, tooManyAttempts, signedOut, offline

        var message: String {
            switch self {
            case .unknownCode: "Ce code n'existe pas ou a expiré. Vérifiez les 4 chiffres affichés sur l'Apple TV."
            case .tooManyAttempts: "Trop de codes erronés. Réessayez dans 10 minutes."
            case .signedOut: "Cet iPhone n'est plus connecté à votre compte. Reconnectez-vous, puis réessayez."
            case .offline: "Connexion au serveur impossible. Vérifiez l'accès internet."
            }
        }

        /// 400 is the server's answer to a code that is no longer waiting (approved, refused or expired meanwhile).
        init(status: Int) {
            switch status {
            case 400, 404: self = .unknownCode
            case 429: self = .tooManyAttempts
            case 401: self = .signedOut
            default: self = .offline
            }
        }
    }

    /// Keeps the first four digits of what was typed or pasted (« PLAID-4821 », « 48 21 »).
    static func digits(from typed: String) -> String {
        String(typed.filter { $0.isASCII && $0.isNumber }.prefix(4))
    }

    static func code(fromDigits digits: String) -> String? {
        digits.count == 4 && digits.allSatisfy { $0.isASCII && $0.isNumber } ? "PLAID-\(digits)" : nil
    }

    /// The code inside the Apple TV's QR (`https://<portal>/pair?code=PLAID-4821`). Any other QR is ignored: the
    /// scanned address is never opened, and a code is only taken from the portal this app talks to.
    static func code(fromScanned payload: String, portalHost: String) -> String? {
        guard let parts = URLComponents(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "https", parts.host?.lowercased() == portalHost.lowercased(), parts.path == "/pair",
              let code = parts.queryItems?.first(where: { $0.name == "code" })?.value,
              code.hasPrefix("PLAID-") else { return nil }
        return self.code(fromDigits: String(code.dropFirst("PLAID-".count)))
    }

    /// Devices an approval will sign out: the plan counts Apple TV, iPhone and iPad together, and the server signs
    /// the least recently used ones out to make room for the new screen (ADR 0036). Said before approving.
    /// Counts as the server does, on the stored kind: `isBrowser` guesses from names and takes an iPhone for a browser.
    static func signedOutByApproval(devices: [DeviceSession], limit: Int?) -> [DeviceSession] {
        guard let limit else { return [] }
        let apple = devices.filter { ($0.kind ?? "tv").lowercased() != "browser" }.sorted { ($0.lastSeenAtMs ?? 0) < ($1.lastSeenAtMs ?? 0) }
        return Array(apple.prefix(max(0, apple.count + 1 - limit)))
    }

    static func signedOutWarning(_ devices: [DeviceSession], limit: Int?) -> String? {
        guard let limit, !devices.isEmpty else { return nil }
        let names = devices.map { $0.isCurrent ? "cet appareil" : "« \($0.name) »" }.joined(separator: ", ")
        let allowance = limit == 1 ? "1 appareil Apple" : "\(limit) appareils Apple"
        return "Votre offre autorise \(allowance) : approuver déconnectera \(names)."
    }

    /// What the Apple TV says when its code ends, from the poll's `reason`.
    static func screenMessage(expiredReason: String?) -> String {
        expiredReason == "denied"
            ? "La connexion a été refusée depuis l'iPhone. Générez un nouveau code pour réessayer."
            : "Le code a expiré. Veuillez en générer un nouveau."
    }
}

/// The account calls the approval screen needs; `AuthService` in the app, a stub in tests.
@MainActor
protocol PairingApproving {
    /// Name of the screen waiting behind `code`. Throws `PairingApproval.Failure`.
    func pairingDeviceName(code: String) async throws -> String
    func answerPairing(code: String, approve: Bool) async throws
}

/// « Connecter une Apple TV » on iPhone: type or scan the code, see which screen asks, approve or refuse.
@Observable @MainActor
final class PairTVModel {
    enum Phase: Equatable {
        case entry
        case looking
        case confirming(deviceName: String)
        case answering(deviceName: String)
        case approved(deviceName: String)
        case refused(deviceName: String)
    }

    private(set) var phase = Phase.entry
    private(set) var failure: PairingApproval.Failure?
    /// The four digits being typed; setting the fourth looks the code up.
    var digits = "" {
        didSet {
            let clean = PairingApproval.digits(from: digits)
            if clean != digits { digits = clean; return }
            guard digits != oldValue else { return }
            failure = nil
            if let code = PairingApproval.code(fromDigits: digits), phase == .entry {
                Task { await lookUp(code) }
            }
        }
    }

    private let service: PairingApproving
    private let portalHost: String
    private var code: String?

    init(service: PairingApproving, portalHost: String) {
        self.service = service
        self.portalHost = portalHost
    }

    /// A QR was read. Returns false when it is not an Apple TV pairing code, so the scanner keeps looking.
    @discardableResult
    func scanned(_ payload: String) async -> Bool {
        guard phase == .entry, let code = PairingApproval.code(fromScanned: payload, portalHost: portalHost) else { return false }
        await lookUp(code)
        return true
    }

    func lookUp(_ code: String) async {
        phase = .looking
        failure = nil
        do {
            let deviceName = try await service.pairingDeviceName(code: code)
            self.code = code
            phase = .confirming(deviceName: deviceName)
        } catch {
            fail(error)
        }
    }

    func approve() async { await answer(approve: true) }
    func refuse() async { await answer(approve: false) }

    /// Back to the empty code field, to connect another screen or after a refusal.
    func startOver() {
        code = nil
        failure = nil
        phase = .entry
        digits = ""
    }

    private func answer(approve: Bool) async {
        guard case .confirming(let deviceName) = phase, let code else { return }
        phase = .answering(deviceName: deviceName)
        do {
            try await service.answerPairing(code: code, approve: approve)
            phase = approve ? .approved(deviceName: deviceName) : .refused(deviceName: deviceName)
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        code = nil
        phase = .entry
        digits = ""
        failure = error as? PairingApproval.Failure ?? .offline
    }
}
