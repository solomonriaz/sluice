import SwiftUI
import UniformTypeIdentifiers

struct DropDeckView: View {
    @Environment(SluiceState.self) private var state
    @State private var isDropTargeted = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                dropWell
                if !state.queuedFiles.isEmpty {
                    queuedFilesSection
                    recommendationStrip
                }
                if let progress = state.currentProgress, state.isRunning {
                    progressBanner(progress)
                } else if let receipt = state.lastReceipt {
                    lastReceiptCard(receipt)
                }
                recipeGridSection
            }
            .padding(24)
        }
        .background(SluiceTheme.canvas)
    }

    private var headerBar: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("DROP DECK")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(SluiceTheme.kilnAmber)
                Text("Local-first file pipelines")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(SluiceTheme.textPrimary)
                Text("Originals are never overwritten. Every run emits verified receipts with Trash-safe undo.")
                    .font(.system(size: 12))
                    .foregroundStyle(SluiceTheme.textSecondary)
            }
            Spacer()

            HStack(spacing: 10) {
                if !state.queuedFiles.isEmpty {
                    Button {
                        state.clearQueue()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    state.runSelectedRecipe()
                } label: {
                    HStack(spacing: 6) {
                        if state.isRunning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .bold))
                        }
                        Text(state.isRunning ? "Running…" : "Run Recipe")
                            .font(.system(size: 12, weight: .semibold))
                        Text("⌘↩")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .opacity(0.75)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)
                .tint(SluiceTheme.kilnAmber)
                .disabled(state.queuedFiles.isEmpty || state.isRunning)
            }
        }
    }

    private var dropWell: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(isDropTargeted ? SluiceTheme.kilnAmber.opacity(0.22) : SluiceTheme.elevated)
                    .frame(width: 56, height: 56)
                Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isDropTargeted ? SluiceTheme.kilnAmber : SluiceTheme.textSecondary)
            }

            VStack(spacing: 4) {
                Text(isDropTargeted ? "Release to queue files" : "Drop images, PDFs, videos, CSV or JSON here")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SluiceTheme.textPrimary)
                Text("Magic-byte sniffing · EXIF/GPS detection · streaming SHA-256 verification")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SluiceTheme.textTertiary)
            }

            Button("Browse Files…") {
                state.openFilePicker()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 20)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isDropTargeted ? SluiceTheme.kilnAmber.opacity(0.08) : SluiceTheme.recessed)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? SluiceTheme.kilnAmber : SluiceTheme.hairlineStrong,
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.8 : 1.0, dash: [7, 5])
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            DropURLHelper.handleDrop(providers: providers) { urls in
                state.addFiles(urls)
            }
        }
        .animation(.easeOut(duration: 0.14), value: isDropTargeted)
    }

    private var queuedFilesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("QUEUED (\(state.queuedFiles.count))")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(SluiceTheme.textSecondary)
                Spacer()
                Text(FileInspector.formatBytes(state.totalQueuedBytes))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.textSecondary)
            }

            VStack(spacing: 6) {
                ForEach(state.queuedFiles) { file in
                    HStack(spacing: 12) {
                        Image(systemName: file.kind.symbolName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(SluiceTheme.kilnAmber)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.fileName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(SluiceTheme.textPrimary)
                                .lineLimit(1)

                            HStack(spacing: 6) {
                                Text(file.formattedSize)
                                    .font(.system(size: 10, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(SluiceTheme.textSecondary)

                                if let dims = file.dimensionsLabel {
                                    Text("· \(dims)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(SluiceTheme.textTertiary)
                                }
                                if let pages = file.pdfPageCount {
                                    Text("· \(pages)p")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(SluiceTheme.textTertiary)
                                }
                                if let duration = file.durationSeconds {
                                    Text("· \(String(format: "%.1fs", duration))")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(SluiceTheme.textTertiary)
                                }
                                Text("· #\(file.shortHash)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(SluiceTheme.textTertiary)
                            }
                        }

                        Spacer()

                        SignalPill(text: file.kind.displayName, color: SluiceTheme.brushedSlate)
                        if file.hasSensitiveMetadata {
                            SignalPill(
                                text: file.hasGPS ? "GPS+EXIF" : "EXIF",
                                color: SluiceTheme.caution,
                                systemImage: "exclamationmark.triangle.fill"
                            )
                        }

                        Button {
                            state.removeQueuedFile(file)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(SluiceTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .braunPanel(cornerRadius: 9, background: SluiceTheme.surface)
                }
            }
        }
    }

    @ViewBuilder
    private var recommendationStrip: some View {
        let recs = Array(state.recommendedRecipes.prefix(3))
        if !recs.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SluiceTheme.kilnAmber)
                Text("SUGGESTED:")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(SluiceTheme.textTertiary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recs) { recipe in
                            let selected = state.selectedRecipeID == recipe.id
                            Button {
                                state.selectedRecipeID = recipe.id
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: recipe.symbolName)
                                        .font(.system(size: 10))
                                    Text(recipe.name)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(selected ? .white : SluiceTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? SluiceTheme.kilnAmber : SluiceTheme.elevated)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func progressBanner(_ progress: JobProgress) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(progress.recipeName.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(SluiceTheme.kilnAmber)
                Spacer()
                Text("\(Int((progress.fraction * 100).rounded()))%")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.textPrimary)
            }
            ProgressView(value: progress.fraction)
                .tint(SluiceTheme.kilnAmber)
            HStack {
                Text(progress.currentStepTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SluiceTheme.textSecondary)
                if !progress.currentFileName.isEmpty {
                    Text("· \(progress.currentFileName)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
            }
        }
        .padding(14)
        .braunPanel(cornerRadius: 12, background: SluiceTheme.elevated, highlighted: true)
    }

    private func lastReceiptCard(_ receipt: RunReceipt) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(receipt.wasUndone ? SluiceTheme.textTertiary.opacity(0.18) : SluiceTheme.success.opacity(0.16))
                    .frame(width: 38, height: 38)
                Image(systemName: receipt.wasUndone ? "arrow.uturn.backward" : "checkmark.seal.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(receipt.wasUndone ? SluiceTheme.textSecondary : SluiceTheme.success)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(receipt.recipeName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(SluiceTheme.textPrimary)
                    if receipt.wasUndone {
                        SignalPill(text: "UNDONE", color: SluiceTheme.textTertiary)
                    } else if receipt.savingsBytes > 0 {
                        SignalPill(
                            text: "−\(FileInspector.formatBytes(receipt.savingsBytes)) (\(String(format: "%.0f", receipt.savingsPercent))%)",
                            color: SluiceTheme.success
                        )
                    }
                }
                Text("\(FileInspector.formatBytes(receipt.beforeBytes)) → \(FileInspector.formatBytes(receipt.afterBytes)) · \(receipt.artifacts.count) output(s) · \(String(format: "%.2fs", receipt.durationSeconds))")
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.textSecondary)
            }

            Spacer()

            if let first = receipt.artifacts.first, !receipt.wasUndone {
                Button("Reveal") {
                    state.revealInFinder(first.outputURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if !receipt.wasUndone {
                Button("Undo to Trash") {
                    state.undoReceipt(receipt)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .braunPanel(cornerRadius: 12, background: SluiceTheme.surface)
    }

    private var recipeGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("RECIPES (\(state.allRecipes.count))")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(SluiceTheme.textSecondary)
                Spacer()
                Button {
                    state.selectedSection = .recipes
                } label: {
                    Text("Edit & Build →")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SluiceTheme.kilnAmber)
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: gridColumns, spacing: 12) {
                ForEach(state.allRecipes) { recipe in
                    RecipeCardView(
                        recipe: recipe,
                        isSelected: state.selectedRecipeID == recipe.id,
                        onSelect: { state.selectedRecipeID = recipe.id },
                        onDropFiles: { urls in
                            state.selectedRecipeID = recipe.id
                            state.run(recipe: recipe, on: urls)
                        }
                    )
                }
            }
        }
    }
}

private struct RecipeCardView: View {
    let recipe: Recipe
    let isSelected: Bool
    let onSelect: () -> Void
    let onDropFiles: ([URL]) -> Void
    @State private var isDropTargeted = false

    var body: some View {
        let accent = Color(hex: recipe.accentHex)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accent.opacity(0.16))
                            .frame(width: 30, height: 30)
                        Image(systemName: recipe.symbolName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    Spacer()
                    Text("\(recipe.steps.count) \(recipe.steps.count == 1 ? "STEP" : "STEPS")")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textTertiary)
                        .padding(.top, 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(SluiceTheme.textPrimary)
                        .lineLimit(1)
                    Text(recipe.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(SluiceTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    if recipe.containsShellStep {
                        SignalPill(text: "SHELL", color: SluiceTheme.caution, systemImage: "terminal")
                    }
                    if !recipe.isBuiltIn {
                        SignalPill(text: "CUSTOM", color: SluiceTheme.kilnAmber)
                    }
                    Spacer()
                    if isDropTargeted {
                        Text("DROP TO RUN")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(SluiceTheme.kilnAmber)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
            .braunPanel(
                cornerRadius: 12,
                background: isDropTargeted ? accent.opacity(0.12) : (isSelected ? SluiceTheme.elevated : SluiceTheme.surface),
                highlighted: isSelected || isDropTargeted
            )
        }
        .buttonStyle(.plain)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            DropURLHelper.handleDrop(providers: providers, onURLs: onDropFiles)
        }
    }
}
