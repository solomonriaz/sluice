import Foundation
import UniformTypeIdentifiers
import CryptoKit
import ImageIO
import PDFKit
import AVFoundation
import CoreMedia

public enum FileCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case image
    case pdf
    case video
    case audio
    case data
    case text
    case archive
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .image: return "Image"
        case .pdf: return "PDF"
        case .video: return "Video"
        case .audio: return "Audio"
        case .data: return "Data"
        case .text: return "Text"
        case .archive: return "Archive"
        case .other: return "File"
        }
    }

    public var symbolName: String {
        switch self {
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .video: return "film"
        case .audio: return "waveform"
        case .data: return "curlybraces"
        case .text: return "doc.text"
        case .archive: return "archivebox"
        case .other: return "doc"
        }
    }
}

public enum FileKind: String, Codable, Sendable, CaseIterable {
    case png
    case jpeg
    case gif
    case heic
    case webp
    case tiff
    case bmp
    case pdf
    case mp4
    case mov
    case m4a
    case mp3
    case wav
    case json
    case csv
    case markdown
    case text
    case archive
    case unknown

    public var displayName: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .gif: return "GIF"
        case .heic: return "HEIC"
        case .webp: return "WebP"
        case .tiff: return "TIFF"
        case .bmp: return "BMP"
        case .pdf: return "PDF"
        case .mp4: return "MP4"
        case .mov: return "MOV"
        case .m4a: return "M4A"
        case .mp3: return "MP3"
        case .wav: return "WAV"
        case .json: return "JSON"
        case .csv: return "CSV"
        case .markdown: return "Markdown"
        case .text: return "Text"
        case .archive: return "Archive"
        case .unknown: return "Binary"
        }
    }

    public var category: FileCategory {
        switch self {
        case .png, .jpeg, .gif, .heic, .webp, .tiff, .bmp:
            return .image
        case .pdf:
            return .pdf
        case .mp4, .mov:
            return .video
        case .m4a, .mp3, .wav:
            return .audio
        case .json, .csv:
            return .data
        case .markdown, .text:
            return .text
        case .archive:
            return .archive
        case .unknown:
            return .other
        }
    }

    public var symbolName: String { category.symbolName }
    public var isImage: Bool { category == .image }
    public var isPDF: Bool { category == .pdf }
    public var isVideo: Bool { category == .video }
    public var isData: Bool { category == .data }
}

public struct FileMetadata: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(url.standardizedFileURL.path)#\(sha256.prefix(12))" }
    public let url: URL
    public let fileName: String
    public let fileExtension: String
    public let kind: FileKind
    public let byteSize: Int64
    public let sha256: String
    public let shortHash: String
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    public let hasEXIF: Bool
    public let hasGPS: Bool
    public let metadataKeys: [String]
    public let pdfPageCount: Int?
    public let durationSeconds: Double?
    public let modifiedAt: Date?
    public let utIdentifier: String

    public init(
        url: URL,
        fileName: String,
        fileExtension: String,
        kind: FileKind,
        byteSize: Int64,
        sha256: String,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        hasEXIF: Bool = false,
        hasGPS: Bool = false,
        metadataKeys: [String] = [],
        pdfPageCount: Int? = nil,
        durationSeconds: Double? = nil,
        modifiedAt: Date? = nil,
        utIdentifier: String = UTType.data.identifier
    ) {
        self.url = url
        self.fileName = fileName
        self.fileExtension = fileExtension
        self.kind = kind
        self.byteSize = byteSize
        self.sha256 = sha256
        self.shortHash = String(sha256.prefix(8))
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.hasEXIF = hasEXIF
        self.hasGPS = hasGPS
        self.metadataKeys = metadataKeys
        self.pdfPageCount = pdfPageCount
        self.durationSeconds = durationSeconds
        self.modifiedAt = modifiedAt
        self.utIdentifier = utIdentifier
    }

    public var dimensionsLabel: String? {
        guard let w = pixelWidth, let h = pixelHeight else { return nil }
        return "\(w)×\(h)"
    }

    public var formattedSize: String {
        FileInspector.formatBytes(byteSize)
    }

    public var hasSensitiveMetadata: Bool {
        hasEXIF || hasGPS || metadataKeys.contains("TIFF") || metadataKeys.contains("IPTC")
    }
}

