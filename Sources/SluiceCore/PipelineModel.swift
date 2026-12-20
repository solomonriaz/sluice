import Foundation
import UniformTypeIdentifiers
import AVFoundation

public struct RGBAColor: Codable, Sendable, Equatable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static func hex(_ value: UInt32, alpha: Double = 1.0) -> RGBAColor {
        RGBAColor(
            r: Double((value >> 16) & 0xFF) / 255.0,
            g: Double((value >> 8) & 0xFF) / 255.0,
            b: Double(value & 0xFF) / 255.0,
            a: alpha
        )
    }
}

public enum ImageOutputFormat: String, Codable, Sendable, CaseIterable, Identifiable {
    case png
    case jpeg
    case heic
    case tiff

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .tiff: return "tiff"
        }
    }

    public var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .tiff: return .tiff
        }
    }

    public var isLossy: Bool {
        self == .jpeg || self == .heic
    }
}

public enum FramePalette: String, Codable, Sendable, CaseIterable, Identifiable {
    case obsidian
    case nordicIce
    case sunset
    case sage
    case graphite
    case paper

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .obsidian: return "Obsidian"
        case .nordicIce: return "Nordic Ice"
        case .sunset: return "Sunset"
        case .sage: return "Sage"
        case .graphite: return "Graphite"
        case .paper: return "Paper"
        }
    }

    public var tagline: String {
        switch self {
        case .obsidian: return "Kiln rim on basalt"
        case .nordicIce: return "Glacial frosted slate"
        case .sunset: return "Molten studio amber"
        case .sage: return "Botanical moss stone"
        case .graphite: return "Machined anodized grey"
        case .paper: return "Warm museum cotton"
        }
    }

    public var startColor: RGBAColor {
        switch self {
        case .obsidian: return .hex(0x1C1E24)
        case .nordicIce: return .hex(0xC7DDF0)
        case .sunset: return .hex(0xF97316)
        case .sage: return .hex(0x2F4842)
        case .graphite: return .hex(0x474B52)
        case .paper: return .hex(0xF6F3EC)
        }
    }

    public var midColor: RGBAColor {
        switch self {
        case .obsidian: return .hex(0x111216)
        case .nordicIce: return .hex(0x8FB4D3)
        case .sunset: return .hex(0xEA580C)
        case .sage: return .hex(0x4A6B62)
        case .graphite: return .hex(0x2B2E33)
        case .paper: return .hex(0xECE7DC)
        }
    }

    public var endColor: RGBAColor {
        switch self {
        case .obsidian: return .hex(0x0B0C0E)
        case .nordicIce: return .hex(0x4F7093)
        case .sunset: return .hex(0x7C2D12)
        case .sage: return .hex(0x1D2B28)
        case .graphite: return .hex(0x181A1D)
        case .paper: return .hex(0xDDD6C8)
        }
    }

    public var glowColor: RGBAColor {
        switch self {
        case .obsidian: return .hex(0xF97316, alpha: 0.24)
        case .nordicIce: return .hex(0xFFFFFF, alpha: 0.36)
        case .sunset: return .hex(0xFDBA74, alpha: 0.38)
        case .sage: return .hex(0xA7C4B5, alpha: 0.26)
        case .graphite: return .hex(0xCBD5E1, alpha: 0.16)
        case .paper: return .hex(0xFFFFFF, alpha: 0.45)
        }
    }

    public var isLight: Bool {
        self == .paper || self == .nordicIce
    }
}

public enum VideoPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case compactMP4
    case highQualityMP4
    case hevcCompact
    case appleProMOV
    case extractAudioM4A

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compactMP4: return "Compact 720p MP4"
        case .highQualityMP4: return "HD 1080p MP4"
        case .hevcCompact: return "HEVC 1080p MOV"
        case .appleProMOV: return "Highest Quality MOV"
        case .extractAudioM4A: return "Extract Audio (M4A)"
        }
    }

    public var avPresetName: String {
        switch self {
        case .compactMP4: return AVAssetExportPreset1280x720
        case .highQualityMP4: return AVAssetExportPreset1920x1080
        case .hevcCompact: return AVAssetExportPresetHEVC1920x1080
        case .appleProMOV: return AVAssetExportPresetHighestQuality
        case .extractAudioM4A: return AVAssetExportPresetAppleM4A
        }
    }

    public var fileExtension: String {
        switch self {
        case .compactMP4, .highQualityMP4: return "mp4"
        case .hevcCompact, .appleProMOV: return "mov"
        case .extractAudioM4A: return "m4a"
        }
    }

    public var avFileType: AVFileType {
        switch self {
        case .compactMP4, .highQualityMP4: return .mp4
        case .hevcCompact, .appleProMOV: return .mov
        case .extractAudioM4A: return .m4a
        }
    }

    public var isAudioOnly: Bool {
        self == .extractAudioM4A
    }
}

