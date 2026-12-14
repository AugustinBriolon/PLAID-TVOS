import AVFoundation
import CoreMedia
import Darwin
import MobileVLCKit
import os
import UIKit

/// libVLC's pictures drawn into an `AVSampleBufferDisplayLayer` instead of its own view: the only kind of layer the
/// system Picture in Picture window takes from a player that is not AVPlayer (ADR 0094).
///
/// libVLC copies each decoded picture into a `CVPixelBuffer` from a pool and hands it back at its display time: it is
/// enqueued at once, libVLC keeps the clock. Subtitles, text or pictures, are blended in by libVLC's video output.
final class VLCFrameSink: @unchecked Sendable {
    /// The view the player shows; its layer is the one Picture in Picture takes.
    @MainActor let view = SampleBufferView()
    private let layer: AVSampleBufferDisplayLayer
    /// How an HDR film's ten-bit pictures are to be read; nil for a film in standard range.
    /// Written by the player before the film opens, read by libVLC's thread for each picture.
    var hdrTransfer: FramePixelFormat.HDRTransfer? {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
    private let state = OSAllocatedUnfairLock<FramePixelFormat.HDRTransfer?>(initialState: nil)

    // Below: libVLC's video output thread only.
    private var pool: CVPixelBufferPool?
    private var description: CMVideoFormatDescription?
    private var format = FramePixelFormat.nv12
    private(set) var crop: FramePixelFormat.Crop?
    private var handle: UnsafeMutableRawPointer?
    /// The picture libVLC filled and has not shown yet.
    private var pending: Unmanaged<Frame>?
    /// Pictures shown and refused by the layer, and what libVLC decodes into: read by the debug probe.
    private(set) var shownFrames = 0
    private(set) var failedFrames = 0
    private(set) var sourceChroma = ""

    private final class Frame {
        let buffer: CVPixelBuffer
        init(buffer: CVPixelBuffer) { self.buffer = buffer }
    }

    @MainActor
    init() {
        layer = view.displayLayer
        layer.videoGravity = .resizeAspect
    }

    var displayLayer: AVSampleBufferDisplayLayer { layer }

    /// Routes `player`'s pictures here; before playback starts (libVLC picks its video output when the film opens).
    /// False when this libVLC build lacks the callbacks: the player then draws into a view of its own.
    func install(on player: VLCMediaPlayer) -> Bool {
        guard let handle = Self.mediaPlayerHandle(player),
              let setCallbacks = Self.symbol("libvlc_video_set_callbacks", as: SetCallbacks.self),
              let setFormat = Self.symbol("libvlc_video_set_format_callbacks", as: SetFormatCallbacks.self)
        else { return false }
        self.handle = handle
        let opaque = Unmanaged.passUnretained(self).toOpaque()
        setCallbacks(handle, Self.lock, Self.unlock, Self.display, opaque)
        setFormat(handle, Self.setup, Self.cleanup)
        return true
    }

    // MARK: - libVLC callbacks

    private typealias Lock = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer?
    private typealias Unlock = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafePointer<UnsafeMutableRawPointer?>?) -> Void
    private typealias Display = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias Setup = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer?>?, UnsafeMutablePointer<CChar>?,
                                              UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?,
                                              UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> UInt32
    private typealias Cleanup = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias SetCallbacks = @convention(c) (UnsafeMutableRawPointer, Lock?, Unlock?, Display?, UnsafeMutableRawPointer?) -> Void
    private typealias GetSize = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>) -> Int32
    private typealias SetFormatCallbacks = @convention(c) (UnsafeMutableRawPointer, Setup?, Cleanup?) -> Void

    private static func sink(_ opaque: UnsafeMutableRawPointer?) -> VLCFrameSink? {
        opaque.map { Unmanaged<VLCFrameSink>.fromOpaque($0).takeUnretainedValue() }
    }

    /// libVLC says what the decoder gives; this answers with the layout it wants, at the film's size.
    private static let setup: Setup = { opaque, chroma, width, height, pitches, lines in
        guard let sink = sink(opaque?.pointee), let chroma, let width, let height, let pitches, let lines else { return 0 }
        let source = String(decoding: (0..<4).map { UInt8(bitPattern: chroma[$0]) }, as: UTF8.self)
        let format = FramePixelFormat.matching(chroma: source)
        for (index, byte) in format.chroma.utf8.enumerated() { chroma[index] = CChar(bitPattern: byte) }
        guard let sample = sink.makePool(format, width: Int(width.pointee), height: Int(height.pointee)) else { return 0 }
        sink.sourceChroma = source
        sink.crop = sink.filmCrop(codedWidth: Int(width.pointee), codedHeight: Int(height.pointee))
        if format.planes == 1 {
            pitches[0] = UInt32(CVPixelBufferGetBytesPerRow(sample))
            lines[0] = UInt32(CVPixelBufferGetHeight(sample))
        } else {
            for plane in 0..<format.planes {
                pitches[plane] = UInt32(CVPixelBufferGetBytesPerRowOfPlane(sample, plane))
                lines[plane] = UInt32(CVPixelBufferGetHeightOfPlane(sample, plane))
            }
        }
        return 3
    }

    private static let cleanup: Cleanup = { opaque in
        guard let sink = sink(opaque) else { return }
        sink.pending?.release()
        (sink.pending, sink.pool, sink.description) = (nil, nil, nil)
    }

    private static let lock: Lock = { opaque, planes in
        guard let sink = sink(opaque), let pool = sink.pool, let planes else { return nil }
        // A picture libVLC filled and then dropped is never shown: it goes back to the pool here.
        sink.pending?.release()
        sink.pending = nil
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        if sink.format.planes == 1 {
            planes[0] = CVPixelBufferGetBaseAddress(buffer)
        } else {
            planes[0] = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)
            planes[1] = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)
        }
        let frame = Unmanaged.passRetained(Frame(buffer: buffer))
        sink.pending = frame
        return frame.toOpaque()
    }

    /// libVLC has filled the picture. It calls this before `display`, so the picture must outlive it.
    private static let unlock: Unlock = { opaque, picture, _ in
        guard let picture else { return }
        let buffer = Unmanaged<Frame>.fromOpaque(picture).takeUnretainedValue().buffer
        sink(opaque)?.blackenPadding(of: buffer)
        CVPixelBufferUnlockBaseAddress(buffer, [])
    }

    private static let display: Display = { opaque, picture in
        guard let sink = sink(opaque), let picture, sink.pending?.toOpaque() == picture else { return }
        let frame = Unmanaged<Frame>.fromOpaque(picture).takeRetainedValue()
        sink.pending = nil
        sink.enqueue(frame.buffer)
    }

    // MARK: - Pictures

    private func makePool(_ format: FramePixelFormat, width: Int, height: Int) -> CVPixelBuffer? {
        let pixels = switch format {
        case .nv12: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        case .p010: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        case .bgra: kCVPixelFormatType_32BGRA
        }
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: pixels,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferBytesPerRowAlignmentKey as String: 64,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        var sample: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &sample) == kCVReturnSuccess else { return nil }
        (self.pool, self.format, description) = (pool, format, nil)
        return sample
    }

    /// libVLC hands the decoder's padded size to `setup`; the film's own size is on the track.
    private func filmCrop(codedWidth: Int, codedHeight: Int) -> FramePixelFormat.Crop? {
        var (width, height) = (UInt32(0), UInt32(0))
        guard let handle, let size = Self.symbol("libvlc_video_get_size", as: GetSize.self),
              size(handle, 0, &width, &height) == 0 else { return nil }
        return FramePixelFormat.crop(visibleWidth: Int(width), visibleHeight: Int(height),
                                     codedWidth: codedWidth, codedHeight: codedHeight)
    }

    /// libVLC copies the decoder's empty rows under the film, and an iPhone's layer shows them whatever the clean
    /// aperture says: at zero they are a green line, so they are made black once libVLC has filled the picture.
    /// shortcut: rows only; padding columns (a width that is no multiple of 16) stay, fill them if such a film shows up.
    private func blackenPadding(of buffer: CVPixelBuffer) {
        guard let crop, format != .bgra else { return }
        let deep = format == .p010
        for (plane, firstRow, black) in [(0, crop.height, deep ? [0, 0x10, 0, 0x10] : [16, 16, 16, 16]),
                                         (1, (crop.height + 1) / 2, deep ? [0, 0x80, 0, 0x80] : [128, 128, 128, 128])] as [(Int, Int, [UInt8])] {
            let rows = CVPixelBufferGetHeightOfPlane(buffer, plane) - firstRow
            let pitch = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            guard rows > 0, let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { continue }
            memset_pattern4(base + firstRow * pitch, black, rows * pitch)
        }
    }

    /// Says which part of the picture is film and how its numbers are to be read. Untagged, the system shows the
    /// decoder's padding and takes the numbers for standard range.
    private func tag(_ buffer: CVPixelBuffer) {
        if let crop {
            let aperture: [CFString: Any] = [
                kCVImageBufferCleanApertureWidthKey: crop.width, kCVImageBufferCleanApertureHeightKey: crop.height,
                kCVImageBufferCleanApertureHorizontalOffsetKey: crop.horizontalOffset,
                kCVImageBufferCleanApertureVerticalOffsetKey: crop.verticalOffset,
            ]
            CVBufferSetAttachment(buffer, kCVImageBufferCleanApertureKey, aperture as CFDictionary, .shouldPropagate)
        }
        guard format != .nv12, let transfer = hdrTransfer else { return }
        let function = transfer == .pq ? kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ : kCVImageBufferTransferFunction_ITU_R_2100_HLG
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, function, .shouldPropagate)
        if format == .p010 {
            CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020, .shouldPropagate)
        }
    }

    private func enqueue(_ buffer: CVPixelBuffer) {
        tag(buffer)
        if description.map({ !CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: buffer) }) ?? true {
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &description)
        }
        guard let description else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: description,
                                                 sampleTiming: &timing, sampleBufferOut: &sample)
        guard let sample else { failedFrames += 1; return }
        // libVLC already waited for the picture's time: show it now.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed {
            failedFrames += 1
            renderer.flush()
        }
        renderer.enqueue(sample)
        shownFrames += 1
    }

    // MARK: - libVLC access

    /// VLCKit 3 keeps the `libvlc_media_player_t` behind a getter its headers leave out, and libVLC's C functions out
    /// of its module: both are reached at run time. They are libVLC's public API, not Apple's.
    /// shortcut: VLCKit 4 has its own Picture in Picture; move there with it.
    private static func mediaPlayerHandle(_ player: VLCMediaPlayer) -> UnsafeMutableRawPointer? {
        let selector = NSSelectorFromString("libVLCMediaPlayer")
        guard player.responds(to: selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UnsafeMutableRawPointer?
        return unsafeBitCast(player.method(for: selector), to: Getter.self)(player, selector)
    }

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil } // RTLD_DEFAULT
        return unsafeBitCast(address, to: type)
    }
}

/// A view whose layer is an `AVSampleBufferDisplayLayer`.
final class SampleBufferView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}
