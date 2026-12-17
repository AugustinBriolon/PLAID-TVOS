import Foundation

/// The display order an HEVC encoder writes in each picture, as `H264PictureOrder` reads H.264's. In a Matroska film
/// libVLC shows each keyframe about five frames early (0.209 s measured, 2026-12-17): one picture of the future every
/// few seconds, and the sound late on the rest.
/// Only the common case is read: one SPS and one PPS, and the first slice of each picture.
public struct HEVCPictureOrder: PictureOrder {
    private let lengthSize: Int
    private let log2MaxOrderLSB: Int
    private let separateColourPlane: Bool
    private let hasOutputFlag: Bool
    private let extraSliceBits: Int
    private var previousMSB = 0
    private var previousLSB = 0
    private var hasStarted = false

    private static let spsType: UInt8 = 33
    private static let ppsType: UInt8 = 34

    /// - Parameter hvcC: the `hvcC` box's payload (an MP4 sample entry's decoder configuration).
    public init?(hvcC: Data) {
        let bytes = [UInt8](hvcC)
        guard bytes.count > 23, let spsUnit = Self.parameterSet(Self.spsType, in: bytes), let ppsUnit = Self.parameterSet(Self.ppsType, in: bytes) else { return nil }
        var sps = BitReader(rbsp: spsUnit)
        _ = sps.bits(4) // sps_video_parameter_set_id
        guard let subLayers = sps.bits(3) else { return nil }
        _ = sps.bits(1) // sps_temporal_id_nesting_flag
        sps.skipProfileTierLevel(subLayers: subLayers)
        _ = sps.golomb() // sps_seq_parameter_set_id
        let separate = sps.golomb() == 3 && sps.bits(1) == 1
        _ = sps.golomb() // pic_width_in_luma_samples
        _ = sps.golomb() // pic_height_in_luma_samples
        if sps.bits(1) == 1 { for _ in 0..<4 { _ = sps.golomb() } } // conformance window
        _ = sps.golomb() // bit_depth_luma_minus8
        _ = sps.golomb() // bit_depth_chroma_minus8
        guard let orderLSB = sps.golomb(), orderLSB <= 12 else { return nil }
        var pps = BitReader(rbsp: ppsUnit)
        _ = pps.golomb() // pps_pic_parameter_set_id
        _ = pps.golomb() // pps_seq_parameter_set_id
        _ = pps.bits(1) // dependent_slice_segments_enabled_flag
        guard let outputFlag = pps.bits(1), let extraBits = pps.bits(3) else { return nil }
        lengthSize = Int(bytes[21] & 0x3) + 1
        (log2MaxOrderLSB, separateColourPlane, hasOutputFlag, extraSliceBits) = (orderLSB + 4, separate, outputFlag == 1, extraBits)
    }

    /// The first parameter set of that type in the box's arrays, after its two header bytes.
    private static func parameterSet(_ type: UInt8, in bytes: [UInt8]) -> [UInt8]? {
        var offset = 23
        for _ in 0..<bytes[22] {
            guard offset + 3 <= bytes.count else { return nil }
            let found = bytes[offset] & 0x3F
            let count = Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2])
            offset += 3
            for _ in 0..<count {
                guard offset + 2 <= bytes.count else { return nil }
                let length = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
                guard offset + 2 + length <= bytes.count else { return nil }
                if found == type, length > 2 { return Array(bytes[(offset + 4)..<(offset + 2 + length)]) }
                offset += 2 + length
            }
        }
        return nil
    }

    public mutating func order(of sample: Data) -> (Int, isIDR: Bool)? {
        let bytes = [UInt8](sample)
        var offset = 0
        while offset + lengthSize < bytes.count {
            let length = bytes[offset..<(offset + lengthSize)].reduce(0) { $0 << 8 | Int($1) }
            let start = offset + lengthSize
            offset = start + length
            guard length > 2, offset <= bytes.count else { return nil }
            let type = Int(bytes[start] >> 1) & 0x3F
            guard type < 32 else { continue }
            var slice = BitReader(rbsp: Array(bytes[(start + 2)..<min(offset, start + 2 + 64)]))
            guard slice.bits(1) == 1 else { return nil } // first_slice_segment_in_pic_flag
            if 16...23 ~= type { _ = slice.bits(1) } // no_output_of_prior_pics_flag
            _ = slice.golomb() // slice_pic_parameter_set_id
            _ = slice.bits(extraSliceBits)
            _ = slice.golomb() // slice_type
            if hasOutputFlag { _ = slice.bits(1) }
            if separateColourPlane { _ = slice.bits(2) }
            let isIDR = type == 19 || type == 20
            guard let lsb = isIDR ? 0 : slice.bits(log2MaxOrderLSB) else { return nil }
            let restarts = 16...20 ~= type || !hasStarted // BLA and IDR pictures
            hasStarted = true
            return (count(lsb: lsb, restarts: restarts, isReference: Self.isReference(type, temporalID: Int(bytes[start + 1] & 0x7) - 1)), restarts)
        }
        return nil
    }

    /// H.265 8.3.1: the next counts follow a picture of the lowest layer others may refer to, not a leading one.
    private static func isReference(_ type: Int, temporalID: Int) -> Bool {
        temporalID == 0 && !(6...9 ~= type) && !(type <= 14 && type % 2 == 0)
    }

    mutating func count(lsb: Int, restarts: Bool, isReference: Bool) -> Int {
        let maxLSB = 1 << log2MaxOrderLSB
        var msb = restarts ? 0 : previousMSB
        if !restarts {
            if lsb < previousLSB && previousLSB - lsb >= maxLSB / 2 { msb += maxLSB }
            else if lsb > previousLSB && lsb - previousLSB > maxLSB / 2 { msb -= maxLSB }
        }
        if isReference { (previousMSB, previousLSB) = (msb, lsb) }
        return msb + lsb
    }
}

private extension BitReader {
    mutating func skipProfileTierLevel(subLayers: Int) {
        _ = bits(88) // general profile
        _ = bits(8) // general_level_idc
        guard subLayers > 0 else { return }
        let present = (0..<subLayers).map { _ in (profile: bits(1) == 1, level: bits(1) == 1) }
        _ = bits(2 * (8 - subLayers))
        for layer in present {
            if layer.profile { _ = bits(88) }
            if layer.level { _ = bits(8) }
        }
    }
}
