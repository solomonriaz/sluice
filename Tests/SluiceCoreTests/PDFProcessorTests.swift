import XCTest
import Foundation
import CoreGraphics
import PDFKit
import SluiceCore

final class PDFProcessorTests: XCTestCase {
    private func makeSinglePagePDF(at url: URL, fillRed: CGFloat) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 200, height: 200)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw PDFProcessorError.contextCreationFailed
        }
        ctx.beginPage(mediaBox: &mediaBox)
        ctx.setFillColor(CGColor(srgbRed: fillRed, green: 0.3, blue: 0.2, alpha: 1.0))
        ctx.fill(CGRect(x: 20, y: 20, width: 160, height: 160))
        ctx.endPage()
        ctx.closePDF()
    }

    func testMergeAndCompressPDFs() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-pdf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let pdf1 = dir.appendingPathComponent("one.pdf")
        let pdf2 = dir.appendingPathComponent("two.pdf")
        try makeSinglePagePDF(at: pdf1, fillRed: 0.9)
        try makeSinglePagePDF(at: pdf2, fillRed: 0.2)

        let merged = try PDFProcessor.merge(urls: [pdf1, pdf2])
        XCTAssertEqual(merged.totalPages, 2)
        XCTAssertEqual(FileInspector.sniffKind(bytes: merged.data), .pdf)

        let mergedURL = dir.appendingPathComponent("merged.pdf")
        try merged.data.write(to: mergedURL)
        let doc = try XCTUnwrap(PDFDocument(url: mergedURL))
        XCTAssertEqual(doc.pageCount, 2)

        let compressed = try PDFProcessor.compress(url: mergedURL, jpegQuality: 0.6, maxDPI: 72)
        XCTAssertEqual(compressed.pageCount, 2)
        XCTAssertEqual(FileInspector.sniffKind(bytes: compressed.data), .pdf)
        XCTAssertFalse(compressed.data.isEmpty)

        _ = try PDFProcessor.extractText(from: mergedURL)
    }

    func testRotatedPageKeepsItsWholeContent() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-pdf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // A tall black page that is shown turned to the side, as scanners often save it.
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 100, height: 300)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let ctx = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        ctx.beginPage(mediaBox: &box)
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(box)
        ctx.endPage()
        ctx.closePDF()
        let turned = try XCTUnwrap(PDFDocument(data: data as Data))
        turned.page(at: 0)?.rotation = 90
        let url = dir.appendingPathComponent("turned.pdf")
        XCTAssertTrue(turned.write(to: url))

        let result = try PDFProcessor.compress(url: url, jpegQuality: 1, maxDPI: 72)
        let compressed = try XCTUnwrap(PDFDocument(data: result.data))
        let page = try XCTUnwrap(compressed.page(at: 0))
        XCTAssertEqual(page.bounds(for: .mediaBox).size, CGSize(width: 300, height: 100))

        // Every corner has to be black. A part that was cut off would be white.
        var pixels = [UInt8](repeating: 255, count: 300 * 100)
        try pixels.withUnsafeMutableBytes { buffer in
            let gray = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 300,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            withExtendedLifetime(compressed) { page.draw(with: .mediaBox, to: gray) }
        }
        for index in [5 * 300 + 5, 5 * 300 + 294, 94 * 300 + 5, 94 * 300 + 294] {
            XCTAssertLessThan(pixels[index], 50)
        }
    }

    func testLockedPDFIsRefusedInsteadOfComingOutBlank() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-pdf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let open = dir.appendingPathComponent("open.pdf")
        let locked = dir.appendingPathComponent("locked.pdf")
        try makeSinglePagePDF(at: open, fillRed: 0.9)
        let document = try XCTUnwrap(PDFDocument(url: open))
        XCTAssertTrue(document.write(to: locked, withOptions: [.userPasswordOption: "test", .ownerPasswordOption: "test"]))

        XCTAssertThrowsError(try PDFProcessor.merge(urls: [open, locked]))
        XCTAssertThrowsError(try PDFProcessor.compress(url: locked))
        XCTAssertThrowsError(try PDFProcessor.extractText(from: locked))
        XCTAssertThrowsError(try PDFProcessor.ocrToMarkdown(url: locked))
    }
}
