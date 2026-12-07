import Foundation

/// What opening a stream link answers once the player has given up on it.
enum LinkProbe: Equatable, Sendable {
    case reachable, offline, status(Int), unknown

    /// One byte of the link: enough to tell a refusal (403) from an expired link (404) or a dead network.
    static func probe(_ url: URL) async -> LinkProbe {
        guard url.scheme != "file" else { return .reachable }
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode else { return .unknown }
            return (200..<400).contains(status) ? .reachable : .status(status)
        } catch {
            return ExtensionFailure(error) == .offline ? .offline : .unknown
        }
    }
}

/// Why « Lecture » could not start or carry on, told apart so the viewer reads the real cause and a next step
/// instead of « format non supporté ou lien expiré » for everything (ADR 0065). Pure: both apps share it.
enum PlaybackFailure: Equatable {
    case noExtension
    case offline
    /// Hosts of the extensions that did not answer.
    case extensionsDown([String])
    /// The extension answered with a message instead of a link (a provider refusing, a missing setting).
    case providerRefused(String)
    case linkRefused(Int)
    case linkExpired
    case nothingFound
    /// Sources exist but none is a direct link this app can open.
    case unsupported
    /// The links open; the player could not read the files.
    case unreadable
    /// The picture was playing, then the source stopped sending (cut or frozen) and no other source took over.
    case interrupted
    /// The source played a short clip instead of the film: a debrid service that has not fetched the file yet.
    case notReady

    /// « Lecture » found nothing to try.
    static func noCandidates(_ lookup: StreamLookup, extensionCount: Int) -> PlaybackFailure {
        guard extensionCount > 0 else { return .noExtension }
        if lookup.failures.count == extensionCount, lookup.failures.values.allSatisfy({ $0 == .offline }) { return .offline }
        if let notice = lookup.streams.first(where: \.isNotice) { return .providerRefused(noticeText(notice)) }
        if !lookup.streams.isEmpty { return .unsupported }
        return lookup.failures.isEmpty ? .nothingFound : .extensionsDown(lookup.failures.keys.sorted())
    }

    /// Every source the player tried failed: the last link says why. `interrupted`: the last one was playing
    /// when it stopped, so the file itself is readable.
    static func playerGaveUp(_ probe: LinkProbe, interrupted: Bool = false) -> PlaybackFailure {
        switch probe {
        case .offline: .offline
        case .status(404), .status(410): .linkExpired
        case .status(let code): .linkRefused(code)
        case .reachable, .unknown: interrupted ? .interrupted : .unreadable
        }
    }

    private static func noticeText(_ stream: StreamItem) -> String {
        let text = (stream.title ?? stream.description ?? stream.name ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return String(text.trimmingCharacters(in: .whitespaces).prefix(120))
    }

    /// Short anonymous reason kept with the `play_failed` event.
    var code: String {
        switch self {
        case .noExtension: "no_ext"
        case .offline: "offline"
        case .extensionsDown: "ext_down"
        case .providerRefused: "notice"
        case .linkRefused(let status): "link:\(status)"
        case .linkExpired: "expired"
        case .nothingFound: "none"
        case .unsupported: "unsupported"
        case .unreadable: "format"
        case .interrupted: "cut"
        case .notReady: "not_ready"
        }
    }

    // One provider account answers one place at a time (ADR 0062): the usual cause of a refusal in a shared household.
    private static let sharedAccountHint =
        "S’il sert sur un autre écran en même temps, donnez à chaque profil sa propre extension depuis votre espace compte."

    var message: String {
        switch self {
        case .noExtension:
            "Aucune extension active. Ajoutez-en depuis votre espace compte pour lire ce titre."
        case .offline:
            "Pas de connexion Internet. Vérifiez le réseau, puis relancez la lecture."
        case .extensionsDown(let hosts):
            "\(hosts.joined(separator: ", ")) \(hosts.count > 1 ? "ne répondent pas" : "ne répond pas"). Réessayez dans un moment."
        case .providerRefused(let text):
            "Votre fournisseur a refusé la lecture\(text.isEmpty ? "" : " : « \(text) »"). \(Self.sharedAccountHint)"
        case .linkRefused(let status):
            "Votre fournisseur a refusé le lien (code \(status)). \(Self.sharedAccountHint)"
        case .linkExpired:
            "Le lien de cette source a expiré. Relancez la lecture."
        case .nothingFound:
            "Vos extensions n’ont trouvé aucune source pour ce titre."
        case .unsupported:
            "Aucune source lisible sur cet appareil. Essayez « Choisir une source » ou une autre extension."
        case .unreadable:
            "Ce fichier n’a pas pu être lu sur cet appareil. Essayez « Choisir une source »."
        case .interrupted:
            "La source a interrompu la lecture. Votre position est gardée : relancez la lecture, ou essayez « Choisir une source »."
        case .notReady:
            "Le service de débridage n’a pas encore ce fichier. Réessayez dans quelques minutes, ou essayez « Choisir une source »."
        }
    }
}

/// Counts the seconds a player spends without making progress (ADR 0065). Pure: fed once a second by the controller.
struct PlaybackWatchdog: Equatable {
    enum Verdict: Equatable { case fine, stalled, giveUp }

