import SwiftUI
import AppKit
import Observation
import UniformTypeIdentifiers

enum StudioSection: String, CaseIterable, Identifiable {
    case dropDeck
    case recipes
    case frameStudio
    case receipts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dropDeck: return "Drop Deck"
        case .recipes: return "Recipes"
        case .frameStudio: return "Frame Studio"
        case .receipts: return "Receipts"
        }
    }

    var symbolName: String {
        switch self {
        case .dropDeck: return "tray.and.arrow.down.fill"
        case .recipes: return "slider.horizontal.3"
        case .frameStudio: return "photo.artframe"
        case .receipts: return "checklist.checked"
        }
    }
}

enum ShelfDockEdge: String, Codable, CaseIterable, Identifiable {
    case right
    case left

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .right: return "Right edge"
        case .left: return "Left edge"
        }
    }
}

struct ToastBanner: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let isError: Bool
}

struct ShellConfirmationRequest: Identifiable {
    let id = UUID()
    let recipe: Recipe
    let inputURLs: [URL]
    let assessments: [(stepID: UUID, assessment: SafetyAssessment)]
    let hasBlocked: Bool
}

@MainActor
@Observable
final class SluiceState {
    // Navigation & UI
    var selectedSection: StudioSection = .dropDeck
    var isCommandPalettePresented: Bool = false
    var isShelfVisible: Bool = false
    var toast: ToastBanner?
    var shellConfirmation: ShellConfirmationRequest?

    // Queue & recipes
    var queuedFiles: [FileMetadata] = []
    var selectedRecipeID: UUID = Recipe.builtInRecipes[0].id
    var customRecipes: [Recipe] = []
    var isRunning: Bool = false
    var currentProgress: JobProgress?
    var lastReceipt: RunReceipt?
    var receipts: [RunReceipt] = []

    // Settings (persisted to UserDefaults)
    var outputMode: OutputDestinationMode = .alongsideOriginal {
        didSet { persistSettings() }
    }
    var dedicatedOutputPath: String = "" {
        didSet { persistSettings() }
    }
    var suffixOverride: String = "" {
        didSet { persistSettings() }
    }
    var shelfDockEdge: ShelfDockEdge = .right {
        didSet {
            persistSettings()
            shelfController?.updateDockEdge(shelfDockEdge)
        }
    }
    var allowShellCommands: Bool = false {
        didSet { persistSettings() }
    }

    // Core services
    private let engine = PipelineEngine()
    private var shelfController: DropShelfPanelController?
    private let customRecipesURL: URL
    private let defaults = UserDefaults.standard
    private var toastTask: Task<Void, Never>?
    /// Suppresses `persistSettings()` while `loadSettings()` restores values: each restored
    /// property's `didSet` would otherwise write the not-yet-restored defaults back to disk.
    @ObservationIgnored private var isRestoringSettings = false

    private enum DefaultsKey {
        static let outputMode = "sluice.outputMode"
        static let dedicatedOutputPath = "sluice.dedicatedOutputPath"
        static let suffixOverride = "sluice.suffixOverride"
        static let shelfDockEdge = "sluice.shelfDockEdge"
        static let allowShellCommands = "sluice.allowShellCommands"
    }

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.customRecipesURL = appSupport
            .appendingPathComponent("Sluice", isDirectory: true)
            .appendingPathComponent("recipes.json")

        loadSettings()
        loadCustomRecipes()

