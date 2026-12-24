import Foundation

public enum PipelineEngineError: LocalizedError, Sendable {
    case noInputFiles
    case shellCommandsDisabled
    case shellCommandBlocked(String)
    case shellCommandUnapproved(String)
    case shellCommandFailed(Int32, String)
    case unsupportedInput(String)
    case stepFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .noInputFiles:
            return "Add at least one file before running a recipe."
        case .shellCommandsDisabled:
            return "Custom shell steps are disabled in Settings."
        case .shellCommandBlocked(let reason):
            return "Shell command blocked: \(reason)"
        case .shellCommandUnapproved(let preview):
            return "Shell command requires explicit confirmation: \(preview)"
        case .shellCommandFailed(let code, let stderr):
            return stderr.isEmpty ? "Shell command exited with status \(code)." : "Shell command failed (\(code)): \(stderr)"
        case .unsupportedInput(let message):
            return message
        case .stepFailed(let step, let message):
            return "\(step): \(message)"
        }
    }
}

public actor PipelineEngine {
    public typealias TrashHandler = @Sendable (URL) throws -> Void

    private let receiptsURL: URL
    private let trashHandler: TrashHandler

    public init(receiptsURL: URL? = nil, trashHandler: TrashHandler? = nil) {
        if let receiptsURL {
            self.receiptsURL = receiptsURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.receiptsURL = appSupport
                .appendingPathComponent("Sluice", isDirectory: true)
                .appendingPathComponent("receipts.json")
        }
        self.trashHandler = trashHandler ?? { url in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    // MARK: - Persistence

    public func loadReceipts() -> [RunReceipt] {
        guard FileManager.default.fileExists(atPath: receiptsURL.path),
              let data = try? Data(contentsOf: receiptsURL) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([RunReceipt].self, from: data)) ?? []
    }

    public func saveReceipts(_ receipts: [RunReceipt]) throws {
        let dir = receiptsURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(receipts)
        try data.write(to: receiptsURL, options: .atomic)
    }

    public func clearReceipts() throws {
        try saveReceipts([])
    }

    // MARK: - Execution

    private struct WorkingItem {
        let sourceURLs: [URL]
        let originalURL: URL
        var stagedURL: URL
        var kind: FileKind
        var outputExtension: String
        var overrideBaseName: String?
        var notes: [String]
        var modified: Bool
    }

    public func execute(
        recipe: Recipe,
        inputURLs: [URL],
        options: PipelineOptions = PipelineOptions(),
        onProgress: (@Sendable (JobProgress) -> Void)? = nil
    ) async throws -> RunReceipt {
        let standardizedInputs = inputURLs.map(\.standardizedFileURL)
        guard !standardizedInputs.isEmpty else {
            throw PipelineEngineError.noInputFiles
        }

        let startedAt = Date()
        let fileManager = FileManager.default
        let stagingDir = fileManager.temporaryDirectory
            .appendingPathComponent("io.github.solomonriaz.sluice.stage-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer {
            try? fileManager.removeItem(at: stagingDir)
        }

        var stepLogs: [StepLogEntry] = []
        var warnings: [String] = []

        // Inspect all inputs up front for byte counts & type metadata
        var items: [WorkingItem] = []
        var beforeBytes: Int64 = 0
        for (idx, url) in standardizedInputs.enumerated() {
            let meta = try FileInspector.inspect(url)
            beforeBytes += meta.byteSize

            let stagedCopy = stagingDir.appendingPathComponent("in-\(idx)-\(url.lastPathComponent)")
            try fileManager.copyItem(at: url, to: stagedCopy)
            items.append(
                WorkingItem(
                    sourceURLs: [url],
                    originalURL: url,
                    stagedURL: stagedCopy,
                    kind: meta.kind,
                    outputExtension: url.pathExtension.lowercased(),
                    overrideBaseName: nil,
                    notes: [],
                    modified: false
                )
            )
        }

        let totalSteps = max(1, recipe.steps.count)
        var shouldWriteChecksumManifest = false
        var checksumStepStart: Date?

        for (stepIndex, step) in recipe.steps.enumerated() {
            let stepStart = Date()

            switch step.kind {
            case .checksumManifest:
                shouldWriteChecksumManifest = true
                checksumStepStart = stepStart
                continue

            case .mergePDF:
                let pdfItems = items.filter { $0.kind.isPDF }
                guard !pdfItems.isEmpty else {
                    throw PipelineEngineError.unsupportedInput("Merge PDFs requires at least one PDF file.")
                }
                let nonPDFCount = items.count - pdfItems.count
                if nonPDFCount > 0 {
                    warnings.append("Skipped \(nonPDFCount) non-PDF file(s) during merge.")
                }

                onProgress?(
                    JobProgress(
                        recipeName: recipe.name,
                        fraction: Double(stepIndex) / Double(totalSteps),
                        currentStepTitle: step.kind.title,
                        currentFileName: "\(pdfItems.count) PDFs",
                        completedItems: 0,
                        totalItems: pdfItems.count
                    )
                )

                let mergeResult = try PDFProcessor.merge(urls: pdfItems.map(\.stagedURL))
                let mergedURL = stagingDir.appendingPathComponent("merged-\(UUID().uuidString).pdf")
                try mergeResult.data.write(to: mergedURL, options: .atomic)

                let firstOriginal = pdfItems[0].originalURL
                items = [
                    WorkingItem(
                        sourceURLs: pdfItems.flatMap(\.sourceURLs),
                        originalURL: firstOriginal,
                        stagedURL: mergedURL,
                        kind: .pdf,
                        outputExtension: "pdf",
                        overrideBaseName: "\(firstOriginal.deletingPathExtension().lastPathComponent)-merged",
                        notes: ["Merged \(pdfItems.count) PDFs (\(mergeResult.totalPages) pages)"],
                        modified: true
                    )
                ]

                let elapsed = elapsedMS(since: stepStart)
                stepLogs.append(StepLogEntry(
                    stepTitle: step.kind.title,
                    durationMS: elapsed,
                    message: "Combined \(pdfItems.count) PDFs into \(mergeResult.totalPages) pages."
                ))

            default:
                // Per-item transformation loop
                var processedCount = 0
                var stepMessages: [String] = []

                for idx in items.indices {
                    onProgress?(
                        JobProgress(
                            recipeName: recipe.name,
                            fraction: (Double(stepIndex) + Double(idx) / Double(max(1, items.count))) / Double(totalSteps),
                            currentStepTitle: step.kind.title,
                            currentFileName: items[idx].originalURL.lastPathComponent,
                            completedItems: idx,
                            totalItems: items.count
                        )
                    )

                    let message = try await applyPerItemStep(
                        step: step,
                        item: &items[idx],
                        itemIndex: idx + 1,
                        stagingDir: stagingDir,
                        options: options,
                        warnings: &warnings,
                        runDate: startedAt
                    )
                    if let message {
                        stepMessages.append(message)
                    }
                    processedCount += 1
                }

                let elapsed = elapsedMS(since: stepStart)
                let summaryMessage = stepMessages.first.map { first in
                    stepMessages.count == 1 ? first : "\(first) (+\(stepMessages.count - 1) more)"
                } ?? "Processed \(processedCount) item(s)."

                stepLogs.append(StepLogEntry(
                    stepTitle: step.kind.title,
                    durationMS: elapsed,
                    message: summaryMessage
                ))
            }
        }

        // Move staged outputs to final collision-safe destinations
        var reservedURLs = Set<URL>()
        var artifacts: [OutputArtifact] = []
        var afterBytes: Int64 = 0
        let suffix = options.suffixOverride ?? recipe.outputSuffix

        for item in items {
            let destDir = resolvedDestinationDirectory(for: item.originalURL, options: options)
            try fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)

            let finalURL = FileInspector.uniqueOutputURL(
                for: item.originalURL,
                outputDirectory: destDir,
                suffix: suffix,
                overrideBaseName: item.overrideBaseName,
                newExtension: item.outputExtension,
                reservedURLs: reservedURLs,
                fileManager: fileManager
            )
            reservedURLs.insert(finalURL)

            try moveFileSafely(from: item.stagedURL, to: finalURL, fileManager: fileManager)

            let outMeta = try FileInspector.inspect(finalURL)
            afterBytes += outMeta.byteSize

            artifacts.append(
                OutputArtifact(
                    sourceURLs: item.sourceURLs,
                    outputURL: finalURL,
                    fileName: finalURL.lastPathComponent,
                    byteSize: outMeta.byteSize,
                    sha256: outMeta.sha256,
                    notes: item.notes
                )
            )
        }

        // Optional SHA256SUMS.txt manifest covering all emitted artifacts
        if shouldWriteChecksumManifest && !artifacts.isEmpty {
            let manifestStart = checksumStepStart ?? Date()
            let manifestDir = artifacts[0].outputURL.deletingLastPathComponent()
            let manifestData = DataTransformer.checksumManifest(
                entries: artifacts.map { (fileName: $0.fileName, sha256: $0.sha256) }
            )
            let manifestURL = FileInspector.uniqueOutputURL(
                for: manifestDir.appendingPathComponent("SHA256SUMS.txt"),
                outputDirectory: manifestDir,
                suffix: "",
                overrideBaseName: "SHA256SUMS",
                newExtension: "txt",
                reservedURLs: reservedURLs,
                fileManager: fileManager
            )
            try manifestData.write(to: manifestURL, options: .atomic)
            let manifestHash = FileInspector.sha256(data: manifestData)
            let manifestSize = Int64(manifestData.count)
            afterBytes += manifestSize

            artifacts.append(
                OutputArtifact(
                    sourceURLs: standardizedInputs,
                    outputURL: manifestURL,
                    fileName: manifestURL.lastPathComponent,
                    byteSize: manifestSize,
                    sha256: manifestHash,
                    notes: ["SHA-256 manifest for \(artifacts.count) output file(s)"]
                )
            )

            stepLogs.append(StepLogEntry(
                stepTitle: StepKind.checksumManifest.title,
                durationMS: elapsedMS(since: manifestStart),
                message: "Generated \(manifestURL.lastPathComponent) with \(artifacts.count - 1) checksums."
            ))
        }

        onProgress?(
            JobProgress(
                recipeName: recipe.name,
                fraction: 1.0,
                currentStepTitle: "Complete",
                currentFileName: "",
                completedItems: artifacts.count,
                totalItems: artifacts.count
            )
        )

        let receipt = RunReceipt(
            recipeID: recipe.id,
            recipeName: recipe.name,
            startedAt: startedAt,
            finishedAt: Date(),
            inputCount: standardizedInputs.count,
            beforeBytes: beforeBytes,
            afterBytes: afterBytes,
            artifacts: artifacts,
            stepLogs: stepLogs,
            warnings: warnings,
            wasUndone: false
        )

        var history = loadReceipts()
        history.insert(receipt, at: 0)
        try saveReceipts(history)

        return receipt
    }

    // MARK: - Rollback / Undo (Trash Only)

    @discardableResult
    public func undoReceipt(_ receiptID: UUID) throws -> [URL] {
        var history = loadReceipts()
        guard let index = history.firstIndex(where: { $0.id == receiptID }) else {
            return []
        }
        guard !history[index].wasUndone else {
            return []
        }

        var trashed: [URL] = []
        for artifact in history[index].artifacts {
            if FileManager.default.fileExists(atPath: artifact.outputURL.path) {
                try trashHandler(artifact.outputURL)
                trashed.append(artifact.outputURL)
            }
        }

        history[index].wasUndone = true
        try saveReceipts(history)
        return trashed
    }

    // MARK: - Per-Item Step Dispatch

    private func applyPerItemStep(
        step: PipelineStep,
        item: inout WorkingItem,
        itemIndex: Int,
        stagingDir: URL,
        options: PipelineOptions,
        warnings: inout [String],
        runDate: Date
    ) async throws -> String? {
        switch step.kind {
        case .stripMetadata:
            guard item.kind.isImage else {
                warnings.append("Skipped metadata strip on non-image \(item.originalURL.lastPathComponent).")
                return "Skipped non-image"
            }
            let inputData = try Data(contentsOf: item.stagedURL)
            let result = try ImageProcessor.stripMetadata(from: inputData)
            let nextURL = stagingDir.appendingPathComponent("strip-\(UUID().uuidString).\(result.format.fileExtension)")
            try result.data.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = result.format.fileExtension
            item.kind = kindForImageFormat(result.format)
            item.modified = true
            if result.didFallback {
                warnings.append("Codec fallback applied; saved as \(result.format.displayName).")
            }
            let note = result.strippedKeys.isEmpty
                ? "Re-encoded clean container"
                : "Stripped \(result.strippedKeys.joined(separator: ", "))"
            item.notes.append(note)
            return note

        case .convertImage(let format, let quality):
            guard item.kind.isImage else {
                warnings.append("Skipped image conversion on non-image \(item.originalURL.lastPathComponent).")
                return "Skipped non-image"
            }
            let inputData = try Data(contentsOf: item.stagedURL)
            let result = try ImageProcessor.convert(data: inputData, to: format, quality: quality)
            let nextURL = stagingDir.appendingPathComponent("conv-\(UUID().uuidString).\(result.usedFormat.fileExtension)")
            try result.data.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = result.usedFormat.fileExtension
            item.kind = kindForImageFormat(result.usedFormat)
            item.modified = true
            if result.didFallback {
                warnings.append("\(format.displayName) encoder unavailable; fell back to \(result.usedFormat.displayName).")
            }
            let note = "Converted to \(result.usedFormat.displayName)"
            item.notes.append(note)
            return note

        case .resizeImage(let maxDimension, let preserveAspect):
            guard item.kind.isImage else {
                warnings.append("Skipped resize on non-image \(item.originalURL.lastPathComponent).")
                return "Skipped non-image"
            }
            let inputData = try Data(contentsOf: item.stagedURL)
            let result = try ImageProcessor.resize(
                data: inputData,
                maxDimension: maxDimension,
                preserveAspect: preserveAspect
            )
            let nextURL = stagingDir.appendingPathComponent("resize-\(UUID().uuidString).\(result.format.fileExtension)")
            try result.data.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = result.format.fileExtension
            item.kind = kindForImageFormat(result.format)
            item.modified = true
            let note = "Resized to \(result.width)×\(result.height)"
            item.notes.append(note)
            return note

        case .frameScreenshot(let palette, let padding, let cornerRadius, let shadowRadius):
            guard item.kind.isImage else {
                throw PipelineEngineError.unsupportedInput("Frame Screenshot requires an image file.")
            }
            let inputData = try Data(contentsOf: item.stagedURL)
            let framedData = try ImageProcessor.frameScreenshot(
                data: inputData,
                palette: palette,
                padding: padding,
                cornerRadius: cornerRadius,
                shadowRadius: shadowRadius
            )
            let nextURL = stagingDir.appendingPathComponent("frame-\(UUID().uuidString).png")
            try framedData.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "png"
            item.kind = .png
            item.modified = true
            let note = "Framed with \(palette.displayName)"
            item.notes.append(note)
            return note

        case .compressPDF(let jpegQuality, let maxDPI):
            guard item.kind.isPDF else {
                throw PipelineEngineError.unsupportedInput("Compress PDF requires a PDF file.")
            }
            let result = try PDFProcessor.compress(url: item.stagedURL, jpegQuality: jpegQuality, maxDPI: maxDPI)
            let nextURL = stagingDir.appendingPathComponent("pdf-\(UUID().uuidString).pdf")
            try result.data.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "pdf"
            item.kind = .pdf
            item.modified = true
            let note = "Compressed \(result.pageCount) page(s) at \(maxDPI) DPI"
            item.notes.append(note)
            return note

        case .ocrPDF:
            guard item.kind.isPDF else {
                throw PipelineEngineError.unsupportedInput("OCR PDF requires a PDF file.")
            }
            let result = try PDFProcessor.ocrToMarkdown(url: item.stagedURL)
            let nextURL = stagingDir.appendingPathComponent("ocr-\(UUID().uuidString).md")
            try Data(result.markdown.utf8).write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "md"
            item.kind = .markdown
            item.modified = true
            let note = "OCR extracted \(result.pageCount) page(s) to Markdown"
            item.notes.append(note)
            return note

        case .extractPDFText:
            guard item.kind.isPDF else {
                throw PipelineEngineError.unsupportedInput("Extract PDF Text requires a PDF file.")
            }
            let text = try PDFProcessor.extractText(from: item.stagedURL)
            let nextURL = stagingDir.appendingPathComponent("text-\(UUID().uuidString).txt")
            try Data(text.utf8).write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "txt"
            item.kind = .text
            item.modified = true
            let note = "Extracted embedded PDF text"
            item.notes.append(note)
            return note

        case .transcodeVideo(let preset):
            let nextURL = stagingDir.appendingPathComponent("media-\(UUID().uuidString).\(preset.fileExtension)")
            let note = try await MediaProcessor.transcode(
                inputURL: item.stagedURL,
                outputURL: nextURL,
                preset: preset
            )
            item.stagedURL = nextURL
            item.outputExtension = preset.fileExtension
            item.kind = preset.isAudioOnly ? .m4a : (preset.fileExtension == "mov" ? .mov : .mp4)
            item.modified = true
            item.notes.append(note)
            return note

        case .videoToGIF(let fps, let maxWidth, let maxSeconds):
            let nextURL = stagingDir.appendingPathComponent("gif-\(UUID().uuidString).gif")
            let frames = try await MediaProcessor.videoToGIF(
                inputURL: item.stagedURL,
                outputURL: nextURL,
                fps: fps,
                maxWidth: maxWidth,
                maxSeconds: maxSeconds
            )
            item.stagedURL = nextURL
            item.outputExtension = "gif"
            item.kind = .gif
            item.modified = true
            let note = "Exported \(frames)-frame GIF"
            item.notes.append(note)
            return note

        case .formatJSON(let sortKeys, let minified):
            let inputData = try Data(contentsOf: item.stagedURL)
            let outputData: Data
            let note: String
            if item.kind == .csv {
                outputData = try DataTransformer.csvToJSON(
                    inputData,
                    pretty: !minified,
                    sortKeys: sortKeys,
                    delimiter: csvDelimiter(for: item.stagedURL)
                )
                note = "Parsed CSV → JSON"
            } else {
                outputData = try DataTransformer.formatJSON(inputData, sortKeys: sortKeys, minified: minified)
                note = minified ? "Minified JSON" : "Formatted JSON"
            }
            let nextURL = stagingDir.appendingPathComponent("json-\(UUID().uuidString).json")
            try outputData.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "json"
            item.kind = .json
            item.modified = true
            item.notes.append(note)
            return note

        case .csvToJSON:
            let inputData = try Data(contentsOf: item.stagedURL)
            let outputData = try DataTransformer.csvToJSON(
                inputData,
                pretty: true,
                sortKeys: true,
                delimiter: csvDelimiter(for: item.stagedURL)
            )
            let nextURL = stagingDir.appendingPathComponent("csv2json-\(UUID().uuidString).json")
            try outputData.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "json"
            item.kind = .json
            item.modified = true
            let note = "Converted CSV → JSON"
            item.notes.append(note)
            return note

        case .jsonToCSV:
            let inputData = try Data(contentsOf: item.stagedURL)
            let outputData = try DataTransformer.jsonToCSV(inputData)
            let nextURL = stagingDir.appendingPathComponent("json2csv-\(UUID().uuidString).csv")
            try outputData.write(to: nextURL, options: .atomic)
            item.stagedURL = nextURL
            item.outputExtension = "csv"
            item.kind = .csv
            item.modified = true
            let note = "Converted JSON → CSV"
            item.notes.append(note)
            return note

        case .renamePattern(let template):
            let currentHash = try FileInspector.sha256(of: item.stagedURL)
            let sourceWithCurrentExt: URL
            if !item.outputExtension.isEmpty {
                sourceWithCurrentExt = item.originalURL.deletingPathExtension().appendingPathExtension(item.outputExtension)
            } else {
                sourceWithCurrentExt = item.originalURL
            }
            let renderedName = DataTransformer.renderRenameTemplate(
                template,
                sourceURL: sourceWithCurrentExt,
                index: itemIndex,
                date: runDate,
                hash8: String(currentHash.prefix(8))
            )
            let renderedURL = URL(fileURLWithPath: renderedName)
            item.overrideBaseName = renderedURL.deletingPathExtension().lastPathComponent
            if !renderedURL.pathExtension.isEmpty {
                item.outputExtension = renderedURL.pathExtension
            }
            item.modified = true
            let note = "Renamed → \(renderedName)"
            item.notes.append(note)
            return note

        case .shellCommand(let executable, let arguments):
            guard options.allowShellCommands else {
                throw PipelineEngineError.shellCommandsDisabled
            }
            let assessment = ShellSafetyEvaluator.evaluate(executable: executable, arguments: arguments)
            guard assessment.isRunnable else {
                throw PipelineEngineError.shellCommandBlocked(assessment.reasons.joined(separator: " "))
            }
            guard options.approvedShellStepIDs.contains(step.id) else {
                throw PipelineEngineError.shellCommandUnapproved(assessment.commandPreview)
            }

            let outURL = stagingDir.appendingPathComponent(
                "shell-\(UUID().uuidString).\(item.outputExtension.isEmpty ? "out" : item.outputExtension)"
            )
            let resolvedArgs = arguments.map { arg in
                arg
                    .replacingOccurrences(of: "{input}", with: item.stagedURL.path)
                    .replacingOccurrences(of: "{output}", with: outURL.path)
            }

            let result = try runProcess(executable: executable, arguments: resolvedArgs)
            if result.exitCode != 0 {
                throw PipelineEngineError.shellCommandFailed(result.exitCode, result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }

            if FileManager.default.fileExists(atPath: outURL.path) {
                item.stagedURL = outURL
                item.modified = true
            }
            let note = "Ran \(URL(fileURLWithPath: executable).lastPathComponent)"
            item.notes.append(note)
            return note

        case .mergePDF, .checksumManifest:
            return nil
        }
    }

    // MARK: - Helpers

    private func resolvedDestinationDirectory(for sourceURL: URL, options: PipelineOptions) -> URL {
        if options.outputMode == .dedicatedFolder, let folder = options.dedicatedOutputFolder {
            return folder.standardizedFileURL
        }
        return sourceURL.deletingLastPathComponent().standardizedFileURL
    }

    private func moveFileSafely(from source: URL, to destination: URL, fileManager: FileManager) throws {
        do {
            try fileManager.moveItem(at: source, to: destination)
        } catch {
            // Fallback across volumes: copy cleanly then delete temporary staged copy.
            try fileManager.copyItem(at: source, to: destination)
            try? fileManager.removeItem(at: source)
        }
    }

    /// `.tsv` files are classified as `.csv`, so pick the delimiter from the file extension.
    private func csvDelimiter(for url: URL) -> Character {
        url.pathExtension.lowercased() == "tsv" ? "\t" : ","
    }

    private func kindForImageFormat(_ format: ImageOutputFormat) -> FileKind {
        switch format {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .tiff: return .tiff
        }
    }

    private func elapsedMS(since date: Date) -> Int {
        max(0, Int((Date().timeIntervalSince(date) * 1000.0).rounded()))
    }

    private final class OutputBox: @unchecked Sendable {
        var data = Data()
    }

    private func runProcess(executable: String, arguments: [String]) throws -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        if executable.contains("/") {
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [executable] + arguments
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        // Read both pipes concurrently to prevent 64KB buffer deadlocks.
        let stdoutBox = OutputBox()
        let stderrBox = OutputBox()
        let stdoutHandle = stdoutPipe.fileHandleForReading
        let stderrHandle = stderrPipe.fileHandleForReading
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBox.data = stdoutHandle.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBox.data = stderrHandle.readDataToEndOfFile()
            group.leave()
        }

        process.waitUntilExit()
        group.wait()

        return (
            exitCode: process.terminationStatus,
            stdout: String(data: stdoutBox.data, encoding: .utf8) ?? "",
            stderr: String(data: stderrBox.data, encoding: .utf8) ?? ""
        )
    }
}