public enum StepKind: Codable, Sendable, Equatable {
    case stripMetadata
    case convertImage(format: ImageOutputFormat, quality: Double)
    case resizeImage(maxDimension: Int, preserveAspect: Bool)
    case frameScreenshot(palette: FramePalette, padding: Int, cornerRadius: Int, shadowRadius: Int)
    case mergePDF
    case compressPDF(jpegQuality: Double, maxDPI: Int)
    case ocrPDF
    case extractPDFText
    case transcodeVideo(preset: VideoPreset)
    case videoToGIF(fps: Double, maxWidth: Int, maxSeconds: Double)
    case formatJSON(sortKeys: Bool, minified: Bool)
    case csvToJSON
    case jsonToCSV
    case renamePattern(template: String)
    case checksumManifest
    case shellCommand(executable: String, arguments: [String])

    public var title: String {
        switch self {
        case .stripMetadata: return "Strip Metadata"
        case .convertImage: return "Convert Image"
        case .resizeImage: return "Resize Image"
        case .frameScreenshot: return "Frame Screenshot"
        case .mergePDF: return "Merge PDFs"
        case .compressPDF: return "Compress PDF"
        case .ocrPDF: return "OCR PDF → Markdown"
        case .extractPDFText: return "Extract PDF Text"
        case .transcodeVideo: return "Transcode Video"
        case .videoToGIF: return "Video → GIF"
        case .formatJSON: return "Format JSON"
        case .csvToJSON: return "CSV → JSON"
        case .jsonToCSV: return "JSON → CSV"
        case .renamePattern: return "Batch Rename"
        case .checksumManifest: return "SHA-256 Manifest"
        case .shellCommand: return "Shell Command"
        }
    }

    public var subtitle: String {
        switch self {
        case .stripMetadata:
            return "Removes EXIF, GPS, TIFF & IPTC tags"
        case .convertImage(let format, let quality):
            return format.isLossy ? "\(format.displayName) · \(Int((quality * 100).rounded()))%" : format.displayName
        case .resizeImage(let maxDim, let preserve):
            return "Max \(maxDim)px · \(preserve ? "Keep aspect" : "Square bound")"
        case .frameScreenshot(let palette, let padding, let cornerRadius, _):
            return "\(palette.displayName) · \(padding)px pad · \(cornerRadius)px radius"
        case .mergePDF:
            return "Combines queued PDFs in order"
        case .compressPDF(let quality, let maxDPI):
            return "\(maxDPI) DPI · JPEG \(Int((quality * 100).rounded()))%"
        case .ocrPDF:
            return "Vision accurate text recognition"
        case .extractPDFText:
            return "Fast embedded PDFKit text extraction"
        case .transcodeVideo(let preset):
            return preset.displayName
        case .videoToGIF(let fps, let maxWidth, let maxSeconds):
            return "\(Int(fps)) fps · \(maxWidth)px · max \(Int(maxSeconds))s"
        case .formatJSON(let sortKeys, let minified):
            return "\(minified ? "Minified" : "Pretty") · \(sortKeys ? "Sorted keys" : "Keep order")"
        case .csvToJSON:
            return "RFC-4180 CSV to JSON array"
        case .jsonToCSV:
            return "Object array to RFC-4180 CSV"
        case .renamePattern(let template):
            return template
        case .checksumManifest:
            return "Writes SHA256SUMS.txt for outputs"
        case .shellCommand(let executable, let arguments):
            return ([executable] + arguments).joined(separator: " ")
        }
    }

