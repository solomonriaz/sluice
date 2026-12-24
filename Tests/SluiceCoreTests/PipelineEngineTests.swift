import XCTest
import Foundation
import CoreGraphics
import PDFKit
import SluiceCore

final class PipelineEngineTests: XCTestCase {
    private final class TrashedRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var urls: [URL] = []

        func record(_ url: URL) {
            lock.lock()
            urls.append(url)
            lock.unlock()
            try? FileManager.default.removeItem(at: url)
        }
    }

    func testFormatRenameManifestAndUndoFlow() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-engine-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let inputURL = dir.appendingPathComponent("raw.json")
        let originalBytes = Data("{\"b\":2,\"a\":1}".utf8)
        try originalBytes.write(to: inputURL)

        let receiptsURL = dir.appendingPathComponent("receipts.json")
        let recorder = TrashedRecorder()
        let engine = PipelineEngine(receiptsURL: receiptsURL) { url in
            recorder.record(url)
        }

        let recipe = Recipe(
            name: "Format + Rename + Hash",
            summary: "Test recipe",
            symbolName: "curlybraces",
            steps: [
                PipelineStep(kind: .formatJSON(sortKeys: true, minified: false)),
                PipelineStep(kind: .renamePattern(template: "clean-{index:03}-{hash8}.{ext}")),
                PipelineStep(kind: .checksumManifest)
            ]
        )

        let receipt = try await engine.execute(recipe: recipe, inputURLs: [inputURL])
        XCTAssertEqual(receipt.artifacts.count, 2)
        XCTAssertFalse(receipt.wasUndone)

        // Original input file must remain completely intact
        XCTAssertEqual(try Data(contentsOf: inputURL), originalBytes)

        let jsonArtifact = try XCTUnwrap(receipt.artifacts.first { $0.fileName.hasSuffix(".json") })
        let manifestArtifact = try XCTUnwrap(receipt.artifacts.first { $0.fileName.hasPrefix("SHA256SUMS") })

        XCTAssertTrue(jsonArtifact.fileName.hasPrefix("clean-001-"))
        let actualHash = try FileInspector.sha256(of: jsonArtifact.outputURL)
        XCTAssertEqual(jsonArtifact.sha256, actualHash)

        let manifestText = try String(contentsOf: manifestArtifact.outputURL, encoding: .utf8)
        XCTAssertTrue(manifestText.contains("\(actualHash)  \(jsonArtifact.fileName)"))

        // Atomic persistence across new engine instances
        let reloadedEngine = PipelineEngine(receiptsURL: receiptsURL)
        let persisted = await reloadedEngine.loadReceipts()
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted.first?.id, receipt.id)

        // Undo moves generated outputs via trash handler without touching original input
        let trashed = try await engine.undoReceipt(receipt.id)
        XCTAssertEqual(trashed.count, 2)
        XCTAssertEqual(recorder.urls.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: inputURL.path))

        let afterUndo = await engine.loadReceipts()
        XCTAssertEqual(afterUndo.first?.wasUndone, true)
    }

    func testShellStepGatingAndBlocking() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-shell-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let inputURL = dir.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: inputURL)

        let engine = PipelineEngine(receiptsURL: dir.appendingPathComponent("receipts.json"))
        let dangerousStep = PipelineStep(kind: .shellCommand(executable: "rm", arguments: ["-rf", "{input}"]))
        let dangerousRecipe = Recipe(
            name: "Bad",
            summary: "Should be blocked",
            symbolName: "terminal",
            steps: [dangerousStep]
        )

        // Disabled by default
        do {
            _ = try await engine.execute(recipe: dangerousRecipe, inputURLs: [inputURL])
            XCTFail("Expected shellCommandsDisabled")
        } catch PipelineEngineError.shellCommandsDisabled {
            // ok
        }

        // Blocked even when enabled + approved
        var opts = PipelineOptions(allowShellCommands: true, approvedShellStepIDs: [dangerousStep.id])
        do {
            _ = try await engine.execute(recipe: dangerousRecipe, inputURLs: [inputURL], options: opts)
            XCTFail("Expected shellCommandBlocked")
        } catch PipelineEngineError.shellCommandBlocked {
            // ok
        }

        // Harmless echo requires explicit approval
        let safeStep = PipelineStep(kind: .shellCommand(executable: "/bin/echo", arguments: ["ok"]))
        let safeRecipe = Recipe(name: "Safe Echo", summary: "ok", symbolName: "terminal", steps: [safeStep])
        opts.approvedShellStepIDs = []
        do {
            _ = try await engine.execute(recipe: safeRecipe, inputURLs: [inputURL], options: opts)
            XCTFail("Expected shellCommandUnapproved")
        } catch PipelineEngineError.shellCommandUnapproved {
            // ok
        }
    }

    func testCSVToJSONUsesTabDelimiterForTSVInputs() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-tsv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let inputURL = dir.appendingPathComponent("people.tsv")
        try Data("name\tcity\nAda\tLondon, UK\n".utf8).write(to: inputURL)

        let engine = PipelineEngine(receiptsURL: dir.appendingPathComponent("receipts.json"))
        let recipe = try XCTUnwrap(Recipe.builtInRecipes.first { $0.name == "CSV → JSON" })
        let receipt = try await engine.execute(recipe: recipe, inputURLs: [inputURL])

        let output = try Data(contentsOf: try XCTUnwrap(receipt.artifacts.first).outputURL)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: output) as? [[String: String]])
        XCTAssertEqual(rows, [["name": "Ada", "city": "London, UK"]])
    }

    func testMergePDFRecipeEndToEnd() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sluice-merge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        func makePDF(_ name: String) throws -> URL {
            let url = dir.appendingPathComponent(name)
            var box = CGRect(x: 0, y: 0, width: 120, height: 120)
            let consumer = try XCTUnwrap(CGDataConsumer(url: url as CFURL))
            let ctx = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
            ctx.beginPage(mediaBox: &box)
            ctx.endPage()
            ctx.closePDF()
            return url
        }

        let pdfA = try makePDF("a.pdf")
        let pdfB = try makePDF("b.pdf")
        let engine = PipelineEngine(receiptsURL: dir.appendingPathComponent("receipts.json"))
        let mergeRecipe = try XCTUnwrap(Recipe.builtInRecipes.first { $0.name == "Merge PDFs" })
        let receipt = try await engine.execute(recipe: mergeRecipe, inputURLs: [pdfA, pdfB])

        XCTAssertEqual(receipt.artifacts.count, 1)
        let mergedDoc = try XCTUnwrap(PDFDocument(url: receipt.artifacts[0].outputURL))
        XCTAssertEqual(mergedDoc.pageCount, 2)
    }
}
