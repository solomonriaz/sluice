import XCTest
import Foundation
import UniformTypeIdentifiers
import SluiceCore

final class FileInspectorTests: XCTestCase {
    func testSniffMagicBytes() {
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])), .png)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])), .jpeg)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("GIF89a".utf8)), .gif)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("GIF87a".utf8)), .gif)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("%PDF-1.7\n".utf8)), .pdf)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("RIFF\u{00}\u{00}\u{00}\u{00}WEBP".utf8)), .webp)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("RIFF\u{00}\u{00}\u{00}\u{00}WAVE".utf8)), .wav)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data([0x49, 0x49, 0x2A, 0x00, 0x08, 0x00])), .tiff)

        // ISO BMFF brands
        let heicHeader = Data([0x00, 0x00, 0x00, 0x18]) + Data("ftypheic".utf8)
        XCTAssertEqual(FileInspector.sniffKind(bytes: heicHeader), .heic)

        let mp4Header = Data([0x00, 0x00, 0x00, 0x18]) + Data("ftypisom".utf8)
        XCTAssertEqual(FileInspector.sniffKind(bytes: mp4Header), .mp4)

        let movHeader = Data([0x00, 0x00, 0x00, 0x14]) + Data("ftypqt  ".utf8)
        XCTAssertEqual(FileInspector.sniffKind(bytes: movHeader), .mov)

        // Text / JSON / CSV sniffing
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("{\"hello\": 1}".utf8)), .json)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("name,age\nAda,36\n".utf8), fileExtension: "csv"), .csv)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("hello".utf8), fileExtension: "txt"), .text)
    }

    func testTextStartingWithWeakMagicBytesIsNotMisclassified() {
        // "BM" / "ID3" prefixes alone must not turn plain text into BMP or MP3.
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("BMI,weight\n22,70\n".utf8), fileExtension: "csv"), .csv)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("BMW notes and more text".utf8)), .text)
        XCTAssertEqual(FileInspector.sniffKind(bytes: Data("ID3: tagging notes".utf8), fileExtension: "txt"), .text)

        // Real headers are still detected.
        let bmpHeader = Data([0x42, 0x4D, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00])
        XCTAssertEqual(FileInspector.sniffKind(bytes: bmpHeader), .bmp)
        let id3Header = Data([0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
        XCTAssertEqual(FileInspector.sniffKind(bytes: id3Header), .mp3)
    }

    func testSHA256KnownVectors() {
        XCTAssertEqual(
            FileInspector.sha256(data: Data()),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            FileInspector.sha256(data: Data("abc".utf8)),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testFormatBytesDeterministic() {
        XCTAssertEqual(FileInspector.formatBytes(0), "0 B")
        XCTAssertEqual(FileInspector.formatBytes(512), "512 B")
        XCTAssertEqual(FileInspector.formatBytes(1_500), "1.50 KB")
        XCTAssertEqual(FileInspector.formatBytes(12_500), "12.5 KB")
        XCTAssertEqual(FileInspector.formatBytes(2_500_000), "2.50 MB")
        XCTAssertEqual(FileInspector.formatBytes(-1_500), "-1.50 KB")
    }

    func testUniqueOutputURLNeverOverwrites() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-unique-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("photo.png")
        try Data("orig".utf8).write(to: source)

        // Never returns source even when suffix is empty
        let noSuffix = FileInspector.uniqueOutputURL(for: source, suffix: "")
        XCTAssertNotEqual(noSuffix.standardizedFileURL, source.standardizedFileURL)
        XCTAssertEqual(noSuffix.lastPathComponent, "photo-2.png")

        // Increments when destination already exists and respects reservedURLs
        let first = FileInspector.uniqueOutputURL(for: source, suffix: "-sluiced")
        XCTAssertEqual(first.lastPathComponent, "photo-sluiced.png")
        try Data("exists".utf8).write(to: first)

        let second = FileInspector.uniqueOutputURL(for: source, suffix: "-sluiced")
        XCTAssertEqual(second.lastPathComponent, "photo-sluiced-2.png")

        let third = FileInspector.uniqueOutputURL(for: source, suffix: "-sluiced", reservedURLs: [second])
        XCTAssertEqual(third.lastPathComponent, "photo-sluiced-3.png")
    }

    func testInspectFileComputesHashAndMetadata() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-inspect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let jsonURL = dir.appendingPathComponent("payload.dat")
        let payload = Data("{\"a\":1}".utf8)
        try payload.write(to: jsonURL)

        let meta = try FileInspector.inspect(jsonURL)
        XCTAssertEqual(meta.kind, .json)
        XCTAssertEqual(meta.byteSize, Int64(payload.count))
        XCTAssertEqual(meta.sha256, FileInspector.sha256(data: payload))
        XCTAssertEqual(meta.shortHash, String(meta.sha256.prefix(8)))
    }
}