    public var symbolName: String {
        switch self {
        case .stripMetadata: return "shield.lefthalf.filled"
        case .convertImage: return "arrow.triangle.2.circlepath"
        case .resizeImage: return "arrow.up.left.and.arrow.down.right"
        case .frameScreenshot: return "photo.artframe"
        case .mergePDF: return "doc.on.doc"
        case .compressPDF: return "arrow.down.right.and.arrow.up.left"
        case .ocrPDF: return "text.viewfinder"
        case .extractPDFText: return "doc.plaintext"
        case .transcodeVideo: return "film.stack"
        case .videoToGIF: return "sparkles.tv"
        case .formatJSON: return "curlybraces"
        case .csvToJSON: return "tablecells.badge.ellipsis"
        case .jsonToCSV: return "tablecells"
        case .renamePattern: return "character.cursor.ibeam"
        case .checksumManifest: return "number.square"
        case .shellCommand: return "terminal"
        }
    }

    public var isShellCommand: Bool {
        if case .shellCommand = self { return true }
        return false
    }

    public static let libraryTemplates: [StepKind] = [
        .stripMetadata,
        .resizeImage(maxDimension: 2048, preserveAspect: true),
        .convertImage(format: .jpeg, quality: 0.85),
        .frameScreenshot(palette: .obsidian, padding: 72, cornerRadius: 18, shadowRadius: 32),
        .mergePDF,
        .compressPDF(jpegQuality: 0.65, maxDPI: 144),
        .ocrPDF,
        .extractPDFText,
        .transcodeVideo(preset: .compactMP4),
        .videoToGIF(fps: 12, maxWidth: 640, maxSeconds: 12),
        .formatJSON(sortKeys: true, minified: false),
        .csvToJSON,
        .jsonToCSV,
        .renamePattern(template: "{stem}-{index:03}-{hash8}.{ext}"),
        .checksumManifest,
        .shellCommand(executable: "/usr/bin/wc", arguments: ["-c", "{input}"])
    ]
}

public struct PipelineStep: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var kind: StepKind

    public init(id: UUID = UUID(), kind: StepKind) {
        self.id = id
        self.kind = kind
    }
}