public enum FileInspectorError: LocalizedError, Sendable {
    case unreadableFile(URL)
    case directoryNotSupported(URL)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let url):
            return "Unable to read file at \(url.lastPathComponent)."
        case .directoryNotSupported(let url):
            return "Folders cannot be dropped directly here: \(url.lastPathComponent)."
        }
    }
}

public enum FileInspector {
    public static func inspect(_ url: URL) throws -> FileMetadata {
        let standardized = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory) else {
            throw FileInspectorError.unreadableFile(standardized)
        }
        if isDirectory.boolValue {
            throw FileInspectorError.directoryNotSupported(standardized)
        }

        let resourceValues = try? standardized.resourceValues(forKeys: [
            .contentTypeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ])

        let byteSize: Int64
        if let size = resourceValues?.fileSize {
            byteSize = Int64(size)
        } else {
            let attrs = try FileManager.default.attributesOfItem(atPath: standardized.path)
            byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        }

        let ext = standardized.pathExtension.lowercased()
        let uti = resourceValues?.contentType ?? UTType(filenameExtension: ext)
        let headerBytes = try readHeader(of: standardized, count: 512)
        let kind = sniffKind(bytes: headerBytes, fileExtension: ext, uti: uti)
        let digest = try sha256(of: standardized)

        var pixelWidth: Int?
        var pixelHeight: Int?
        var hasEXIF = false
        var hasGPS = false
        var metadataKeys: [String] = []
        var pdfPageCount: Int?

