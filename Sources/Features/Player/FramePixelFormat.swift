import Foundation

/// The pixel layout libVLC is asked for when its pictures go to an Apple display layer (ADR 0094).
enum FramePixelFormat: Equatable {
    /// Eight bits, two planes: what the hardware decoder's pictures convert to most cheaply.
    case nv12
    /// Ten bits, two planes: an HDR film keeps its depth.
    case p010
    /// Eight-bit BGRA, one plane: what an iPhone's decoder gives libVLC for a ten-bit film, taken as it comes.
    case bgra

    /// libVLC's name for the layout.
    var chroma: String {
        switch self {
        case .nv12: "NV12"
        case .p010: "P010"
        case .bgra: "BGRA"
        }
    }

    var planes: Int { self == .bgra ? 1 : 2 }

    /// How an HDR film's numbers are to be read; a film in standard range has none.
    enum HDRTransfer: Equatable {
        case pq, hlg

        /// - Parameter matroska: the video track's TransferCharacteristics (ISO 23001-8).
        init?(matroska: UInt64) {
            switch matroska {
            case 16: self = .pq
            case 18: self = .hlg
            default: return nil
            }
        }
    }

    /// - Parameter chroma: libVLC's fourCC for the decoder's pictures, such as `CVPN`, `I420`, `CVPP` or `I0AL`.
    static func matching(chroma: String) -> FramePixelFormat {
        if chroma == "CVPP" || chroma == "P010" { return .p010 }
        if chroma == "CVPB" || chroma == "BGRA" { return .bgra }
        // Planar layouts name their depth in the third letter: `I0AL` is 4:2:0, ten bits (A), little endian.
        let letters = Array(chroma)
        let isDeepPlanar = letters.count == 4 && letters[0] == "I" && "ACF".contains(letters[2]) && "LB".contains(letters[3])
        return isDeepPlanar ? .p010 : .nv12
    }
}
