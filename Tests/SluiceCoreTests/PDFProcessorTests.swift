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
}