        if kind.isImage, let source = CGImageSourceCreateWithURL(standardized as CFURL, nil) {
            if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                pixelWidth = intValue(props[kCGImagePropertyPixelWidth])
                pixelHeight = intValue(props[kCGImagePropertyPixelHeight])

                if let exif = props[kCGImagePropertyExifDictionary] as? NSDictionary, exif.count > 0 {
                    hasEXIF = true
                    metadataKeys.append("EXIF")
                }
                if let gps = props[kCGImagePropertyGPSDictionary] as? NSDictionary, gps.count > 0 {
                    hasGPS = true
                    metadataKeys.append("GPS")
                }
                if let tiff = props[kCGImagePropertyTIFFDictionary] as? NSDictionary, tiff.count > 0 {
                    metadataKeys.append("TIFF")
                }
                if let iptc = props[kCGImagePropertyIPTCDictionary] as? NSDictionary, iptc.count > 0 {
                    metadataKeys.append("IPTC")
                }
            }
        } else if kind.isPDF, let document = PDFDocument(url: standardized) {
            pdfPageCount = document.pageCount
        }

        return FileMetadata(
            url: standardized,
            fileName: standardized.lastPathComponent,
            fileExtension: ext,
            kind: kind,
            byteSize: byteSize,
            sha256: digest,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            hasEXIF: hasEXIF,
            hasGPS: hasGPS,
            metadataKeys: metadataKeys,
            pdfPageCount: pdfPageCount,
            durationSeconds: nil,
            modifiedAt: resourceValues?.contentModificationDate,
            utIdentifier: uti?.identifier ?? UTType.data.identifier
        )
    }

    public static func inspectAsync(_ url: URL) async throws -> FileMetadata {
        let base = try inspect(url)
        guard base.kind.category == .video || base.kind.category == .audio else {
            return base
        }

        let asset = AVURLAsset(url: base.url)
        let durationSeconds: Double?
        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            durationSeconds = (secs.isFinite && secs > 0) ? secs : nil
        } else {
            durationSeconds = nil
        }

        return FileMetadata(
            url: base.url,
            fileName: base.fileName,
            fileExtension: base.fileExtension,
            kind: base.kind,
            byteSize: base.byteSize,
            sha256: base.sha256,
            pixelWidth: base.pixelWidth,
            pixelHeight: base.pixelHeight,
            hasEXIF: base.hasEXIF,
            hasGPS: base.hasGPS,
            metadataKeys: base.metadataKeys,
            pdfPageCount: base.pdfPageCount,
            durationSeconds: durationSeconds,
            modifiedAt: base.modifiedAt,
            utIdentifier: base.utIdentifier
        )
    }

    public static func sniffKind(bytes: Data, fileExtension: String = "", uti: UTType? = nil) -> FileKind {
        let b = [UInt8](bytes.prefix(64))
        let ext = fileExtension.lowercased()

        // PNG: 89 50 4E 47 0D 0A 1A 0A
        if b.count >= 8 &&
            b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 &&
            b[4] == 0x0D && b[5] == 0x0A && b[6] == 0x1A && b[7] == 0x0A {
            return .png
        }

        // JPEG: FF D8 FF
        if b.count >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF {
            return .jpeg
        }

        // GIF: GIF87a / GIF89a
        if b.count >= 6 &&
            b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38 &&
            (b[4] == 0x37 || b[4] == 0x39) && b[5] == 0x61 {
            return .gif
        }

        // PDF: %PDF-
        if b.count >= 5 &&
            b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46 && b[4] == 0x2D {
            return .pdf
        }

        // RIFF containers (WebP / WAV)
        if b.count >= 12 &&
            b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 {
            if b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50 {
                return .webp
            }
            if b[8] == 0x57 && b[9] == 0x41 && b[10] == 0x56 && b[11] == 0x45 {
                return .wav
            }
        }

        // TIFF (little-endian / big-endian)
        if b.count >= 4 &&
            ((b[0] == 0x49 && b[1] == 0x49 && b[2] == 0x2A && b[3] == 0x00) ||
             (b[0] == 0x4D && b[1] == 0x4D && b[2] == 0x00 && b[3] == 0x2A)) {
            return .tiff
        }

        // BMP: "BM" + 4-byte file size + 4 reserved zero bytes. "BM" alone is too weak:
        // plain text such as a CSV header "BMI,..." would otherwise be classified as an image.
        if b.count >= 10 && b[0] == 0x42 && b[1] == 0x4D &&
            b[6] == 0x00 && b[7] == 0x00 && b[8] == 0x00 && b[9] == 0x00 {
            return .bmp
        }

        // ZIP / Archive: PK\x03\x04 or PK\x05\x06
        if b.count >= 4 &&
            b[0] == 0x50 && b[1] == 0x4B &&
            ((b[2] == 0x03 && b[3] == 0x04) || (b[2] == 0x05 && b[3] == 0x06)) {
            return .archive
        }

        // MP3: ID3v2 tag (major version 2-4) or MPEG sync word
        if b.count >= 4 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 && (0x02...0x04).contains(b[3]) {
            return .mp3
        }
        if b.count >= 2 && b[0] == 0xFF && (b[1] == 0xFB || b[1] == 0xF3 || b[1] == 0xF2) {
            return .mp3
        }

        // ISO BMFF (ftyp at offset 4..7): HEIC / MOV / M4A / MP4
        if b.count >= 12 &&
            b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 {
            let brand = String(bytes: b[8..<12], encoding: .ascii)?.lowercased() ?? ""
            if ["heic", "heix", "hevc", "hevx", "mif1", "msf1", "heis", "heim"].contains(brand) {
                return .heic
            }
            if brand == "qt  " || ext == "mov" {
                return .mov
            }
            if brand == "m4a " || brand == "m4b " || ext == "m4a" {
                return .m4a
            }
            return .mp4
        }

        // Text / structured data sniffing
        if let extKind = kindFromExtension(ext) {
            return extKind
        }

        if !bytes.isEmpty, let text = String(data: bytes, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                return .json
            }
            if !b.contains(0x00) {
                return .text
            }
        }

        // Fallback to UTType conformance
        if let uti {
            if uti.conforms(to: .png) { return .png }
            if uti.conforms(to: .jpeg) { return .jpeg }
            if uti.conforms(to: .gif) { return .gif }
            if uti.conforms(to: .heic) { return .heic }
            if uti.conforms(to: .tiff) { return .tiff }
            if uti.conforms(to: .bmp) { return .bmp }
            if uti.conforms(to: .pdf) { return .pdf }
            if uti.conforms(to: .quickTimeMovie) { return .mov }
            if uti.conforms(to: .mpeg4Movie) { return .mp4 }
            if uti.conforms(to: .mpeg4Audio) { return .m4a }
            if uti.conforms(to: .mp3) { return .mp3 }
            if uti.conforms(to: .wav) { return .wav }
            if uti.conforms(to: .json) { return .json }
            if uti.conforms(to: .commaSeparatedText) { return .csv }
            if uti.conforms(to: .archive) { return .archive }
            if uti.conforms(to: .plainText) { return .text }
        }

        return .unknown
    }

    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hexString(from: hasher.finalize())
    }

    public static func sha256(data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return hexString(from: digest)
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let negative = bytes < 0
        let absBytes = Double(abs(bytes))
        let prefix = negative ? "-" : ""

        if absBytes < 1000 {
            return "\(prefix)\(Int(absBytes)) B"
        }

        let units = ["KB", "MB", "GB", "TB"]
        var value = absBytes / 1000.0
        var unitIndex = 0
        while value >= 1000.0 && unitIndex < units.count - 1 {
            value /= 1000.0
            unitIndex += 1
        }

        if value >= 100 {
            return "\(prefix)\(String(format: "%.0f", value)) \(units[unitIndex])"
        } else if value >= 10 {
            return "\(prefix)\(String(format: "%.1f", value)) \(units[unitIndex])"
        } else {
            return "\(prefix)\(String(format: "%.2f", value)) \(units[unitIndex])"
        }
    }

    public static func uniqueOutputURL(
        for sourceURL: URL,
        outputDirectory: URL? = nil,
        suffix: String = "-sluiced",
        overrideBaseName: String? = nil,
        newExtension: String? = nil,
        reservedURLs: Set<URL> = [],
        fileManager: FileManager = .default
    ) -> URL {
        let standardizedSource = sourceURL.standardizedFileURL
        let directory = (outputDirectory ?? standardizedSource.deletingLastPathComponent()).standardizedFileURL
        let rawExt = (newExtension ?? standardizedSource.pathExtension).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let baseStem: String
        if let overrideBaseName, !overrideBaseName.isEmpty {
            baseStem = sanitizeFilenameComponent(overrideBaseName)
        } else {
            let sourceStem = standardizedSource.deletingPathExtension().lastPathComponent
            baseStem = sanitizeFilenameComponent(sourceStem + suffix)
        }

        let standardizedReserved = Set(reservedURLs.map { $0.standardizedFileURL })

        func candidateURL(counter: Int?) -> URL {
            let stem = counter.map { "\(baseStem)-\($0)" } ?? baseStem
            let fileName = rawExt.isEmpty ? stem : "\(stem).\(rawExt)"
            return directory.appendingPathComponent(fileName).standardizedFileURL
        }

        var candidate = candidateURL(counter: nil)
        if isAvailable(candidate, source: standardizedSource, reserved: standardizedReserved, fileManager: fileManager) {
            return candidate
        }

        var counter = 2
        while true {
            candidate = candidateURL(counter: counter)
            if isAvailable(candidate, source: standardizedSource, reserved: standardizedReserved, fileManager: fileManager) {
                return candidate
            }
            counter += 1
        }
    }

    public static func sanitizeFilenameComponent(_ name: String) -> String {
        var result = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isEmpty || result == "." || result == ".." {
            result = "sluiced-file"
        }
        return result
    }

    // MARK: - Private Helpers

    private static func isAvailable(
        _ candidate: URL,
        source: URL,
        reserved: Set<URL>,
        fileManager: FileManager
    ) -> Bool {
        if candidate == source { return false }
        if reserved.contains(candidate) { return false }
        if fileManager.fileExists(atPath: candidate.path) { return false }
        return true
    }

    private static func readHeader(of url: URL, count: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return (try handle.read(upToCount: count)) ?? Data()
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let intVal = raw as? Int { return intVal }
        if let numVal = raw as? NSNumber { return numVal.intValue }
        return nil
    }

    private static func hexString(from digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func kindFromExtension(_ ext: String) -> FileKind? {
        switch ext {
        case "png": return .png
        case "jpg", "jpeg": return .jpeg
        case "gif": return .gif
        case "heic", "heif": return .heic
        case "webp": return .webp
        case "tif", "tiff": return .tiff
        case "bmp": return .bmp
        case "pdf": return .pdf
        case "mp4", "m4v": return .mp4
        case "mov": return .mov
        case "m4a": return .m4a
        case "mp3": return .mp3
        case "wav": return .wav
        case "json", "geojson": return .json
        case "csv", "tsv": return .csv
        case "md", "markdown": return .markdown
        case "txt", "log": return .text
        case "zip", "tar", "gz", "tgz", "7z": return .archive
        default: return nil
        }
    }
}