public struct Recipe: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var summary: String
    public var symbolName: String
    public var accentHex: String
    public var steps: [PipelineStep]
    public var acceptedCategories: [FileCategory]
    public var isBuiltIn: Bool
    public var outputSuffix: String

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String,
        symbolName: String,
        accentHex: String = "#F97316",
        steps: [PipelineStep],
        acceptedCategories: [FileCategory] = [],
        isBuiltIn: Bool = false,
        outputSuffix: String = "-sluiced"
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.symbolName = symbolName
        self.accentHex = accentHex
        self.steps = steps
        self.acceptedCategories = acceptedCategories
        self.isBuiltIn = isBuiltIn
        self.outputSuffix = outputSuffix
    }

    public var containsShellStep: Bool {
        steps.contains { $0.kind.isShellCommand }
    }

    public func accepts(_ category: FileCategory) -> Bool {
        acceptedCategories.isEmpty || acceptedCategories.contains(category)
    }

    public static let builtInRecipes: [Recipe] = [
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000001")!,
            name: "Privacy Strip & Optimize",
            summary: "Purges EXIF/GPS/TIFF metadata and caps dimensions at 2400px.",
            symbolName: "shield.lefthalf.filled",
            accentHex: "#F97316",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000001")!, kind: .stripMetadata),
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000002")!, kind: .resizeImage(maxDimension: 2400, preserveAspect: true))
            ],
            acceptedCategories: [.image],
            isBuiltIn: true,
            outputSuffix: "-clean"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000002")!,
            name: "Studio Screenshot Frame",
            summary: "Strips metadata and wraps captures on an Obsidian gradient canvas.",
            symbolName: "photo.artframe",
            accentHex: "#FB923C",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000003")!, kind: .stripMetadata),
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000004")!, kind: .frameScreenshot(palette: .obsidian, padding: 72, cornerRadius: 18, shadowRadius: 32))
            ],
            acceptedCategories: [.image],
            isBuiltIn: true,
            outputSuffix: "-framed"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000003")!,
            name: "Merge PDFs",
            summary: "Concatenates multiple PDF documents into one ordered file.",
            symbolName: "doc.on.doc",
            accentHex: "#94A3B8",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000005")!, kind: .mergePDF)
            ],
            acceptedCategories: [.pdf],
            isBuiltIn: true,
            outputSuffix: "-merged"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000004")!,
            name: "PDF Shrink & Clean",
            summary: "Re-encodes PDF pages at 144 DPI JPEG for nimble sharing.",
            symbolName: "arrow.down.right.and.arrow.up.left",
            accentHex: "#38BDF8",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000006")!, kind: .compressPDF(jpegQuality: 0.65, maxDPI: 144))
            ],
            acceptedCategories: [.pdf],
            isBuiltIn: true,
            outputSuffix: "-compact"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000005")!,
            name: "PDF to Markdown (OCR)",
            summary: "Extracts scanned or printed PDF pages to clean Markdown via Vision.",
            symbolName: "text.viewfinder",
            accentHex: "#A78BFA",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000007")!, kind: .ocrPDF)
            ],
            acceptedCategories: [.pdf],
            isBuiltIn: true,
            outputSuffix: "-ocr"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000006")!,
            name: "Video → Crisp GIF",
            summary: "Converts short clips into smooth looping GIFs at 12 fps.",
            symbolName: "sparkles.tv",
            accentHex: "#F472B6",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000008")!, kind: .videoToGIF(fps: 12, maxWidth: 640, maxSeconds: 12))
            ],
            acceptedCategories: [.video],
            isBuiltIn: true,
            outputSuffix: "-loop"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000007")!,
            name: "Video → Compact MP4",
            summary: "Transcodes footage natively to share-ready 720p H.264 MP4.",
            symbolName: "film.stack",
            accentHex: "#34D399",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000009")!, kind: .transcodeVideo(preset: .compactMP4))
            ],
            acceptedCategories: [.video],
            isBuiltIn: true,
            outputSuffix: "-720p"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000008")!,
            name: "JSON / CSV Swiss Knife",
            summary: "Formats & sorts JSON keys cleanly, or parses RFC-4180 CSV into JSON.",
            symbolName: "curlybraces",
            accentHex: "#FBBF24",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000010")!, kind: .formatJSON(sortKeys: true, minified: false))
            ],
            acceptedCategories: [.data, .text],
            isBuiltIn: true,
            outputSuffix: "-formatted"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000009")!,
            name: "CSV → JSON",
            summary: "Converts RFC-4180 CSV spreadsheets (quoted commas/newlines) to JSON.",
            symbolName: "tablecells.badge.ellipsis",
            accentHex: "#F59E0B",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000011")!, kind: .csvToJSON)
            ],
            acceptedCategories: [.data, .text],
            isBuiltIn: true,
            outputSuffix: "-data"
        ),
        Recipe(
            id: UUID(uuidString: "A1100001-0000-4000-8000-000000000010")!,
            name: "Batch Rename + SHA-256",
            summary: "Applies `{stem}-{index:03}-{hash8}` names and writes SHA256SUMS.txt.",
            symbolName: "number.square",
            accentHex: "#60A5FA",
            steps: [
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000012")!, kind: .renamePattern(template: "{stem}-{index:03}-{hash8}.{ext}")),
                PipelineStep(id: UUID(uuidString: "B1100001-0000-4000-8000-000000000013")!, kind: .checksumManifest)
            ],
            acceptedCategories: [],
            isBuiltIn: true,
            outputSuffix: ""
        )
    ]
}

public enum RecipeRecommender {
    public static func recommend(for files: [FileMetadata], from recipes: [Recipe]) -> [Recipe] {
        guard !files.isEmpty else { return [] }
        let categories = Set(files.map { $0.kind.category })
        let hasCSV = files.contains { $0.kind == .csv }
        let hasJSON = files.contains { $0.kind == .json }
        let hasSensitiveImage = files.contains { $0.kind.isImage && $0.hasSensitiveMetadata }
        let pdfCount = files.filter { $0.kind.isPDF }.count

        let scored: [(Recipe, Int)] = recipes.compactMap { recipe in
            var score = 0

            if recipe.acceptedCategories.isEmpty {
                score += 10
            } else {
                let matchingCount = files.filter { recipe.accepts($0.kind.category) }.count
                if matchingCount == 0 { return nil }
                score += matchingCount * 30
                if categories.allSatisfy({ recipe.accepts($0) }) {
                    score += 40
                }
            }

            if hasSensitiveImage && recipe.steps.contains(where: {
                if case .stripMetadata = $0.kind { return true }
                return false
            }) {
                score += 50
            }

            if pdfCount >= 2 && recipe.steps.contains(where: {
                if case .mergePDF = $0.kind { return true }
                return false
            }) {
                score += 80
            }

            if hasCSV && recipe.steps.contains(where: {
                if case .csvToJSON = $0.kind { return true }
                return false
            }) {
                score += 75
            }

            if hasJSON && recipe.steps.contains(where: {
                if case .formatJSON = $0.kind { return true }
                return false
            }) {
                score += 65
            }

            return (recipe, score)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.name < rhs.0.name
            }
            .map(\.0)
    }
}

