import Compression
import Foundation

/// A minimal read-only ZIP reader: enough for EPUB books (stored and deflated entries, no ZIP64,
/// no encryption). Malformed input throws `ZipArchive.Failure` instead of crashing.
nonisolated struct ZipArchive: Sendable {
    nonisolated enum Failure: Error, Equatable {
        /// The data isn't a ZIP archive at all (no end-of-central-directory record).
        case notAZip
        /// A ZIP64 archive (over 4 GB or 65,535 entries), which this reader doesn't support.
        case zip64Unsupported
        /// Spanned over several disks, encrypted, or a compression method other than stored or deflate.
        case unsupported(String)
        /// The archive's structure or an entry's data is damaged.
        case malformed(String)
        /// The archive would unpack to more than the size limit.
        case tooLarge
    }

    nonisolated struct Entry: Sendable, Equatable {
        let path: String
        let method: UInt16
        let flags: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int

        var isDirectory: Bool { path.hasSuffix("/") }
        var isEncrypted: Bool { flags & 0x0001 != 0 }
    }

    /// The default limit on everything an archive may unpack to.
    static let defaultMaxUncompressedSize = 200 * 1024 * 1024

    let entries: [Entry]
    private let data: Data
    private let index: [String: Int]
    private let caseInsensitiveIndex: [String: Int]

    init(data: Data, maxUncompressedSize: Int = defaultMaxUncompressedSize) throws {
        let data = Data(data)   // zero-based indices, even for a slice
        self.data = data
        let reader = ByteReader(data: data)

        let eocd = try Self.findEndOfCentralDirectory(in: reader)
        let diskNumber = try reader.u16(eocd + 4)
        let centralDirectoryDisk = try reader.u16(eocd + 6)
        let entriesOnDisk = try reader.u16(eocd + 8)
        let totalEntries = try reader.u16(eocd + 10)
        let centralDirectorySize = try reader.u32(eocd + 12)
        let centralDirectoryOffset = try reader.u32(eocd + 16)

        if totalEntries == 0xFFFF || entriesOnDisk == 0xFFFF
            || centralDirectorySize == 0xFFFF_FFFF || centralDirectoryOffset == 0xFFFF_FFFF
            || (eocd >= 20 && (try? reader.u32(eocd - 20)) == 0x0706_4B50) {
            throw Failure.zip64Unsupported
        }
        guard diskNumber == 0, centralDirectoryDisk == 0, entriesOnDisk == totalEntries else {
            throw Failure.unsupported("multi-disk archive")
        }
        let directoryStart = Int(centralDirectoryOffset)
        let directoryEnd = directoryStart + Int(centralDirectorySize)
        guard directoryEnd <= eocd else { throw Failure.malformed("central directory out of bounds") }

        var entries: [Entry] = []
        entries.reserveCapacity(Int(totalEntries))
        var total = 0
        var offset = directoryStart
        for _ in 0..<Int(totalEntries) {
            guard offset + 46 <= directoryEnd, try reader.u32(offset) == 0x0201_4B50 else {
                throw Failure.malformed("bad central directory header")
            }
            let flags = try reader.u16(offset + 8)
            let method = try reader.u16(offset + 10)
            let compressedSize = try reader.u32(offset + 20)
            let uncompressedSize = try reader.u32(offset + 24)
            let nameLength = Int(try reader.u16(offset + 28))
            let extraLength = Int(try reader.u16(offset + 30))
            let commentLength = Int(try reader.u16(offset + 32))
            let localHeaderOffset = try reader.u32(offset + 42)
            if compressedSize == 0xFFFF_FFFF || uncompressedSize == 0xFFFF_FFFF
                || localHeaderOffset == 0xFFFF_FFFF {
                throw Failure.zip64Unsupported
            }
            let nameBytes = try reader.bytes(offset + 46, count: nameLength)
            let next = offset + 46 + nameLength + extraLength + commentLength
            guard next <= directoryEnd else { throw Failure.malformed("central directory entry out of bounds") }

            let entry = Entry(path: Self.decodeName(nameBytes),
                              method: method, flags: flags,
                              compressedSize: Int(compressedSize), uncompressedSize: Int(uncompressedSize),
                              localHeaderOffset: Int(localHeaderOffset))
            total += entry.uncompressedSize
            guard total <= maxUncompressedSize else { throw Failure.tooLarge }
            guard entry.localHeaderOffset < directoryStart,
                  entry.compressedSize <= directoryStart - entry.localHeaderOffset else {
                throw Failure.malformed("entry data out of bounds")
            }
            entries.append(entry)
            offset = next
        }

        var index: [String: Int] = [:]
        var caseInsensitiveIndex: [String: Int] = [:]
        for (position, entry) in entries.enumerated() {
            if index[entry.path] == nil { index[entry.path] = position }
            if caseInsensitiveIndex[entry.path.lowercased()] == nil {
                caseInsensitiveIndex[entry.path.lowercased()] = position
            }
        }
        self.entries = entries
        self.index = index
        self.caseInsensitiveIndex = caseInsensitiveIndex
    }

    /// The entry at `path` (exact match first, then ignoring case, which some EPUB tools get wrong).
    func entry(at path: String) -> Entry? {
        if let position = index[path] ?? caseInsensitiveIndex[path.lowercased()] { return entries[position] }
        return nil
    }

    /// The unpacked contents of the entry at `path`, or nil if there's no such entry.
    func contents(at path: String) throws -> Data? {
        guard let entry = entry(at: path) else { return nil }
        return try contents(of: entry)
    }

    func contents(of entry: Entry) throws -> Data {
        guard !entry.isEncrypted else { throw Failure.unsupported("encrypted entry") }
        let reader = ByteReader(data: data)
        let header = entry.localHeaderOffset
        guard try reader.u32(header) == 0x0403_4B50 else { throw Failure.malformed("bad local header") }
        let nameLength = Int(try reader.u16(header + 26))
        let extraLength = Int(try reader.u16(header + 28))
        let start = header + 30 + nameLength + extraLength
        let compressed = try reader.bytes(start, count: entry.compressedSize)

        switch entry.method {
        case 0:
            guard entry.compressedSize == entry.uncompressedSize else {
                throw Failure.malformed("stored entry sizes differ")
            }
            return compressed
        case 8:
            return try Self.inflate(compressed, expectedSize: entry.uncompressedSize)
        default:
            throw Failure.unsupported("compression method \(entry.method)")
        }
    }

    // MARK: - Internals

    private static func findEndOfCentralDirectory(in reader: ByteReader) throws -> Int {
        let count = reader.data.count
        guard count >= 22 else { throw Failure.notAZip }
        // The record is 22 bytes plus a comment of up to 65,535 bytes, at the very end.
        let lowest = max(0, count - 22 - 0xFFFF)
        var position = count - 22
        while position >= lowest {
            if try reader.u32(position) == 0x0605_4B50 {
                let commentLength = Int(try reader.u16(position + 20))
                if position + 22 + commentLength <= count { return position }
            }
            position -= 1
        }
        throw Failure.notAZip
    }

    private static func decodeName(_ bytes: Data) -> String {
        // UTF-8 whether or not the language-encoding flag is set (most tools write UTF-8 without it).
        if let name = String(data: bytes, encoding: .utf8) { return name }
        // Legacy tools wrote CP437; Latin-1 keeps ASCII names right and never fails.
        return String(decoding: bytes.map { UInt16($0) }, as: UTF16.self)
    }

    /// Inflate raw DEFLATE data (`COMPRESSION_ZLIB` is raw DEFLATE, without a zlib header).
    private static func inflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        guard !compressed.isEmpty else { throw Failure.malformed("empty deflate stream") }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { destination in
            compressed.withUnsafeBytes { source in
                compression_decode_buffer(
                    destination.bindMemory(to: UInt8.self).baseAddress!, expectedSize,
                    source.bindMemory(to: UInt8.self).baseAddress!, compressed.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { throw Failure.malformed("deflate data is damaged") }
        return output
    }

    /// Bounds-checked little-endian reads.
    private struct ByteReader {
        let data: Data

        func u16(_ offset: Int) throws -> UInt16 {
            guard offset >= 0, offset + 2 <= data.count else { throw Failure.malformed("read past the end") }
            return UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
        }

        func u32(_ offset: Int) throws -> UInt32 {
            guard offset >= 0, offset + 4 <= data.count else { throw Failure.malformed("read past the end") }
            return UInt32(data[offset]) | UInt32(data[offset + 1]) << 8
                | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
        }

        func bytes(_ offset: Int, count: Int) throws -> Data {
            guard offset >= 0, count >= 0, count <= data.count, offset <= data.count - count else {
                throw Failure.malformed("read past the end")
            }
            return data.subdata(in: offset..<offset + count)
        }
    }
}
