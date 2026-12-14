import Foundation
import Observation
import Security
import UIKit

/// How this Apple TV names itself in the account's device list.
public struct DeviceIdentity: Sendable, Equatable {
    public let name: String
    public let model: String

    @MainActor public static var current: DeviceIdentity {
        DeviceIdentity(name: UIDevice.current.name, model: modelName(forIdentifier: hardwareIdentifier))
    }

    /// Values safe for HTTP headers (Latin-1). Accents are percent-encoded UTF-8.
    public var headerName: String { Self.headerValue(name) }
    public var headerModel: String { Self.headerValue(model) }

    /// « ios 1.5 (202612090900) »: lets the admin console see which build each device runs (ADR 0078).
    public static var appVersionHeader: String {
        #if os(tvOS)
        "tvos \(Report.currentAppVersion)"
        #else
        "ios \(Report.currentAppVersion)"
        #endif
    }

    /// "AppleTV14,1" and the like.
    static var hardwareIdentifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// Marketing name for the hardware identifiers tvOS 18 runs on; unknown ones are shown as they are.
    static func modelName(forIdentifier identifier: String) -> String {
        switch identifier {
        case "AppleTV5,3": "Apple TV HD"
        case "AppleTV6,2": "Apple TV 4K"
        case "AppleTV11,1": "Apple TV 4K (2e génération)"
        case "AppleTV14,1": "Apple TV 4K (3e génération)"
        case "x86_64", "arm64": "Simulateur"
        default: identifier.hasPrefix("AppleTV") ? "Apple TV" : identifier
        }
    }