public enum OutputDestinationMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case alongsideOriginal
    case dedicatedFolder

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .alongsideOriginal: return "Alongside original files"
        case .dedicatedFolder: return "Dedicated output folder"
        }
    }
}

public struct PipelineOptions: Codable, Sendable, Equatable {
    public var outputMode: OutputDestinationMode
    public var dedicatedOutputFolder: URL?
    public var suffixOverride: String?
    public var allowShellCommands: Bool
    public var approvedShellStepIDs: Set<UUID>

    public init(
        outputMode: OutputDestinationMode = .alongsideOriginal,
        dedicatedOutputFolder: URL? = nil,
        suffixOverride: String? = nil,
        allowShellCommands: Bool = false,
        approvedShellStepIDs: Set<UUID> = []
    ) {
        self.outputMode = outputMode
        self.dedicatedOutputFolder = dedicatedOutputFolder
        self.suffixOverride = suffixOverride
        self.allowShellCommands = allowShellCommands
        self.approvedShellStepIDs = approvedShellStepIDs
    }
}

public struct OutputArtifact: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let sourceURLs: [URL]
    public let outputURL: URL
    public let fileName: String
    public let byteSize: Int64
    public let sha256: String
    public let notes: [String]

    public init(
        id: UUID = UUID(),
        sourceURLs: [URL],
        outputURL: URL,
        fileName: String,
        byteSize: Int64,
        sha256: String,
        notes: [String] = []
    ) {
        self.id = id
        self.sourceURLs = sourceURLs
        self.outputURL = outputURL
        self.fileName = fileName
        self.byteSize = byteSize
        self.sha256 = sha256
        self.notes = notes
    }
}

public struct StepLogEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let stepTitle: String
    public let durationMS: Int
    public let message: String
    public let succeeded: Bool

    public init(
        id: UUID = UUID(),
        stepTitle: String,
        durationMS: Int,
        message: String,
        succeeded: Bool = true
    ) {
        self.id = id
        self.stepTitle = stepTitle
        self.durationMS = durationMS
        self.message = message
        self.succeeded = succeeded
    }
}

public struct RunReceipt: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let recipeID: UUID
    public let recipeName: String
    public let startedAt: Date
    public let finishedAt: Date
    public let inputCount: Int
    public let beforeBytes: Int64
    public let afterBytes: Int64
    public let artifacts: [OutputArtifact]
    public let stepLogs: [StepLogEntry]
    public let warnings: [String]
    public var wasUndone: Bool

    public init(
        id: UUID = UUID(),
        recipeID: UUID,
        recipeName: String,
        startedAt: Date,
        finishedAt: Date,
        inputCount: Int,
        beforeBytes: Int64,
        afterBytes: Int64,
        artifacts: [OutputArtifact],
        stepLogs: [StepLogEntry],
        warnings: [String] = [],
        wasUndone: Bool = false
    ) {
        self.id = id
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.inputCount = inputCount
        self.beforeBytes = beforeBytes
        self.afterBytes = afterBytes
        self.artifacts = artifacts
        self.stepLogs = stepLogs
        self.warnings = warnings
        self.wasUndone = wasUndone
    }

    public var savingsBytes: Int64 { beforeBytes - afterBytes }

    public var savingsPercent: Double {
        guard beforeBytes > 0 else { return 0 }
        return (Double(savingsBytes) / Double(beforeBytes)) * 100.0
    }

    public var durationSeconds: Double {
        max(0, finishedAt.timeIntervalSince(startedAt))
    }
}

public struct JobProgress: Sendable, Equatable {
    public let recipeName: String
    public let fraction: Double
    public let currentStepTitle: String
    public let currentFileName: String
    public let completedItems: Int
    public let totalItems: Int

    public init(
        recipeName: String,
        fraction: Double,
        currentStepTitle: String,
        currentFileName: String,
        completedItems: Int,
        totalItems: Int
    ) {
        self.recipeName = recipeName
        self.fraction = max(0, min(1, fraction))
        self.currentStepTitle = currentStepTitle
        self.currentFileName = currentFileName
        self.completedItems = completedItems
        self.totalItems = totalItems
    }
}
