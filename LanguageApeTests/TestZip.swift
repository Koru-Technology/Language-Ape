import Compression
import Foundation
@testable import LanguageApe

/// Builds ZIP archives (stored and deflated entries) for `ZipArchive` and `EPUBImporter` tests.
nonisolated struct TestZip {
    enum Method { case stored, deflated }

    private var body = Data()
    private var directory = Data()
    private var count = 0

    mutating func add(_ path: String, _ text: String, method: Method = .deflated) {
        add(path, Data(text.utf8), method: method)
    }

    mutating func add(_ path: String, _ contents: Data, method: Method = .deflated) {
        var stored = contents
        var methodCode: UInt16 = 0
        if method == .deflated, !contents.isEmpty, let deflated = Self.deflate(contents) {
            stored = deflated
            methodCode = 8
        }
        let name = Data(path.utf8)
        let crc = Self.crc32(contents)
        let offset = UInt32(body.count)

        var local = Data()
        local.append32(0x0403_4B50)
        local.append16(20); local.append16(0x0800); local.append16(methodCode)
        local.append16(0); local.append16(0)   // time, date
        local.append32(crc); local.append32(UInt32(stored.count)); local.append32(UInt32(contents.count))
        local.append16(UInt16(name.count)); local.append16(0)
        local.append(name)
        body.append(local)
        body.append(stored)

        var central = Data()
        central.append32(0x0201_4B50)
        central.append16(20); central.append16(20); central.append16(0x0800); central.append16(methodCode)
        central.append16(0); central.append16(0)
        central.append32(crc); central.append32(UInt32(stored.count)); central.append32(UInt32(contents.count))
        central.append16(UInt16(name.count)); central.append16(0); central.append16(0)   // name, extra, comment
        central.append16(0); central.append16(0); central.append32(0)   // disk, internal, external attributes
        central.append32(offset)
        central.append(name)
        directory.append(central)
        count += 1
    }

    func data(comment: String = "") -> Data {
        var result = body
        result.append(directory)
        let commentData = Data(comment.utf8)
        result.append32(0x0605_4B50)
        result.append16(0); result.append16(0)
        result.append16(UInt16(count)); result.append16(UInt16(count))
        result.append32(UInt32(directory.count)); result.append32(UInt32(body.count))
        result.append16(UInt16(commentData.count))
        result.append(commentData)
        return result
    }

    /// Raw DEFLATE (`COMPRESSION_ZLIB` writes no zlib header), as ZIP's method 8 stores it.
    static func deflate(_ data: Data) -> Data? {
        let capacity = data.count + 1024
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { destination in
            data.withUnsafeBytes { source in
                compression_encode_buffer(
                    destination.bindMemory(to: UInt8.self).baseAddress!, capacity,
                    source.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        return written > 0 ? output.prefix(written) : nil
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}

/// A small EPUB for `EPUBImporter` tests.
nonisolated struct TestEPUB {
    struct Chapter {
        var id: String
        var href: String
        var body: String
        var linear = true
        var mediaType = "application/xhtml+xml"
        var properties: String?
        var method: TestZip.Method = .deflated
        /// The whole document, instead of `body` wrapped in an XHTML page.
        var raw: Data?
    }

    var title: String? = "De Avonden"
    var chapters: [Chapter] = []
    /// The spine order as chapter ids; manifest order when nil.
    var spine: [String]?
    var opfPath = "OEBPS/content.opf"
    var encryptionXML: String?
    var extraFiles: [String: Data] = [:]

    static func xhtml(_ body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
        <head><title>Hoofdstuk</title><style>p { margin: 0 }</style></head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    func data() -> Data {
        var zip = TestZip()
        zip.add("mimetype", "application/epub+zip", method: .stored)
        zip.add("META-INF/container.xml", """
            <?xml version="1.0"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles>
                <rootfile full-path="\(opfPath)" media-type="application/oebps-package+xml"/>
              </rootfiles>
            </container>
            """)
        if let encryptionXML { zip.add("META-INF/encryption.xml", encryptionXML) }

        let opfDirectory = opfPath.contains("/") ? String(opfPath[..<opfPath.lastIndex(of: "/")!]) + "/" : ""
        let items = chapters.map { chapter in
            let properties = chapter.properties.map { " properties=\"\($0)\"" } ?? ""
            return "<item id=\"\(chapter.id)\" href=\"\(chapter.href)\" media-type=\"\(chapter.mediaType)\"\(properties)/>"
        }
        let order = spine ?? chapters.map(\.id)
        let itemrefs = order.map { id in
            let linear = chapters.first { $0.id == id }?.linear == false ? " linear=\"no\"" : ""
            return "<itemref idref=\"\(id)\"\(linear)/>"
        }
        let titleElement = title.map { "<dc:title>\($0)</dc:title>" } ?? ""
        zip.add(opfPath, """
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\(titleElement)<dc:language>nl</dc:language></metadata>
              <manifest>\(items.joined(separator: "\n"))</manifest>
              <spine>\(itemrefs.joined(separator: "\n"))</spine>
            </package>
            """)

        for chapter in chapters {
            let path = EPUBImporter.resolve(chapter.href, relativeTo: String(opfDirectory.dropLast()))
            zip.add(path, chapter.raw ?? Data(Self.xhtml(chapter.body).utf8), method: chapter.method)
        }
        for (path, contents) in extraFiles.sorted(by: { $0.key < $1.key }) { zip.add(path, contents) }
        return zip.data()
    }
}

extension Data {
    nonisolated mutating func append16(_ value: UInt16) {
        append(UInt8(value & 0xFF)); append(UInt8(value >> 8))
    }

    nonisolated mutating func append32(_ value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) { append(UInt8((value >> UInt32(shift)) & 0xFF)) }
    }
}
