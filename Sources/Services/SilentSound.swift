import Foundation

/// Sound that says nothing, for `CastKeepAlive` (ADR 0060).
public enum SilentSound {
    /// One channel of 16-bit PCM zeros in a WAV container.
    public static func wav(seconds: Int, sampleRate: UInt32 = 8000) -> Data {
        let bytesPerSample: UInt32 = 2
        let soundSize = UInt32(seconds) * sampleRate * bytesPerSample
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + soundSize)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16)) // size of the format block
        append(UInt16(1)) // PCM
        append(UInt16(1)) // channels
        append(sampleRate)
        append(sampleRate * bytesPerSample) // bytes a second
        append(UInt16(bytesPerSample)) // bytes a frame
        append(UInt16(bytesPerSample * 8)) // bits a sample
        data.append(contentsOf: Array("data".utf8))
        append(soundSize)
        data.append(Data(count: Int(soundSize)))
        return data
    }
}