        Task { [weak self] in
            await self?.reloadReceipts()
        }
    }

    var allRecipes: [Recipe] {
        Recipe.builtInRecipes + customRecipes
    }

    var selectedRecipe: Recipe {
        allRecipes.first(where: { $0.id == selectedRecipeID }) ?? Recipe.builtInRecipes[0]
    }

    var recommendedRecipes: [Recipe] {
        RecipeRecommender.recommend(for: queuedFiles, from: allRecipes)
    }

    var lifetimeBytesSaved: Int64 {
        receipts
            .filter { !$0.wasUndone && $0.savingsBytes > 0 }
            .reduce(Int64(0)) { $0 + $1.savingsBytes }
    }

    var totalQueuedBytes: Int64 {
        queuedFiles.reduce(Int64(0)) { $0 + $1.byteSize }
    }

    var pipelineOptions: PipelineOptions {
        let folderURL: URL? = dedicatedOutputPath.isEmpty ? nil : URL(fileURLWithPath: dedicatedOutputPath)
        let suffix: String? = suffixOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : suffixOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return PipelineOptions(
            outputMode: outputMode,
            dedicatedOutputFolder: folderURL,
            suffixOverride: suffix,
            allowShellCommands: allowShellCommands,
            approvedShellStepIDs: []
        )
    }

    // MARK: - Queue Operations

    func addFiles(_ urls: [URL]) {
        Task {
            var added: [FileMetadata] = []
            var existingPaths = Set(queuedFiles.map { $0.url.standardizedFileURL.path })

            for url in urls {
                let standardized = url.standardizedFileURL
                if existingPaths.contains(standardized.path) { continue }
                do {
                    let meta = try await FileInspector.inspectAsync(standardized)
                    added.append(meta)
                    existingPaths.insert(standardized.path)
                } catch {
                    showToast(error.localizedDescription, isError: true)
                }
            }

            if !added.isEmpty {
                queuedFiles.append(contentsOf: added)
                if let topRec = RecipeRecommender.recommend(for: queuedFiles, from: allRecipes).first {
                    selectedRecipeID = topRec.id
                }
                showToast("Queued \(added.count) \(added.count == 1 ? "file" : "files")")
            }
        }
    }

    func removeQueuedFile(_ file: FileMetadata) {
        queuedFiles.removeAll { $0.id == file.id }
    }

    func clearQueue() {
        queuedFiles.removeAll()
    }

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Queue Files"
        if panel.runModal() == .OK {
            addFiles(panel.urls)
        }
    }

    func chooseDedicatedOutputFolder() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Select Output Folder"
        if panel.runModal() == .OK, let url = panel.url {
            dedicatedOutputPath = url.path
            outputMode = .dedicatedFolder
        }
    }

    // MARK: - Execution

    func runSelectedRecipe() {
        guard !queuedFiles.isEmpty else {
            showToast("Drop or select files first.", isError: true)
            return
        }
        run(recipe: selectedRecipe, on: queuedFiles.map(\.url))
    }

    func run(recipe: Recipe, on urls: [URL], approvedShellStepIDs: Set<UUID> = []) {
        guard !urls.isEmpty else { return }
        guard !isRunning else {
            showToast("A pipeline is already running.", isError: true)
            return
        }

        // Gate shell steps behind settings toggle + safety audit + explicit confirmation
        if recipe.containsShellStep {
            guard allowShellCommands else {
                showToast("Enable custom shell steps in Settings to run this recipe.", isError: true)
                return
            }
            let assessments: [(stepID: UUID, assessment: SafetyAssessment)] = recipe.steps.compactMap { step in
                guard case .shellCommand(let exec, let args) = step.kind else { return nil }
                return (step.id, ShellSafetyEvaluator.evaluate(executable: exec, arguments: args))
            }
            let unapproved = assessments.contains { !approvedShellStepIDs.contains($0.stepID) }
            let hasBlocked = assessments.contains { !$0.assessment.isRunnable }

            if unapproved || hasBlocked {
                shellConfirmation = ShellConfirmationRequest(
                    recipe: recipe,
                    inputURLs: urls,
                    assessments: assessments,
                    hasBlocked: hasBlocked
                )
                return
            }
        }

        var options = pipelineOptions
        options.approvedShellStepIDs = approvedShellStepIDs

        isRunning = true
        currentProgress = JobProgress(
            recipeName: recipe.name,
            fraction: 0.02,
            currentStepTitle: "Inspecting inputs",
            currentFileName: urls.first?.lastPathComponent ?? "",
            completedItems: 0,
            totalItems: urls.count
        )

        Task {
            do {
                let receipt = try await engine.execute(
                    recipe: recipe,
                    inputURLs: urls,
                    options: options
                ) { [weak self] progress in
                    Task { @MainActor in
                        self?.currentProgress = progress
                    }
                }
                lastReceipt = receipt
                await reloadReceipts()
                isRunning = false
                currentProgress = nil

                let summary: String
                if receipt.savingsBytes > 0 {
                    summary = "Done · Saved \(FileInspector.formatBytes(receipt.savingsBytes)) (\(String(format: "%.0f", receipt.savingsPercent))%)"
                } else {
                    summary = "Done · Created \(receipt.artifacts.count) \(receipt.artifacts.count == 1 ? "file" : "files")"
                }
                showToast(summary)
            } catch {
                isRunning = false
                currentProgress = nil
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func confirmShellRun(_ request: ShellConfirmationRequest) {
        shellConfirmation = nil
        guard !request.hasBlocked else { return }
        let approved = Set(request.assessments.map(\.stepID))
        run(recipe: request.recipe, on: request.inputURLs, approvedShellStepIDs: approved)
    }

    // MARK: - Receipts & Rollback

    func reloadReceipts() async {
        receipts = await engine.loadReceipts()
    }

    func undoReceipt(_ receipt: RunReceipt) {
        Task {
            do {
                let trashed = try await engine.undoReceipt(receipt.id)
                await reloadReceipts()
                if lastReceipt?.id == receipt.id {
                    lastReceipt?.wasUndone = true
                }
                showToast("Moved \(trashed.count) output \(trashed.count == 1 ? "file" : "files") to Trash")
            } catch {
                showToast("Undo failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func undoLatestReceipt() {
        guard let latest = receipts.first(where: { !$0.wasUndone }) else {
            showToast("No recent run available to undo.", isError: true)
            return
        }
        undoReceipt(latest)
    }

    func clearHistory() {
        Task {
            do {
                try await engine.clearReceipts()
                receipts = []
                lastReceipt = nil
                showToast("Cleared receipt history")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Custom Recipes CRUD & JSON Pack Import/Export

    func duplicateAsCustom(_ recipe: Recipe) -> Recipe {
        let copy = Recipe(
            id: UUID(),
            name: "\(recipe.name) Copy",
            summary: recipe.summary,
            symbolName: recipe.symbolName,
            accentHex: recipe.accentHex,
            steps: recipe.steps.map { PipelineStep(id: UUID(), kind: $0.kind) },
            acceptedCategories: recipe.acceptedCategories,
            isBuiltIn: false,
            outputSuffix: recipe.outputSuffix
        )
        customRecipes.append(copy)
        saveCustomRecipes()
        selectedRecipeID = copy.id
        showToast("Duplicated “\(recipe.name)”")
        return copy
    }

    func createBlankCustomRecipe() -> Recipe {
        let recipe = Recipe(
            id: UUID(),
            name: "New Custom Recipe",
            summary: "Describe what this pipeline produces.",
            symbolName: "slider.horizontal.3",
            accentHex: "#F97316",
            steps: [PipelineStep(kind: .stripMetadata)],
            acceptedCategories: [],
            isBuiltIn: false,
            outputSuffix: "-sluiced"
        )
        customRecipes.append(recipe)
        saveCustomRecipes()
        selectedRecipeID = recipe.id
        return recipe
    }

    func updateCustomRecipe(_ updated: Recipe) {
        guard !updated.isBuiltIn,
              let index = customRecipes.firstIndex(where: { $0.id == updated.id }) else {
            return
        }
        customRecipes[index] = updated
        saveCustomRecipes()
    }

    func deleteCustomRecipe(_ recipe: Recipe) {
        customRecipes.removeAll { $0.id == recipe.id }
        saveCustomRecipes()
        if selectedRecipeID == recipe.id {
            selectedRecipeID = Recipe.builtInRecipes[0].id
        }
        showToast("Deleted “\(recipe.name)”")
    }

    func exportRecipesPack() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "sluice-recipes.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(customRecipes.isEmpty ? allRecipes : customRecipes)
                try data.write(to: url, options: .atomic)
                showToast("Exported recipes to \(url.lastPathComponent)")
            } catch {
                showToast("Export failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func importRecipesPack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let decoded = try JSONDecoder().decode([Recipe].self, from: data)
                var importedCount = 0
                for item in decoded {
                    let custom = Recipe(
                        id: UUID(),
                        name: item.name,
                        summary: item.summary,
                        symbolName: item.symbolName,
                        accentHex: item.accentHex,
                        steps: item.steps.map { PipelineStep(id: UUID(), kind: $0.kind) },
                        acceptedCategories: item.acceptedCategories,
                        isBuiltIn: false,
                        outputSuffix: item.outputSuffix
                    )
                    customRecipes.append(custom)
                    importedCount += 1
                }
                saveCustomRecipes()
                showToast("Imported \(importedCount) \(importedCount == 1 ? "recipe" : "recipes")")
            } catch {
                showToast("Import failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    // MARK: - Magnetic Drop-Shelf

    func toggleDropShelf() {
        if shelfController == nil {
            shelfController = DropShelfPanelController(state: self)
        }
        guard let shelfController else { return }
        if isShelfVisible {
            shelfController.hideShelf()
            isShelfVisible = false
        } else {
            shelfController.showShelf(on: shelfDockEdge)
            isShelfVisible = true
        }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toast = ToastBanner(message: message, isError: isError)
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Persistence

    private func loadSettings() {
        isRestoringSettings = true
        defer { isRestoringSettings = false }
        if let rawMode = defaults.string(forKey: DefaultsKey.outputMode),
           let mode = OutputDestinationMode(rawValue: rawMode) {
            outputMode = mode
        }
        dedicatedOutputPath = defaults.string(forKey: DefaultsKey.dedicatedOutputPath) ?? ""
        suffixOverride = defaults.string(forKey: DefaultsKey.suffixOverride) ?? ""
        if let rawEdge = defaults.string(forKey: DefaultsKey.shelfDockEdge),
           let edge = ShelfDockEdge(rawValue: rawEdge) {
            shelfDockEdge = edge
        }
        allowShellCommands = defaults.bool(forKey: DefaultsKey.allowShellCommands)
    }

    private func persistSettings() {
        guard !isRestoringSettings else { return }
        defaults.set(outputMode.rawValue, forKey: DefaultsKey.outputMode)
        defaults.set(dedicatedOutputPath, forKey: DefaultsKey.dedicatedOutputPath)
        defaults.set(suffixOverride, forKey: DefaultsKey.suffixOverride)
        defaults.set(shelfDockEdge.rawValue, forKey: DefaultsKey.shelfDockEdge)
        defaults.set(allowShellCommands, forKey: DefaultsKey.allowShellCommands)
    }

    private func loadCustomRecipes() {
        guard FileManager.default.fileExists(atPath: customRecipesURL.path),
              let data = try? Data(contentsOf: customRecipesURL),
              let decoded = try? JSONDecoder().decode([Recipe].self, from: data) else {
            return
        }
        customRecipes = decoded
    }

    private func saveCustomRecipes() {
        do {
            try FileManager.default.createDirectory(
                at: customRecipesURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(customRecipes)
            try data.write(to: customRecipesURL, options: .atomic)
        } catch {
            showToast("Could not save custom recipes: \(error.localizedDescription)", isError: true)
        }
    }
}