    /// Percent-encode non-ASCII so Worker headers don't turn "é" into mojibake.
    static func headerValue(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: " -._~()'/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// A device signed in to the account (`GET /api/devices`).
public struct DeviceSession: Decodable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let model: String?
    /// `"tv"` or `"browser"` from the Worker; missing on older rows → treat as TV.
    public let kind: String?
    public let lastSeenAtMs: Double?
    /// Last time Plaid on this screen asked for « Lire sur… » requests (ADR 0060); nil if its build cannot receive.
    public let castSeenAtMs: Double?
    public let isCurrent: Bool

    public var lastSeen: Date? { lastSeenAtMs.map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// Prefer API `kind`, but recover pre-migration rows labeled "Navigateur web" / Mac / etc.
    public var isBrowser: Bool {
        switch (kind ?? "").lowercased() {
        case "browser": return true
        case "tv":
            // Older rows were stored as tv by default; recover obvious browser identities.
            return Self.looksLikeBrowser(name: name, model: model)
        default:
            return Self.looksLikeBrowser(name: name, model: model)
        }
    }

    /// SF Symbol for the device row (Mac browser ≠ Apple TV).
    public var systemSymbol: String {
        guard isBrowser else { return "appletv.fill" }
        let model = (model ?? "").lowercased()
        if model.contains("mac") { return "macbook" }
        if model.contains("ipad") { return "ipad" }
        if model.contains("iphone") || model.contains("ios") { return "iphone" }
        if model.contains("windows") || model.contains("pc") { return "desktopcomputer" }
        if model.contains("android") { return "smartphone" }
        return "safari"
    }

    private static func looksLikeBrowser(name: String, model: String?) -> Bool {
        let blob = "\(name) \(model ?? "")".lowercased()
        return blob.contains("navigateur")
            || blob.contains("browser")
            || blob.contains("mac")
            || blob.contains("windows")
            || blob.contains("android")
            || blob.contains("iphone")
            || blob.contains("ipad")
            || blob.range(of: #"\bpc\b"#, options: .regularExpression) != nil
    }
}

/// Service d'authentification pour Plaid sur tvOS.
/// Supporte le Device Flow (Jumelage par QR Code) et la connexion directe par identifiants (Email + Mot de passe).
@MainActor
@Observable
public final class AuthService {
    /// Under XCTest the app is only the test host: its credentials stay in memory, so a test run never reads,
    /// overwrites or signs out the real account of the device it runs on.
    public static let shared = AuthService(credentials: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        ? KeychainCredentialStorage() : InMemoryCredentialStorage())

    /// URL de base de l'API Cloudflare Worker (modifiable dans les préférences ou build)
    public var apiBaseURL: String {
        get { UserDefaults.standard.string(forKey: "plaid.apiBaseURL") ?? defaultBaseURL }
        set { UserDefaults.standard.set(newValue, forKey: "plaid.apiBaseURL") }
    }
    /// Same origin as the support site: the Pages project proxies every request to the API worker (ADR 0027).
    public let defaultBaseURL = "https://app.plaidtv.com"
    /// Host shown to users (account portal, extensions).
    public var portalHost: String { URL(string: apiBaseURL)?.host ?? apiBaseURL }

    public private(set) var token: String?
    public private(set) var accountEmail: String?
    public var isAuthenticated: Bool { token != nil }

    /// "Continuer sans compte" was chosen: the welcome screen stops offering to sign in at launch.
    public private(set) var welcomeDismissed: Bool
    /// This device was signed out from the account (web device list): the welcome screen says so, and continuing
    /// without an account starts from a blank profile. Kept across launches, or a relaunch would keep stale data.
    public private(set) var wasSignedOutRemotely = false {
        didSet { UserDefaults.standard.set(wasSignedOutRemotely, forKey: Self.signedOutRemotelyKey) }
    }
    /// Why, when the server says (ADR 0066): pushed out by the plan's device limit, or removed from the device list.
    public private(set) var signOutReason: SignOutReason?
    /// Screens this sign-in pushed out of the plan's device limit; the apps say so once, then empty it.
    public var devicesSignedOutBySignIn: [String] = []
    public var showsWelcome: Bool { !isAuthenticated && !welcomeDismissed }
    /// Called before a sign-in to another account than the one that signed this device out: the device still holds
    /// that account's profiles and lists, which must not reach the new account. `CloudSyncEngine` clears them.
    @ObservationIgnored public var willSignInToAnotherAccount: (() -> Void)?

    /// Devices signed in to the account, for Settings. Empty until `refreshDevices()`.
    public private(set) var devices: [DeviceSession] = []
    /// Household plan from the Worker (`free` until refresh).
    public private(set) var plan: PlaidPlan = .free
    public var limits: PlanLimits { PlanLimits.forPlan(plan) }

    // État de l'appairage en cours
    public private(set) var activePairingCode: String?
    public private(set) var activePairingURL: String?
    public private(set) var isPollingPairing = false
    public private(set) var pairingError: String?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    let credentials: CredentialStorage

    public init(credentials: CredentialStorage = KeychainCredentialStorage()) {
        self.credentials = credentials
        self.welcomeDismissed = UserDefaults.standard.bool(forKey: Self.welcomeDismissedKey)
        self.wasSignedOutRemotely = UserDefaults.standard.bool(forKey: Self.signedOutRemotelyKey)
        self.token = credentials.load(key: "jwt-token")
        self.accountEmail = credentials.load(key: "account-email")
        #if DEBUG
        // Store-screenshot automation: a signed-in session can be injected at launch (Debug builds only).
        if let token = UserDefaults.standard.string(forKey: "plaidDebugToken"),
           let email = UserDefaults.standard.string(forKey: "plaidDebugEmail") {
            setAuthenticated(token: token, email: email)
        }
        #endif
    }

    private static let welcomeDismissedKey = "plaid.welcomeDismissed"
    private static let signedOutRemotelyKey = "plaid.signedOutRemotely"
    private static let revokedAccountKey = "revoked-account-email"

    public func dismissWelcome() {
        welcomeDismissed = true
        wasSignedOutRemotely = false
        // The household was cleared or never had an account: guest profiles made from now on stay at a sign-in.
        credentials.delete(key: Self.revokedAccountKey)
        UserDefaults.standard.set(true, forKey: Self.welcomeDismissedKey)
    }

    /// The account rejected this device's token. Local profiles and history stay until the welcome screen's
    /// choice: signing in to the same account again merges them, signing in to another account or continuing
    /// without an account clears them (`willSignInToAnotherAccount`, `CloudSyncEngine.continueWithoutAccount`).
    public func handleRevokedSession(reason: SignOutReason? = nil) {
        signOutReason = reason
        // Kept so a sign-in to another account knows the local household is not its own.
        if let accountEmail { credentials.save(key: Self.revokedAccountKey, value: accountEmail) }
        clearCredentials()
        devices = []
        plan = .free
        wasSignedOutRemotely = true
        welcomeDismissed = false
        UserDefaults.standard.set(false, forKey: Self.welcomeDismissedKey)
    }

    public func refreshDevices() async {
        guard let token, let url = URL(string: "\(apiBaseURL)/api/devices") else { return }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let identity = DeviceIdentity.current
        req.setValue(identity.headerName, forHTTPHeaderField: "X-Device-Name")
        req.setValue(identity.headerModel, forHTTPHeaderField: "X-Device-Model")
        req.setValue("tv", forHTTPHeaderField: "X-Client-Kind")
        req.setValue(DeviceIdentity.appVersionHeader, forHTTPHeaderField: "X-App-Version")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let status = (response as? HTTPURLResponse)?.statusCode else { return }
        if status == 401 {
            handleRevokedSession(reason: SignOutReason(response: data))
            return
        }
        struct Payload: Decodable {
            let devices: [DeviceSession]
            let token: String?
            let plan: PlaidPlan?
        }
        if status == 200, let payload = try? JSONDecoder().decode(Payload.self, from: data) {
            if let newToken = payload.token {
                adoptUpgradedToken(newToken)
            }
            devices = payload.devices
            if let plan = payload.plan {
                self.plan = plan
            }
        }
    }

    // MARK: - Connexion Directe (Email + Password)

    public func login(email: String, password: String) async throws {
        guard let url = URL(string: "\(apiBaseURL)/api/auth/login") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: credentialsBody(email: email, password: password))

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if http.statusCode != 200 {
            let errorMsg = json?["error"] as? String ?? "Erreur de connexion (\(http.statusCode))"
            throw NSError(domain: "AuthService", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: errorMsg])
        }

        if let token = json?["token"] as? String, let email = json?["email"] as? String {
            setAuthenticated(token: token, email: email, signedOut: json?["signedOut"] as? [String])
        }
    }

    public func register(email: String, password: String) async throws {
        guard let url = URL(string: "\(apiBaseURL)/api/auth/register") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: credentialsBody(email: email, password: password))

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if http.statusCode != 200 {
            let errorMsg = json?["error"] as? String ?? "Erreur de création de compte (\(http.statusCode))"
            throw NSError(domain: "AuthService", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: errorMsg])
        }

