import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import Vision
import UniformTypeIdentifiers

public enum PDFProcessorError: LocalizedError, Sendable {
    case unreadablePDF(URL)
    case emptyPDFList
    case contextCreationFailed
    case ocrFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadablePDF(let url):
            return "Unable to open PDF: \(url.lastPathComponent)."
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
            guard let document = PDFDocument(url: url) else {
                throw PDFProcessorError.unreadablePDF(url)
            }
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
        guard let document = PDFDocument(url: url) else {
            throw PDFProcessorError.unreadablePDF(url)
        }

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
        guard let document = PDFDocument(url: url) else {
            throw PDFProcessorError.unreadablePDF(url)
        }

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
            var mediaBox = page.bounds(for: .mediaBox)
            if mediaBox.width <= 0 || mediaBox.height <= 0 {
                mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
            }

            let renderedImage = try renderPage(page, mediaBox: mediaBox, scale: scale, maxPixels: 4096)
            let jpegImage = try reencodeAsJPEGImage(renderedImage, quality: clampedQuality)

            pdfContext.beginPage(mediaBox: &mediaBox)
            pdfContext.interpolationQuality = .high
            pdfContext.draw(jpegImage, in: CGRect(origin: .zero, size: mediaBox.size))
            pdfContext.endPage()
        }

        pdfContext.closePDF()
        return (outputData as Data, document.pageCount)
    }

    public static func ocrToMarkdown(url: URL, renderDPI: Int = 200) throws -> (markdown: String, pageCount: Int) {
        guard let document = PDFDocument(url: url) else {
            throw PDFProcessorError.unreadablePDF(url)
        }

        let scale = CGFloat(max(72, min(300, renderDPI))) / 72.0
        let title = url.deletingPathExtension().lastPathComponent
        var sections: [String] = [
            "# \(title)",
            "_OCR extracted by Sluice from \(url.lastPathComponent) (\(document.pageCount) \(document.pageCount == 1 ? "page" : "pages"))._"
        ]

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            var mediaBox = page.bounds(for: .mediaBox)
            if mediaBox.width <= 0 || mediaBox.height <= 0 {
                mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
            }

            let cgImage = try renderPage(page, mediaBox: mediaBox, scale: scale, maxPixels: 2800)
            let recognizedLines = try recognizeText(in: cgImage)
            let pageBody = recognizedLines.isEmpty ? "_No text detected on this page._" : recognizedLines.joined(separator: "\n")
            sections.append("## Page \(pageIndex + 1)\n\n\(pageBody)")
        }

        return (sections.joined(separator: "\n\n") + "\n", document.pageCount)
    }

    // MARK: - Private Helpers

    private static func renderPage(_ page: PDFPage, mediaBox: CGRect, scale: CGFloat, maxPixels: Int) throws -> CGImage {
        let rawWidth = mediaBox.width * scale
        let rawHeight = mediaBox.height * scale
        let capScale = min(1.0, CGFloat(maxPixels) / max(rawWidth, rawHeight, 1.0))
        let finalScale = scale * capScale
        let pixelWidth = max(1, Int((mediaBox.width * finalScale).rounded()))
        let pixelHeight = max(1, Int((mediaBox.height * finalScale).rounded()))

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
        context.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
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