    /// A source that has not shown a picture after this long is dropped for the next one.
    static let openingTimeout = 30
    /// Still opening after this long, the link is asked directly: libVLC waits on a refused link (403) for good.
    static let openingProbe = 8
    /// Frozen this long, the loader shows; `stallTimeout` later the next source takes over.
    static let stallNotice = 3
    static let stallTimeout = 30
    /// A file that ends with more than this left was cut, not finished.
    static let cutMargin: Double = 30

    private var openingSeconds = 0
    private var stalledSeconds = 0
    private var lastTime: Double = -1

    mutating func reset() { self = PlaybackWatchdog() }

    /// `.stalled` exactly once, at `openingProbe`: the moment to ask the link why it is slow.
    mutating func opening() -> Verdict {
        openingSeconds += 1
        if openingSeconds >= Self.openingTimeout { return .giveUp }
        return openingSeconds == Self.openingProbe ? .stalled : .fine
    }

    mutating func playing(at time: Double) -> Verdict {
        openingSeconds = 0
        stalledSeconds = time == lastTime ? stalledSeconds + 1 : 0
        lastTime = time
        if stalledSeconds >= Self.stallTimeout { return .giveUp }
        return stalledSeconds >= Self.stallNotice ? .stalled : .fine
    }

    /// A paused player is not frozen.
    mutating func paused() { stalledSeconds = 0 }

    static func endedEarly(currentTime: Double, duration: Double) -> Bool {
        duration > 0 && duration - currentTime > cutMargin
    }

    /// Shorter than this, a file is not an episode or a film.
    static let placeholderLength: Double = 120
    /// Shorter than this share of the title's runtime, a file is not the title.
    static let placeholderShare = 0.3

    /// A debrid service that has not fetched the file yet answers with a short clip that says so: it must never
    /// count as watched. `runtime` is the title's announced runtime in seconds, when known.
    static func isPlaceholder(duration: Double, runtime: Double?) -> Bool {
        guard duration > 0 else { return false }
        if duration < placeholderLength { return true }
        guard let runtime, runtime >= 600 else { return false }
        return duration < runtime * placeholderShare
    }

    /// Seconds in a runtime as TMDB gives it (« 45 min »).
    /// shortcut: reads only « N min », upgrade when an extension's own runtime format (« 1h30 ») reaches the player.
    static func runtimeSeconds(_ runtime: String?) -> Double? {
        guard let runtime, runtime.hasSuffix(" min"), let minutes = Int(runtime.dropLast(4)) else { return nil }
        return Double(minutes) * 60
    }
}
