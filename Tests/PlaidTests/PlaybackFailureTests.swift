import Foundation
import Testing
@testable import Plaid

struct PlaybackFailureTests {
    private let link = StreamItem(name: "A", title: "1080p", url: "https://cdn.example/a.mkv")
    private let refusal = StreamItem(name: "[RD] Test", title: "Unexpected provider response")
    private let torrent = StreamItem(name: "T", title: "1080p", infoHash: "abc")

    @Test func anEmptyLookupNamesItsRealCause() {
        #expect(PlaybackFailure.noCandidates(StreamLookup(streams: []), extensionCount: 0) == .noExtension)
        #expect(PlaybackFailure.noCandidates(StreamLookup(streams: []), extensionCount: 2) == .nothingFound)
        // Every extension unreachable for lack of network is the network, not the extensions.
        let offline = StreamLookup(streams: [], failures: ["a.example": .offline, "b.example": .offline])
        #expect(PlaybackFailure.noCandidates(offline, extensionCount: 2) == .offline)
        let down = StreamLookup(streams: [], failures: ["b.example": .timeout, "a.example": .http(500)])
        #expect(PlaybackFailure.noCandidates(down, extensionCount: 2) == .extensionsDown(["a.example", "b.example"]))
        // One extension down while another answered with nothing playable: the answer wins.
        let mixed = StreamLookup(streams: [torrent], failures: ["b.example": .timeout])
        #expect(PlaybackFailure.noCandidates(mixed, extensionCount: 2) == .unsupported)
    }

    @Test func aProviderMessageIsShownWithTheSharedAccountHint() {
        let failure = PlaybackFailure.noCandidates(StreamLookup(streams: [refusal]), extensionCount: 1)
        #expect(failure == .providerRefused("Unexpected provider response"))
        #expect(failure.message.contains("« Unexpected provider response »"))
        #expect(failure.message.contains("chaque profil sa propre extension"))
        #expect(failure.code == "notice")
    }

    @Test func aDebridNotReadyClipIsNeverTheTitle() {
        // The minute-long clip a debrid service plays while it fetches the file.
        #expect(PlaybackWatchdog.isPlaceholder(duration: 62, runtime: nil))
        #expect(PlaybackWatchdog.isPlaceholder(duration: 62, runtime: 2700))
        // Five minutes for a 45-minute episode is not the episode; a short episode of its own length is.
        #expect(PlaybackWatchdog.isPlaceholder(duration: 300, runtime: 2700))
        #expect(!PlaybackWatchdog.isPlaceholder(duration: 660, runtime: 720))
        #expect(!PlaybackWatchdog.isPlaceholder(duration: 2580, runtime: 2700))
        // Length not known yet, or no runtime to compare with.
        #expect(!PlaybackWatchdog.isPlaceholder(duration: 0, runtime: 2700))
        #expect(!PlaybackWatchdog.isPlaceholder(duration: 300, runtime: nil))
        #expect(PlaybackWatchdog.runtimeSeconds("45 min") == 2700)
        #expect(PlaybackWatchdog.runtimeSeconds("1h30") == nil)
        #expect(PlaybackWatchdog.runtimeSeconds(nil) == nil)
        #expect(PlaybackFailure.notReady.code == "not_ready")
        #expect(PlaybackFailure.notReady.message.contains("Réessayez"))
    }

    @Test func theLastLinkTellsWhyThePlayerGaveUp() {
        #expect(PlaybackFailure.playerGaveUp(.status(403)) == .linkRefused(403))
        #expect(PlaybackFailure.playerGaveUp(.status(429)).code == "link:429")
        #expect(PlaybackFailure.playerGaveUp(.status(404)) == .linkExpired)
        #expect(PlaybackFailure.playerGaveUp(.offline) == .offline)
        // The link answers: the file itself is what this player cannot read.
        #expect(PlaybackFailure.playerGaveUp(.reachable) == .unreadable)
        #expect(PlaybackFailure.playerGaveUp(.unknown) == .unreadable)
        // It was playing when the source stopped: readable file, interrupted source. A refusal still wins.
        #expect(PlaybackFailure.playerGaveUp(.reachable, interrupted: true) == .interrupted)
        #expect(PlaybackFailure.playerGaveUp(.status(403), interrupted: true) == .linkRefused(403))
    }

    @Test func everyCodeFitsTheEventFormat() {
        let all: [PlaybackFailure] = [.noExtension, .offline, .extensionsDown(["a"]), .providerRefused("x"), .linkRefused(403),
                                      .linkExpired, .nothingFound, .unsupported, .unreadable, .interrupted]
        for failure in all {
            #expect(failure.code.wholeMatch(of: /[a-z0-9:_-]{1,24}/) != nil)
            #expect(!failure.message.isEmpty)
        }
    }

    @Test func extensionErrorsAreSorted() {
        #expect(ExtensionFailure(URLError(.notConnectedToInternet)) == .offline)
        #expect(ExtensionFailure(URLError(.timedOut)) == .timeout)
        #expect(ExtensionFailure(MediaServiceError.badStatus(502)) == .http(502))
        #expect(ExtensionFailure(URLError(.cannotParseResponse)) == .invalid)
    }

