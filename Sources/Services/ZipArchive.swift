import Compression
import Foundation

/// The files of a ZIP archive, read whole: enough for a Letterboxd export (ADR 0047), not a general unzip.
/// shortcut: no ZIP64 and no encryption, upgrade when an archive over 4 GB or a protected one must be read.
enum ZipArchive {
    /// Each stored or deflated file by its path in the archive. Nil when `data` is not a ZIP archive.
    static func files(in data: Data) -> [String: Data]? {
        let bytes = [UInt8](data)
        guard let end = endOfCentralDirectory(bytes) else { return nil }
        let count = Int(bytes.u16(end + 10))
        var offset = Int(bytes.u32(end + 16))
        var files: [String: Data] = [:]
        for _ in 0..<count {
            guard offset + 46 <= bytes.count, bytes.u32(offset) == 0x0201_4b50 else { return nil }
            let method = bytes.u16(offset + 10)
            let compressedSize = Int(bytes.u32(offset + 20)), size = Int(bytes.u32(offset + 24))
            let nameLength = Int(bytes.u16(offset + 28))
            let extraLength = Int(bytes.u16(offset + 30)), commentLength = Int(bytes.u16(offset + 32))
            let local = Int(bytes.u32(offset + 42))
            guard offset + 46 + nameLength <= bytes.count else { return nil }
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            offset += 46 + nameLength + extraLength + commentLength
            guard !name.hasSuffix("/"), local + 30 <= bytes.count, bytes.u32(local) == 0x0403_4b50 else { continue }
            // The local header's own name and extra field may differ in length from the central directory's.
            let start = local + 30 + Int(bytes.u16(local + 26)) + Int(bytes.u16(local + 28))
            guard start + compressedSize <= bytes.count else { continue }
            let stored = Data(bytes[start..<(start + compressedSize)])
            switch method {
            case 0: files[name] = stored
            case 8: files[name] = inflate(stored, size: size)
            default: continue
            }
        }
        return files
    }

    private static func endOfCentralDirectory(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        // The record ends the file, followed only by a comment of up to 64 KB.
        let lowest = max(0, bytes.count - 22 - 65_535)
        return stride(from: bytes.count - 22, through: lowest, by: -1).first { bytes.u32($0) == 0x0605_4b50 }
    }

    /// Raw DEFLATE (`COMPRESSION_ZLIB` is raw DEFLATE, without the zlib header).
    private static func inflate(_ data: Data, size: Int) -> Data? {
        guard size > 0, !data.isEmpty else { return size == 0 ? Data() : nil }
        var output = [UInt8](repeating: 0, count: size)
        let written = data.withUnsafeBytes { source in
            compression_decode_buffer(&output, size, source.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                      nil, COMPRESSION_ZLIB)
        }
        return written == size ? Data(output) : nil
    }
}

private extension [UInt8] {
    func u16(_ at: Int) -> UInt16 { UInt16(self[at]) | UInt16(self[at + 1]) << 8 }
    func u32(_ at: Int) -> UInt32 { UInt32(u16(at)) | UInt32(u16(at + 2)) << 16 }
}
