import AVKit
import CoreMedia

/// Apple TV « Adapter au contenu »: asks the TV for the film's frame rate, so 23.976 fps plays without judder.
/// Always SDR: libVLC draws the picture itself in SDR, an HDR request would only wash it out.
@MainActor
enum DisplayMatch {
    /// The refresh rate to request; nil when the rate is unknown or not a film rate the TV can take.
    nonisolated static func refreshRate(for frameRate: Double?) -> Float? {
        guard let frameRate, (10...120).contains(frameRate) else { return nil }
        return Float(frameRate)
    }

    static func apply(frameRate: Double?, width: Int32 = 1920, height: Int32 = 1080, to window: UIWindow?) {
        #if os(tvOS)
        guard let manager = displayManager(window), manager.isDisplayCriteriaMatchingEnabled,
              let rate = refreshRate(for: frameRate) else { return }
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_H264, width: width, height: height,
                                       extensions: nil, formatDescriptionOut: &format)
        guard let format else { return }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
        #endif
    }

    /// Back to the TV's own mode when the player closes.
    static func reset(_ window: UIWindow?) {
        #if os(tvOS)
        displayManager(window)?.preferredDisplayCriteria = nil
        #endif
    }

    #if os(tvOS)
    /// The simulator's UIWindow lacks the AVKit category: calling it there threw « unrecognized selector ».
    private static func displayManager(_ window: UIWindow?) -> AVDisplayManager? {
        guard let window, window.responds(to: NSSelectorFromString("avDisplayManager")) else { return nil }
        return window.avDisplayManager
    }
    #endif
}
