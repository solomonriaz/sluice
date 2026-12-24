import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import Vision
import UniformTypeIdentifiers

public enum PDFProcessorError: LocalizedError, Sendable {
    case unreadablePDF(URL)
    case lockedPDF(URL)
    case emptyPDFList
    case contextCreationFailed
    case ocrFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadablePDF(let url):
            return "Unable to open PDF: \(url.lastPathComponent)."
        case .lockedPDF(let url):
            return "\(url.lastPathComponent) is protected with a password. Save a copy without it first."
        case .emptyPDFList:
            return "At least one PDF file is required."
        case .contextCreationFailed:
            return "Failed to initialize PDF rendering context."
        case .ocrFailed(let reason):
            return "OCR failed: \(reason)"
        }
    }
}

public enum PDFProcessor {
    public static func merge(urls: [URL]) throws -> (data: Data, totalPages: Int) {
        guard !urls.isEmpty else {
            throw PDFProcessorError.emptyPDFList
        }

        let merged = PDFDocument()
        for url in urls {
            let document = try open(url)
            for pageIndex in 0..<document.pageCount {
                if let page = document.page(at: pageIndex) {
                    merged.insert(page, at: merged.pageCount)
                }
            }
        }

        guard let data = merged.dataRepresentation() else {
            throw PDFProcessorError.contextCreationFailed
        }
        return (data, merged.pageCount)
    }

    public static func extractText(from url: URL) throws -> String {
        let document = try open(url)

        let pageCount = document.pageCount
        if pageCount == 0 { return "" }

        if pageCount == 1 {
            return (document.page(at: 0)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var sections: [String] = []
        for idx in 0..<pageCount {
            let text = (document.page(at: idx)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            sections.append("## Page \(idx + 1)\n\n\(text)")
        }
        return sections.joined(separator: "\n\n---\n\n") + "\n"
    }

    public static func compress(url: URL, jpegQuality: Double = 0.65, maxDPI: Int = 144) throws -> (data: Data, pageCount: Int) {
        let document = try open(url)

        let clampedQuality = max(0.1, min(1.0, jpegQuality))
        let clampedDPI = CGFloat(max(36, min(300, maxDPI)))
        let scale = clampedDPI / 72.0

        let outputData = NSMutableData()
        guard let consumer = CGDataConsumer(data: outputData as CFMutableData),
              let pdfContext = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw PDFProcessorError.contextCreationFailed
        }

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            var mediaBox = uprightBox(of: page)
            let renderedImage = try renderPage(page, size: mediaBox.size, scale: scale, maxPixels: 4096)
            let jpegImage = try reencodeAsJPEGImage(renderedImage, quality: clampedQuality)

            pdfContext.beginPage(mediaBox: &mediaBox)
            pdfContext.interpolationQuality = .high
            pdfContext.draw(jpegImage, in: mediaBox)
            pdfContext.endPage()
        }

        pdfContext.closePDF()
        return (outputData as Data, document.pageCount)
    }

    public static func ocrToMarkdown(url: URL, renderDPI: Int = 200) throws -> (markdown: String, pageCount: Int) {
        let document = try open(url)

        let scale = CGFloat(max(72, min(300, renderDPI))) / 72.0
        let title = url.deletingPathExtension().lastPathComponent
        var sections: [String] = [
            "# \(title)",
            "_OCR extracted by Sluice from \(url.lastPathComponent) (\(document.pageCount) \(document.pageCount == 1 ? "page" : "pages"))._"
        ]

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            let cgImage = try renderPage(page, size: uprightBox(of: page).size, scale: scale, maxPixels: 2800)
            let recognizedLines = try recognizeText(in: cgImage)
            let pageBody = recognizedLines.isEmpty ? "_No text detected on this page._" : recognizedLines.joined(separator: "\n")
            sections.append("## Page \(pageIndex + 1)\n\n\(pageBody)")
        }

        return (sections.joined(separator: "\n\n") + "\n", document.pageCount)
    }

    // MARK: - Private Helpers

    private static func open(_ url: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: url) else {
            throw PDFProcessorError.unreadablePDF(url)
        }
        // A locked document still has pages, but they are all blank.
        guard !document.isLocked else {
            throw PDFProcessorError.lockedPDF(url)
        }
        return document
    }

    /// The page as a reader sees it: starting at zero, and with its rotation applied.
    private static func uprightBox(of page: PDFPage) -> CGRect {
        var size = page.bounds(for: .mediaBox).size
        if size.width <= 0 || size.height <= 0 {
            size = CGSize(width: 612, height: 792)
        }
        return page.rotation % 180 == 0
            ? CGRect(origin: .zero, size: size)
            : CGRect(x: 0, y: 0, width: size.height, height: size.width)
    }

    private static func renderPage(_ page: PDFPage, size: CGSize, scale: CGFloat, maxPixels: Int) throws -> CGImage {
        let rawWidth = size.width * scale
        let rawHeight = size.height * scale
        let capScale = min(1.0, CGFloat(maxPixels) / max(rawWidth, rawHeight, 1.0))
        let finalScale = scale * capScale
        let pixelWidth = max(1, Int((size.width * finalScale).rounded()))
        let pixelHeight = max(1, Int((size.height * finalScale).rounded()))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw PDFProcessorError.contextCreationFailed
        }

        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))

        context.saveGState()
        context.scaleBy(x: finalScale, y: finalScale)
        page.draw(with: .mediaBox, to: context)
        context.restoreGState()

        guard let image = context.makeImage() else {
            throw PDFProcessorError.contextCreationFailed
        }
        return image
    }

    private static func reencodeAsJPEGImage(_ image: CGImage, quality: Double) throws -> CGImage {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PDFProcessorError.contextCreationFailed
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination),
              let jpegSource = CGImageSourceCreateWithData(mutableData as CFData, nil),
              let jpegImage = CGImageSourceCreateImageAtIndex(jpegSource, 0, nil) else {
            throw PDFProcessorError.contextCreationFailed
        }
        return jpegImage
    }

    private static func recognizeText(in image: CGImage) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw PDFProcessorError.ocrFailed(error.localizedDescription)
        }

        let observations = request.results ?? []
        return observations.compactMap { observation in
            observation.topCandidates(1).first?.string
        }
    }
}
