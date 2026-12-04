import Foundation

/// Why AirPlay video gave the picture back to the phone, as the cast diagnostic tells it (ADR 0060). The sound stays
/// on the TV in every case, so a viewer only sees « the sound, no picture ».
public enum AirPlayVideoFailure: Equatable, Sendable {
    /// The phone could not convert the film, or the first segment never came.
    case conversion(String)
    /// The Apple player refused the converted stream.
    case playerRefused(String)
    /// The stream was ready but the TV never took the picture: a speaker, or a TV that refuses the stream.
    case pictureNotTaken(afterSeconds: Int)

    public var summary: String {
        switch self {
        case .conversion(let error): "conversion failed: \(error)"
        case .playerRefused(let error): "player refused the stream: \(error)"
        case .pictureNotTaken(let seconds): "TV did not take the picture within \(seconds) s"
        }
    }
}
