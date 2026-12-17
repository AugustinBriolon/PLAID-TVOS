import Foundation

/// Reads the display order an encoder writes in each picture.
public protocol PictureOrder {
    /// The picture order count of one sample (length-prefixed NAL units) and whether the count restarts there (an IDR
    /// picture), or nil when it holds no picture slice.
    mutating func order(of sample: Data) -> (Int, isIDR: Bool)?
}

/// The display order an H.264 encoder writes in each picture (its picture order count), which tells when a
/// reordered frame is shown. libVLC loses it for films with reordered B-frames: it shows some frames two or three
/// frames late and others at the same time as their neighbour, which a TV played with the sound well ahead.
/// Only the common case is read: picture order count type 0, frame (not field) coding, one SPS and one PPS.
public struct H264PictureOrder: PictureOrder {
    private let lengthSize: Int
    private let log2MaxFrameNum: Int
    private let log2MaxOrderLSB: Int
    private let separateColourPlane: Bool
    private var previousMSB = 0
    private var previousLSB = 0

    /// - Parameter avcC: the `avcC` box's payload (an MP4 sample entry's decoder configuration).
    public init?(avcC: Data) {
        let bytes = [UInt8](avcC)
        guard bytes.count > 8, bytes[5] & 0x1F >= 1 else { return nil }
        lengthSize = Int(bytes[4] & 0x3) + 1
        let spsLength = Int(bytes[6]) << 8 | Int(bytes[7])
        guard bytes.count >= 8 + spsLength, spsLength > 4 else { return nil }
        var sps = BitReader(rbsp: Array(bytes[9..<(8 + spsLength)])) // after the NAL header byte
        guard let profile = sps.bits(8) else { return nil }
        _ = sps.bits(16) // constraint flags, level
        _ = sps.golomb() // seq_parameter_set_id
        var separate = false
        if [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135].contains(profile) {
            let chroma = sps.golomb() ?? 1
            if chroma == 3 { separate = sps.bits(1) == 1 }
            _ = sps.golomb() // bit_depth_luma_minus8
            _ = sps.golomb() // bit_depth_chroma_minus8
            _ = sps.bits(1) // qpprime_y_zero_transform_bypass_flag
            if sps.bits(1) == 1 {
                for list in 0..<(chroma == 3 ? 12 : 8) where sps.bits(1) == 1 { sps.skipScalingList(size: list < 6 ? 16 : 64) }
            }
        }
        guard let frameNum = sps.golomb(), let orderType = sps.golomb(), orderType == 0,
              let orderLSB = sps.golomb() else { return nil }
        _ = sps.golomb() // max_num_ref_frames
        _ = sps.bits(1) // gaps_in_frame_num_value_allowed_flag
        _ = sps.golomb() // pic_width_in_mbs_minus1
        _ = sps.golomb() // pic_height_in_map_units_minus1
        guard sps.bits(1) == 1 else { return nil } // frame_mbs_only_flag: fields are not handled
        (log2MaxFrameNum, log2MaxOrderLSB, separateColourPlane) = (frameNum + 4, orderLSB + 4, separate)
    }

    public mutating func order(of sample: Data) -> (Int, isIDR: Bool)? {
        let bytes = [UInt8](sample)
        var offset = 0
        while offset + lengthSize < bytes.count {
            let length = bytes[offset..<(offset + lengthSize)].reduce(0) { $0 << 8 | Int($1) }
            let start = offset + lengthSize
            offset = start + length
            guard length > 1, offset <= bytes.count else { return nil }
            let nalType = bytes[start] & 0x1F
            guard nalType == 1 || nalType == 5 else { continue }
            var slice = BitReader(rbsp: Array(bytes[(start + 1)..<min(offset, start + 1 + 64)]))
            _ = slice.golomb() // first_mb_in_slice
            _ = slice.golomb() // slice_type
            _ = slice.golomb() // pic_parameter_set_id
            if separateColourPlane { _ = slice.bits(2) }
            _ = slice.bits(log2MaxFrameNum)
            if nalType == 5 { _ = slice.golomb() } // idr_pic_id
            guard let lsb = slice.bits(log2MaxOrderLSB) else { return nil }
            return (count(lsb: lsb, isIDR: nalType == 5, isReference: bytes[start] & 0x60 != 0), nalType == 5)
        }
        return nil
    }

    /// H.264 8.2.1.1: the most significant part follows the previous reference picture's, across wraps.
    mutating func count(lsb: Int, isIDR: Bool, isReference: Bool) -> Int {
        if isIDR { (previousMSB, previousLSB) = (0, 0) }
        let maxLSB = 1 << log2MaxOrderLSB
        var msb = previousMSB
        if lsb < previousLSB && previousLSB - lsb >= maxLSB / 2 { msb += maxLSB }
        else if lsb > previousLSB && lsb - previousLSB > maxLSB / 2 { msb -= maxLSB }
        if isReference { (previousMSB, previousLSB) = (msb, lsb) }
        return msb + lsb
    }
}

/// Reads bits from an RBSP (emulation prevention bytes removed).
struct BitReader {
    private let bytes: [UInt8]
    private var position = 0

    init(rbsp escaped: [UInt8]) {
        var bytes: [UInt8] = []
        var zeros = 0
        for byte in escaped {
            if zeros >= 2 && byte == 3 { zeros = 0; continue }
            zeros = byte == 0 ? zeros + 1 : 0
            bytes.append(byte)
        }
        self.bytes = bytes
    }

    mutating func bits(_ count: Int) -> Int? {
        guard count >= 0, position + count <= bytes.count * 8 else { return nil }
        var value = 0
        for _ in 0..<count {
            value = value << 1 | Int(bytes[position / 8] >> (7 - UInt8(position % 8)) & 1)
            position += 1
        }
        return value
    }

    /// Unsigned Exp-Golomb.
    mutating func golomb() -> Int? {
        var zeros = 0
        while let bit = bits(1), bit == 0 { zeros += 1; if zeros > 31 { return nil } }
        guard let rest = bits(zeros) else { return nil }
        return (1 << zeros) - 1 + rest
    }

    mutating func skipScalingList(size: Int) {
        var last = 8, next = 8
        for _ in 0..<size where next != 0 {
            let delta = golomb().map { $0 % 2 == 1 ? ($0 + 1) / 2 : -($0 / 2) } ?? 0
            next = (last + delta + 256) % 256
            last = next == 0 ? last : next
        }
    }
}