    @Test func theWatchdogDropsASourceThatNeverOpensOrFreezes() {
        var watchdog = PlaybackWatchdog()
        // Asks the link once, at 8 s, then gives the source up at 30 s.
        let verdicts = (1...PlaybackWatchdog.openingTimeout).map { _ in watchdog.opening() }
        #expect(verdicts.filter { $0 == .stalled }.count == 1)
        #expect(verdicts[PlaybackWatchdog.openingProbe - 1] == .stalled)
        #expect(verdicts.last == .giveUp)

        watchdog.reset()
        #expect(watchdog.playing(at: 10) == .fine)
        #expect(watchdog.playing(at: 11) == .fine)
        // Same second three ticks in a row: frozen, the loader shows; thirty: the next source takes over.
        for _ in 1..<PlaybackWatchdog.stallNotice { #expect(watchdog.playing(at: 11) == .fine) }
        #expect(watchdog.playing(at: 11) == .stalled)
        // Progress or a pause clears it.
        #expect(watchdog.playing(at: 12) == .fine)
        for _ in 0..<5 { _ = watchdog.playing(at: 12) }
        watchdog.paused()
        #expect(watchdog.playing(at: 12) == .fine)
        var verdict = PlaybackWatchdog.Verdict.fine
        for _ in 0..<PlaybackWatchdog.stallTimeout { verdict = watchdog.playing(at: 12) }
        #expect(verdict == .giveUp)
    }

    @Test func aFileCutLongBeforeItsEndIsNotAFinishedEpisode() {
        #expect(PlaybackWatchdog.endedEarly(currentTime: 42, duration: 120))
        #expect(!PlaybackWatchdog.endedEarly(currentTime: 118, duration: 120))
        // No duration known: nothing to compare with.
        #expect(!PlaybackWatchdog.endedEarly(currentTime: 42, duration: 0))
    }
}

struct SignOutReasonTests {
    @Test func theServerReasonChoosesTheMessage() {
        let limit = SignOutReason(response: Data(#"{"error":"Non authentifié","code":"signed_out","reason":"device_limit"}"#.utf8))
        #expect(limit == .deviceLimit)
        #expect(AuthService.signedOutMessage(for: limit).contains("limite d’appareils"))
        // A plain 401 (older server, unknown reason) keeps the general explanation.
        #expect(SignOutReason(response: Data(#"{"error":"Non authentifié"}"#.utf8)) == nil)
        #expect(SignOutReason(response: Data(#"{"reason":"later_reason"}"#.utf8)) == nil)
        #expect(AuthService.signedOutMessage(for: nil) == AuthService.signedOutMessage(for: .removed))
    }

    @Test func theNewScreenNamesTheOnesItPushedOut() {
        #expect(AuthService.signedOutByThisSignIn(["Salon"]).hasPrefix("« Salon » a été déconnecté"))
        #expect(AuthService.signedOutByThisSignIn(["Salon", "Chambre"]).hasPrefix("« Salon », « Chambre » ont été déconnectés"))
    }
}

struct LoadFailureMessageTests {
    @Test func aMissingNetworkIsSaidInOurWords() {
        #expect(LoadState.message(for: URLError(.notConnectedToInternet)).hasPrefix("Pas de connexion Internet"))
        #expect(LoadState.message(for: URLError(.timedOut)).contains("trop de temps"))
        // The id of a title could not be resolved: never « le fichier n'existe pas ».
        #expect(LoadState.message(for: URLError(.fileDoesNotExist)) == "Ce titre n’a pas pu être chargé. Réessayez.")
        #expect(LoadState.failure(URLError(.notConnectedToInternet)).isFailure)
        // Anything else keeps its own description (TMDB status errors already have a French one).
        #expect(LoadState.message(for: MediaServiceError.badStatus(503)) == "Le serveur a répondu avec l'erreur 503.")
    }
}

struct SyncMessageTests {
    @Test func thePlanIsNotABreakdown() {
        #expect(CloudSyncEngine.failureMessage(status: 402, sending: true) == "La synchronisation fait partie des formules Pro et Ultra.")
        #expect(CloudSyncEngine.failureMessage(status: 500, sending: true) == "Échec de l'envoi (500)")
        #expect(CloudSyncEngine.failureMessage(status: 500, sending: false) == "Échec du téléchargement (500)")
    }

    @Test func profilesTheAccountRefusedAreSaid() {
        #expect(CloudSyncEngine.skippedProfilesNotice(0) == nil)
        #expect(CloudSyncEngine.skippedProfilesNotice(1)?.hasPrefix("1 profil reste sur cet appareil") == true)
        #expect(CloudSyncEngine.skippedProfilesNotice(2)?.hasPrefix("2 profils restent") == true)
    }
}

struct DownloadRejectionTests {
    @Test func anErrorPageIsNotAFilm() {
        #expect(DownloadError.rejection(status: 200, contentType: "video/x-matroska") == nil)
        #expect(DownloadError.rejection(status: 206, contentType: "application/octet-stream") == nil)
        // No type announced: kept, as many file hosts send none.
        #expect(DownloadError.rejection(status: 200, contentType: nil) == nil)
        #expect(DownloadError.rejection(status: 403, contentType: "video/mp4") == .refused(403))
        #expect(DownloadError.rejection(status: 200, contentType: "text/html; charset=utf-8") == .notAVideo)
        #expect(DownloadError.rejection(status: 200, contentType: "application/json") == .notAVideo)
        #expect(DownloadError.refused(404).errorDescription == "Lien expiré. Choisissez à nouveau une source.")
    }
}
