import Foundation

/// Why a film sent to a TV as an HLS stream (AirPlay video, or a Chromecast) came back, as the cast diagnostic tells
/// it (ADR 0060). On AirPlay the sound stays on the TV, so a viewer only sees « the sound, no picture ».
public enum AirPlayVideoFailure: Equatable, Sendable {
    /// The phone could not convert the film, or the first segment never came.
    case conversion(String)
    /// The Apple player refused the converted stream.
    case playerRefused(String)
    /// The stream was ready but the TV never took the picture: a speaker, or a TV that refuses the stream.
    case pictureNotTaken(afterSeconds: Int)
    /// A Chromecast said no, or left: its own words.
    case receiver(String)
    /// A Chromecast's player could not play the stream: its codec or size is beyond the device.
    case refusedByTV(String)

    public var summary: String {
        switch self {
        case .conversion(let error): "conversion failed: \(error)"
        case .playerRefused(let error): "player refused the stream: \(error)"
        case .pictureNotTaken(let seconds): "TV did not take the picture within \(seconds) s"
        case .receiver(let words): "receiver: \(words)"
        case .refusedByTV(let words): "TV refused the stream: \(words)"
        }
    }
}
