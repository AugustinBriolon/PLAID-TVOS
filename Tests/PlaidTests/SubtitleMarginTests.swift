import Testing
@testable import Plaid

@MainActor
struct SubtitleMarginTests {
    /// A VLCKit update that stops exporting these symbols would silently leave subtitles under the controls.
    @Test func libVLCExportsWhatTheLiftNeeds() {
        #expect(SubtitleMargin.isAvailable)
    }

    /// Before any video output exists the margin goes on the media player itself, for outputs to inherit.
    @Test func liftingBeforePlaybackIsHarmless() {
        let engine = VLCPlayerEngine()
        engine.liftSubtitles(by: 170)
        engine.liftSubtitles(by: 0)
    }
}