        if let token = json?["token"] as? String, let email = json?["email"] as? String {
            setAuthenticated(token: token, email: email, signedOut: json?["signedOut"] as? [String])
        }
    }

    /// Credentials plus this device's name and model, so the account's device list can show it.
    private func credentialsBody(email: String, password: String) -> [String: String] {
        let device = DeviceIdentity.current
        return [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "deviceName": device.name,
            "deviceModel": device.model,
            "clientKind": "tv"
        ]
    }

    // MARK: - « Lire sur… » (ADR 0060)

    private func authorizedRequest(_ path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let token, let url = URL(string: "\(apiBaseURL)\(path)") else { throw URLError(.userAuthenticationRequired) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(DeviceIdentity.appVersionHeader, forHTTPHeaderField: "X-App-Version")
        req.httpBody = body
        return req
    }

    // MARK: - Extensions (iPhone, ADR 0027 amendment)

    /// The portal's route: the server cleans the URL and applies the plan's extension cap.
    func addonRequest(manifestURL: String, method: String) throws -> URLRequest {
        let body = try JSONSerialization.data(withJSONObject: ["manifestUrl": manifestURL])
        return try authorizedRequest("/api/account/addons", method: method, body: body)
    }

    /// Adds (`POST`) or removes (`DELETE`) an extension of the account; the server's refusal is thrown as is.
    public func changeAddon(manifestURL: String, adding: Bool) async throws {
        let request = try addonRequest(manifestURL: manifestURL, method: adding ? "POST" : "DELETE")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let fallback = adding ? "Ajout impossible (\(status))." : "Suppression impossible (\(status))."
            throw NSError(domain: "AuthService", code: status,
                          userInfo: [NSLocalizedDescriptionKey: json?["error"] as? String ?? fallback])
        }
    }

    /// The Apple TVs of the account this device can hand a title to.
    public func castTargets() async -> [CastTarget] {
        await refreshDevices()
        return CastTarget.targets(from: devices)
    }

    /// Hands `request` to `target`; returns the request id to follow its pick-up.
    public func cast(_ request: CastRequest, to target: CastTarget) async throws -> String {
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request))
        let body = try JSONSerialization.data(withJSONObject: ["targetId": target.id, "payload": payload])
        let (data, response) = try await URLSession.shared.data(for: authorizedRequest("/api/cast", method: "POST", body: body))
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let id = json?["id"] as? String else {
            throw NSError(domain: "AuthService", code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: json?["error"] as? String ?? "Envoi impossible."])
        }
        return id
    }

    /// `playing` once the screen picked the request up, `waiting` before, `expired` after two minutes; then whether
    /// it really started (ADR 0084).
    public func castStatus(_ id: String) async -> CastStatus {
        guard let req = try? authorizedRequest("/api/cast/status?id=\(id)"),
              let (data, _) = try? await URLSession.shared.data(for: req),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return CastStatus(status: "unknown") }
        return CastStatus(status: json["status"] as? String ?? "unknown", outcome: json["outcome"] as? String,
                          message: json["message"] as? String)
    }

    /// Tells the phone that handed `id` over whether playback started (ADR 0084). Best effort: a lost answer only
    /// makes the phone wait its 45 s and close, as before.
    public func reportCastOutcome(id: String, started: Bool, message: String?) async {
        var body: [String: Any] = ["id": id, "outcome": started ? "started" : "failed"]
        if let message { body["message"] = message }
        guard let data = try? JSONSerialization.data(withJSONObject: body),
              let req = try? authorizedRequest("/api/cast/result", method: "POST", body: data) else { return }
        _ = try? await URLSession.shared.data(for: req)
    }

    /// The one request an open app repeats (ADR 0063). `stamp` changes when the plan or an extension list changed
    /// elsewhere; with `receivesCast`, also the request another screen handed to this one (ADR 0060).
    public func pulse(receivesCast: Bool) async -> (stamp: String?, cast: CastRequest?) {
        guard let req = try? authorizedRequest(receivesCast ? "/api/pulse?cast=1" : "/api/pulse"),
              let (data, response) = try? await URLSession.shared.data(for: req) else { return (nil, nil) }
        let status = (response as? HTTPURLResponse)?.statusCode
        // Signed out elsewhere: said at the next pulse, not at the account reload five minutes later.
        if status == 401 { handleRevokedSession(reason: SignOutReason(response: data)) }
        guard status == 200, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return (nil, nil) }
        let cast = (json["request"] as? [String: Any])
            .flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { try? JSONDecoder().decode(CastRequest.self, from: $0) }
        return (json["stamp"] as? String, cast)
    }

    /// What the sign-in screen says after the account signed this device out; nil otherwise. Both apps show it.
    public var signedOutMessage: String? {
        guard wasSignedOutRemotely else { return nil }
        return Self.signedOutMessage(for: signOutReason)
    }

    nonisolated static func signedOutMessage(for reason: SignOutReason?) -> String {
        switch reason {
        case .deviceLimit:
            "Un autre appareil s’est connecté et la limite d’appareils de votre formule était atteinte : celui-ci a été déconnecté. Vos profils et votre historique sont toujours là."
        case .removed, nil:
            "Il a été retiré de votre compte depuis un autre appareil. Vos profils et votre historique sont toujours là : reconnectez-vous pour les synchroniser à nouveau."
        }
    }

    /// « X a été déconnecté » after a sign-in that pushed screens out of the device limit.
    nonisolated static func signedOutByThisSignIn(_ names: [String]) -> String {
        let list = names.map { "« \($0) »" }.joined(separator: ", ")
        return "\(list) \(names.count > 1 ? "ont été déconnectés" : "a été déconnecté") : votre formule limite le nombre d’appareils connectés en même temps."
    }

    /// A step of the launch funnel counted by the Worker (ADR 0038, 0056). Raw value: the path under `/api/events/`.
    public enum AppEvent: String, Sendable {
        case paywallView = "paywall"
        case firstOpen = "first-open"
        case firstPlay = "first-play"
        case playFailed = "play-failed"
        case homeFailed = "home-failed"
        case dayActive = "day-active"
    }

    #if os(tvOS)
    public static let platform = "tvos"
    #else
    public static let platform = "ios"
    #endif

    /// Counts one event. Best effort: a lost count never bothers the viewer.
    /// `code`: a short anonymous reason ("url:-1009"), kept with the event.
    public func report(_ event: AppEvent, code: String? = nil) {
        guard let url = URL(string: "\(apiBaseURL)/api/events/\(event.rawValue)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        var body = ["platform": Self.platform, "installId": Self.installID()]
        if let code { body["code"] = code }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task.detached { _ = try? await URLSession.shared.data(for: req) }
    }

    /// A random id drawn at the first event and kept for the life of the install: the funnel counts installs, not
    /// sends (ADR 0058). Not tied to the device or the person; a reinstall draws a new one.
    public static func installID(defaults: UserDefaults = .standard) -> String {
        let key = "plaid.installId"
        if let saved = defaults.string(forKey: key) { return saved }
        let fresh = UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: key)
        return fresh
    }

    /// Counts an event the first time only on this install (first open, first playback).
    public func reportOnce(_ event: AppEvent, defaults: UserDefaults = .standard) {
        let key = "plaid.event.\(event.rawValue)"
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        report(event)
    }

    /// Counts an event at most once per local calendar day on this install (`day-active`, ADR 0096).
    public func reportDaily(_ event: AppEvent, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard Self.claimDay(for: event, now: now, defaults: defaults) else { return }
        report(event)
    }

    /// Whether `event` is not yet counted on `now`'s local day; claims the day when it is not.
    nonisolated static func claimDay(for event: AppEvent, now: Date, defaults: UserDefaults,
                                     calendar: Calendar = .current) -> Bool {
        let key = "plaid.event.\(event.rawValue).day"
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let day = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        guard defaults.string(forKey: key) != day else { return false }
        defaults.set(day, forKey: key)
        return true
    }

    /// Sends a bug report, an idea or a crash report (ADR 0055), signed in or not. Throws the server's message.
    public func send(_ report: Report, platform: String) async throws {
        guard let url = URL(string: "\(apiBaseURL)/api/reports") else { throw URLError(.badURL) }
        var filled = report
        if filled.device.isEmpty { filled.device = DeviceIdentity.current.model }
        if filled.os.isEmpty { filled.os = UIDevice.current.systemVersion }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: filled.body(platform: platform))
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw NSError(domain: "AuthService", code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: json?["error"] as? String ?? "Envoi impossible."])
        }
    }

    /// Posts a StoreKit 2 transaction JWS so the Worker can set `accounts.plan`.
    public func reportApplePurchase(jwsRepresentation: String) async throws {
        guard let token, let url = URL(string: "\(apiBaseURL)/api/billing/apple") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("tv", forHTTPHeaderField: "X-Client-Kind")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["signedTransaction": jwsRepresentation])
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status == 401 {
            handleRevokedSession()
            throw URLError(.userAuthenticationRequired)
        }
        guard status == 200 else {
            let message = json?["error"] as? String ?? "Achat non enregistré (\(status))"
            throw NSError(domain: "AuthService", code: status, userInfo: [NSLocalizedDescriptionKey: message])
        }
        if let planRaw = json?["plan"] as? String, let plan = PlaidPlan(rawValue: planRaw) {
            self.plan = plan
        }
    }

    // MARK: - Device Flow (Jumelage par QR Code)

    public func startPairingSession() async {
        stopPairingSession()
        pairingError = nil

        guard let url = URL(string: "\(apiBaseURL)/api/device/code") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // `secure`: the server returns a secret our polls must carry, so the 4 digits alone collect nothing (ADR 0066).
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["deviceName": DeviceIdentity.current.name, "secure": true])

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let code = json["code"] as? String,
                  let verifyUrl = json["verifyUrl"] as? String else {
                pairingError = "Impossible de générer le code d'appairage."
                return
            }

            self.activePairingCode = code
            self.activePairingURL = verifyUrl
            self.isPollingPairing = true
            startPolling(code: code, secret: json["pollSecret"] as? String)
        } catch {
            self.pairingError = "Connexion au serveur impossible. Vérifiez l'accès internet."
        }
    }

    public func stopPairingSession() {
        pollTask?.cancel()
        pollTask = nil
        isPollingPairing = false
        activePairingCode = nil
        activePairingURL = nil
    }

    private func startPolling(code: String, secret: String?) {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                guard let self, self.isPollingPairing else { break }

                guard let url = URL(string: "\(self.apiBaseURL)/api/device/poll") else { break }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let device = DeviceIdentity.current
                var body = ["code": code, "deviceName": device.name, "deviceModel": device.model]
                if let secret { body["secret"] = secret }
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)

                if let (data, response) = try? await URLSession.shared.data(for: req),
                   let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let status = json["status"] as? String {

                    if status == "authorized",
                       let token = json["token"] as? String,
                       let email = json["email"] as? String {
                        self.setAuthenticated(token: token, email: email, signedOut: json["signedOut"] as? [String])
                        self.stopPairingSession()
                        break
                    } else if status == "expired" {
                        self.pairingError = PairingApproval.screenMessage(expiredReason: json["reason"] as? String)
                        self.stopPairingSession()
                        break
                    }
                }
            }
        }
    }

    // MARK: - Approving a screen from this device (ADR 0098)

    /// One of `/api/device/lookup|confirm|deny`, for the account signed in here. Throws `PairingApproval.Failure`.
    private func pairingAnswer(_ route: String, code: String) async throws -> [String: Any] {
        guard let body = try? JSONSerialization.data(withJSONObject: ["code": code]),
              let request = try? authorizedRequest("/api/device/\(route)", method: "POST", body: body) else {
            throw PairingApproval.Failure.signedOut
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { throw PairingApproval.Failure.offline }
        guard status == 200 else { throw PairingApproval.Failure(status: status) }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    public func pairingDeviceName(code: String) async throws -> String {
        try await pairingAnswer("lookup", code: code)["deviceName"] as? String ?? "Apple TV"
    }

    public func answerPairing(code: String, approve: Bool) async throws {
        _ = try await pairingAnswer(approve ? "confirm" : "deny", code: code)
    }

    // MARK: - Déconnexion

    /// Signs out here and, best effort, closes this device's session so it leaves the account's device list.
    /// Callers must also clear local household data (`CloudSyncEngine.clearLocalHousehold`).
    public func logout() {
        if let token, let url = URL(string: "\(apiBaseURL)/api/auth/logout") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            Task { _ = try? await URLSession.shared.data(for: req) }
        }
        clearCredentials()
        devices = []
        plan = .free
    }

    /// Deletes the cloud account and every cascaded row (profiles, lists, progress, sessions, extensions).
    /// Callers must also clear local household data (`CloudSyncEngine.clearLocalHousehold`).
    public func deleteAccount() async throws {
        guard let token else { throw URLError(.userAuthenticationRequired) }
        guard let url = URL(string: "\(apiBaseURL)/api/auth/delete-account") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw NSError(
                domain: "AuthService",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Impossible de supprimer le compte."]
            )
        }
        clearCredentials()
        devices = []
        plan = .free
    }

    private func clearCredentials() {
        self.token = nil
        self.accountEmail = nil
        credentials.delete(key: "jwt-token")
        credentials.delete(key: "account-email")
        stopPairingSession()
    }

    func setAuthenticated(token: String, email: String, signedOut: [String]? = nil) {
        if let revoked = credentials.load(key: Self.revokedAccountKey), revoked.lowercased() != email.lowercased() {
            willSignInToAnotherAccount?()
        }
        credentials.delete(key: Self.revokedAccountKey)
        wasSignedOutRemotely = false
        signOutReason = nil
        if let signedOut, !signedOut.isEmpty {
            // After the sign-in screen has closed: an alert presented while it dismisses is dropped.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                self.devicesSignedOutBySignIn = signedOut
            }
        }
        self.token = token
        self.accountEmail = email
        credentials.save(key: "jwt-token", value: token)
        credentials.save(key: "account-email", value: email)
    }

    /// Legacy tokens (no session id) get replaced when the API mints a device session.
    public func adoptUpgradedToken(_ token: String) {
        guard !token.isEmpty, token != self.token else { return }
        self.token = token
        credentials.save(key: "jwt-token", value: token)
    }
}

