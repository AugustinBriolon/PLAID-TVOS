import AVFoundation
import Testing
@testable import Plaid

struct SilentSoundTests {
    @Test func applesPlayerReadsItAsOneSecondOfSound() throws {
        let player = try AVAudioPlayer(data: SilentSound.wav(seconds: 1))
        #expect(abs(player.duration - 1) < 0.01)
        #expect(player.numberOfChannels == 1)
    }
}
