import Foundation
import Testing
@testable import LanguageApe

/// The read-only ZIP reader behind EPUB import.
struct ZipArchiveTests {
    private let longText = String(repeating: "Het regent in Amsterdam en de grachten zijn grijs. ", count: 200)

    private func sample() -> Data {
        var zip = TestZip()
        zip.add("mimetype", "application/epub+zip", method: .stored)
        zip.add("map/", Data(), method: .stored)
        zip.add("map/lang.txt", longText, method: .deflated)
        zip.add("map/leeg.txt", "", method: .deflated)
        zip.add("map/café.txt", "Één kopje koffie.", method: .deflated)
        return zip.data(comment: "Een opmerking")
    }

    @Test func readsStoredAndDeflatedEntries() throws {
        let archive = try ZipArchive(data: sample())
        #expect(archive.entries.map(\.path) == ["mimetype", "map/", "map/lang.txt", "map/leeg.txt", "map/café.txt"])
        #expect(archive.entry(at: "mimetype")?.method == 0)
        #expect(archive.entry(at: "map/lang.txt")?.method == 8)
        #expect(try archive.contents(at: "mimetype") == Data("application/epub+zip".utf8))
        #expect(try archive.contents(at: "map/lang.txt") == Data(longText.utf8))
        #expect(try archive.contents(at: "map/leeg.txt") == Data())
        #expect(try archive.contents(at: "map/café.txt") == Data("Één kopje koffie.".utf8))
        #expect(try archive.contents(at: "ontbreekt.txt") == nil)
        #expect(archive.entry(at: "map/")?.isDirectory == true)
    }

    @Test func findsEntriesIgnoringCase() throws {
        let archive = try ZipArchive(data: sample())
        #expect(try archive.contents(at: "MAP/LANG.TXT") == Data(longText.utf8))
    }

    @Test func readsAnArchiveFromADataSlice() throws {
        let padded = Data([1, 2, 3]) + sample()
        let archive = try ZipArchive(data: padded[3...])
        #expect(try archive.contents(at: "map/lang.txt") == Data(longText.utf8))
    }

    @Test func rejectsDataThatIsntAZip() {
        #expect(throws: ZipArchive.Failure.notAZip) { try ZipArchive(data: Data()) }
        #expect(throws: ZipArchive.Failure.notAZip) { try ZipArchive(data: Data("Dit is geen zip-bestand.".utf8)) }
        #expect(throws: ZipArchive.Failure.notAZip) { try ZipArchive(data: Data(repeating: 0x50, count: 100_000)) }
    }

    @Test func rejectsZip64() throws {
        var data = sample()
        let eocd = data.count - 22 - "Een opmerking".utf8.count
        data[eocd + 8] = 0xFF; data[eocd + 9] = 0xFF; data[eocd + 10] = 0xFF; data[eocd + 11] = 0xFF
        #expect(throws: ZipArchive.Failure.zip64Unsupported) { try ZipArchive(data: data) }
    }

    @Test func capsTheUnpackedSize() throws {
        #expect(throws: ZipArchive.Failure.tooLarge) { try ZipArchive(data: sample(), maxUncompressedSize: 1_000) }

        // An entry that claims to unpack to almost 4 GB.
        var data = sample()
        let central = try #require(data.firstRange(of: Data([0x50, 0x4B, 0x01, 0x02])))
        for offset in 24..<28 { data[central.lowerBound + offset] = 0xF0 }
        #expect(throws: ZipArchive.Failure.tooLarge) { try ZipArchive(data: data) }
    }

    @Test func damagedDeflateDataThrows() throws {
        var zip = TestZip()
        zip.add("lang.txt", longText, method: .deflated)
        var data = zip.data()
        // Scramble the compressed bytes (after the 30-byte local header and the name).
        for offset in (30 + 8)..<(30 + 8 + 40) { data[offset] ^= 0xA5 }
        let archive = try ZipArchive(data: data)
        #expect(throws: (any Error).self) {
            let contents = try archive.contents(at: "lang.txt")
            if contents != Data(longText.utf8) { throw ZipArchive.Failure.malformed("different") }
        }
    }

    @Test func rejectsUnsupportedMethodsAndEncryption() throws {
        var data = sample()
        let central = try #require(data.firstRange(of: Data([0x50, 0x4B, 0x01, 0x02])))
        data[central.lowerBound + 10] = 12   // bzip2
        data[central.lowerBound + 8] |= 1    // encrypted
        let archive = try ZipArchive(data: data)
        #expect(throws: ZipArchive.Failure.self) { try archive.contents(of: archive.entries[0]) }
    }

    /// Every truncation and every single-byte corruption of a valid archive throws or reads, never crashes.
    @Test func malformedArchivesDontCrash() {
        let data = sample()
        func readEverything(_ data: Data) {
            guard let archive = try? ZipArchive(data: data) else { return }
            for entry in archive.entries { _ = try? archive.contents(of: entry) }
        }
        for length in 0..<data.count { readEverything(data.prefix(length)) }
        for offset in data.indices {
            for value: UInt8 in [0x00, 0xFF, data[offset] ^ 0x80] {
                var corrupted = data
                corrupted[offset] = value
                readEverything(corrupted)
            }
        }
    }
}
