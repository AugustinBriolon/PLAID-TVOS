import Foundation

/// Lifecycle of a screen's remote data.
enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    static func failure(_ error: Error) -> LoadState {
        .failed(message(for: error))
    }

    /// What a failed load tells the viewer. The system text for a missing network is long and, for a title whose id
    /// could not be resolved, plain wrong (« le fichier n'existe pas »): these get our own sentence.
    static func message(for error: Error) -> String {
        guard let code = (error as? URLError)?.code else { return error.localizedDescription }
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return "Pas de connexion Internet. Vérifiez le réseau, puis réessayez."
        case .timedOut:
            return "Le catalogue met trop de temps à répondre. Réessayez."
        case .fileDoesNotExist, .resourceUnavailable:
            return "Ce titre n’a pas pu être chargé. Réessayez."
        default:
            return error.localizedDescription
        }
    }
}