/// Where the account token, e-mail and revoked-account marker live: the Keychain in the app, memory in tests,
/// so a test run never signs the real device out.
public protocol CredentialStorage: Sendable {
    func save(key: String, value: String)
    func load(key: String) -> String?
    func delete(key: String)
}

/// One generic-password item per key, UTF-8 value (the format every shipped build already reads).
public struct KeychainCredentialStorage: CredentialStorage {
    private let service: String

    public init(service: String = "com.h6245.plaid.auth") { self.service = service }

    public func save(key: String, value: String) {
        guard let data = value.data(using: .utf8) else { return }
        delete(key: key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    public func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Credentials kept for the life of the process only (test runs).
final class InMemoryCredentialStorage: CredentialStorage, @unchecked Sendable {
    var values: [String: String] = [:]

    func save(key: String, value: String) { values[key] = value }
    func load(key: String) -> String? { values[key] }
    func delete(key: String) { values[key] = nil }
}

/// Why the account signed a device out (ADR 0066). Raw values: the `reason` of the server's 401.
public enum SignOutReason: String, Sendable {
    case deviceLimit = "device_limit"
    case removed

    /// Nil for a plain 401 (older server, token never bound to a device).
    init?(response data: Data) {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let reason = json["reason"] as? String else { return nil }
        self.init(rawValue: reason)
    }
}

extension AuthService: PairingApproving {}
