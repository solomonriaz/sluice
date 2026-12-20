import SwiftUI

struct RecipesView: View {
    @Environment(SluiceState.self) private var state
    @State private var selectedID: UUID? = Recipe.builtInRecipes[0].id

    private var activeRecipe: Recipe? {
        if let selectedID, let found = state.allRecipes.first(where: { $0.id == selectedID }) {
            return found
        }
        return state.allRecipes.first
    }

    var body: some View {
        HSplitView {
            recipeListColumn
                .frame(minWidth: 250, idealWidth: 270, maxWidth: 320)

            Group {
                if let recipe = activeRecipe {
                    recipeEditorPane(recipe)
                } else {
                    ContentUnavailableView("Select a Recipe", systemImage: "slider.horizontal.3")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(SluiceTheme.canvas)
        }
        .onAppear {
            selectedID = state.selectedRecipeID
        }
    }

    private var recipeListColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("RECIPES")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(SluiceTheme.kilnAmber)
                Spacer()

                Menu {
                    Button("New Blank Recipe") {
                        let created = state.createBlankCustomRecipe()
                        selectedID = created.id
                    }
                    Divider()
                    Button("Import Recipe Pack (.json)…") {
                        state.importRecipesPack()
                    }
                    Button("Export Recipe Pack (.json)…") {
                        state.exportRecipesPack()
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(SluiceTheme.kilnAmber)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().overlay(SluiceTheme.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    recipeGroup(title: "BUILT-IN", recipes: Recipe.builtInRecipes)
                    if !state.customRecipes.isEmpty {
                        recipeGroup(title: "CUSTOM", recipes: state.customRecipes)
                    }
                }
                .padding(12)
            }
        }
        .background(SluiceTheme.surface)
    }

    private func recipeGroup(title: String, recipes: [Recipe]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(SluiceTheme.textTertiary)
                .padding(.horizontal, 6)

            ForEach(recipes) { recipe in
                let isSelected = activeRecipe?.id == recipe.id
                let accent = Color(hex: recipe.accentHex)

                Button {
                    selectedID = recipe.id
                    state.selectedRecipeID = recipe.id
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: recipe.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipe.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(SluiceTheme.textPrimary)
                                .lineLimit(1)
                            Text("\(recipe.steps.count) \(recipe.steps.count == 1 ? "step" : "steps")")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(SluiceTheme.textTertiary)
                        }
                        Spacer()
                        if recipe.containsShellStep {
                            Image(systemName: "terminal")
                                .font(.system(size: 10))
                                .foregroundStyle(SluiceTheme.caution)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .braunPanel(
                        cornerRadius: 8,
                        background: isSelected ? SluiceTheme.elevated : .clear,
                        highlighted: isSelected
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func recipeEditorPane(_ recipe: Recipe) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header card
                HStack(alignment: .top, spacing: 14) {
                    let accent = Color(hex: recipe.accentHex)
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(accent.opacity(0.16))
                            .frame(width: 48, height: 48)
                        Image(systemName: recipe.symbolName)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(accent)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        if recipe.isBuiltIn {
                            HStack(spacing: 8) {
                                Text(recipe.name)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(SluiceTheme.textPrimary)
                                SignalPill(text: "BUILT-IN", color: SluiceTheme.brushedSlate)
                            }
                            Text(recipe.summary)
                                .font(.system(size: 12))
                                .foregroundStyle(SluiceTheme.textSecondary)
                        } else {
                            TextField(
                                "Recipe name",
                                text: Binding(
                                    get: { recipe.name },
                                    set: { var copy = recipe; copy.name = $0; state.updateCustomRecipe(copy) }
                                )
                            )
                            .textFieldStyle(.plain)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(SluiceTheme.textPrimary)

                            TextField(
                                "Short summary",
                                text: Binding(
                                    get: { recipe.summary },
                                    set: { var copy = recipe; copy.summary = $0; state.updateCustomRecipe(copy) }
                                )
                            )
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(SluiceTheme.textSecondary)
                        }
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button("Duplicate to Edit") {
                            let copy = state.duplicateAsCustom(recipe)
                            selectedID = copy.id
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if !recipe.isBuiltIn {
                            Button(role: .destructive) {
                                state.deleteCustomRecipe(recipe)
                                selectedID = state.selectedRecipeID
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(18)
                .braunPanel(cornerRadius: 14, background: SluiceTheme.surface)

                // Suffix + Dry-run preview
                dryRunPreviewCard(recipe)

                // Step chain builder
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("PIPELINE STEPS (\(recipe.steps.count))")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                            .foregroundStyle(SluiceTheme.textSecondary)
                        Spacer()

                        if !recipe.isBuiltIn {
                            Menu("Add Step") {
                                ForEach(Array(StepKind.libraryTemplates.enumerated()), id: \.offset) { _, template in
                                    Button {
                                        var copy = recipe
                                        copy.steps.append(PipelineStep(kind: template))
                                        state.updateCustomRecipe(copy)
                                    } label: {
                                        Label(template.title, systemImage: template.symbolName)
                                    }
                                }
                            }
                            .controlSize(.small)
                        }
                    }

                    VStack(spacing: 0) {
                        ForEach(Array(recipe.steps.enumerated()), id: \.element.id) { index, step in
                            stepCard(recipe: recipe, index: index, step: step)

                            if index < recipe.steps.count - 1 {
                                HStack {
                                    Rectangle()
                                        .fill(SluiceTheme.kilnAmber.opacity(0.45))
                                        .frame(width: 2, height: 18)
                                        .padding(.leading, 26)
                                    Spacer()
                                }
                            }
                        }
                    }
                }

                HStack {
                    Button("Import JSON Pack…") {
                        state.importRecipesPack()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Export JSON Pack…") {
                        state.exportRecipesPack()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button {
                        state.selectedRecipeID = recipe.id
                        state.selectedSection = .dropDeck
                    } label: {
                        Label("Use on Drop Deck", systemImage: "arrow.left.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SluiceTheme.kilnAmber)
                    .controlSize(.small)
                }
            }
            .padding(24)
        }
    }

    private func dryRunPreviewCard(_ recipe: Recipe) -> some View {
        let sampleURL = URL(fileURLWithPath: "/tmp/quarterly-report.png")
        let previewName = dryRunFilename(for: recipe, sampleURL: sampleURL)

        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("DRY-RUN OUTPUT PREVIEW")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(SluiceTheme.textTertiary)
                HStack(spacing: 8) {
                    Text(sampleURL.lastPathComponent)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textSecondary)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(SluiceTheme.kilnAmber)
                    Text(previewName)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textPrimary)
                }
            }
            Spacer()

            if !recipe.isBuiltIn {
                HStack(spacing: 6) {
                    Text("Suffix:")
                        .font(.system(size: 11))
                        .foregroundStyle(SluiceTheme.textSecondary)
                    TextField(
                        "-sluiced",
                        text: Binding(
                            get: { recipe.outputSuffix },
                            set: { var copy = recipe; copy.outputSuffix = $0; state.updateCustomRecipe(copy) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 110)
                }
            }
        }
        .padding(14)
        .braunPanel(cornerRadius: 10, background: SluiceTheme.recessed)
    }

    private func stepCard(recipe: Recipe, index: Int, step: PipelineStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.kilnAmber)
                    .frame(width: 24)

                Image(systemName: step.kind.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SluiceTheme.textPrimary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(step.kind.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(SluiceTheme.textPrimary)
                    Text(step.kind.subtitle)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                if case .shellCommand(let exec, let args) = step.kind {
                    SafetyBadge(assessment: ShellSafetyEvaluator.evaluate(executable: exec, arguments: args))
                }

                if !recipe.isBuiltIn {
                    HStack(spacing: 4) {
                        Button {
                            guard index > 0 else { return }
                            var copy = recipe
                            copy.steps.swapAt(index, index - 1)
                            state.updateCustomRecipe(copy)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(index == 0)

                        Button {
                            guard index < recipe.steps.count - 1 else { return }
                            var copy = recipe
                            copy.steps.swapAt(index, index + 1)
                            state.updateCustomRecipe(copy)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(index == recipe.steps.count - 1)

                        Button {
                            var copy = recipe
                            copy.steps.remove(at: index)
                            state.updateCustomRecipe(copy)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(recipe.steps.count <= 1)
                    }
                }
            }

            if !recipe.isBuiltIn {
                stepParameterEditor(recipe: recipe, index: index, step: step)
            }
        }
        .padding(14)
        .braunPanel(cornerRadius: 11, background: SluiceTheme.surface)
    }

    @ViewBuilder
    private func stepParameterEditor(recipe: Recipe, index: Int, step: PipelineStep) -> some View {
        let updateKind: (StepKind) -> Void = { newKind in
            var copy = recipe
            guard index < copy.steps.count else { return }
            copy.steps[index].kind = newKind
            state.updateCustomRecipe(copy)
        }

        switch step.kind {
        case .convertImage(let format, let quality):
            HStack(spacing: 14) {
                Picker(
                    "Format",
                    selection: Binding(
                        get: { format },
                        set: { updateKind(.convertImage(format: $0, quality: quality)) }
                    )
                ) {
                    ForEach(ImageOutputFormat.allCases) { fmt in
                        Text(fmt.displayName).tag(fmt)
                    }
                }
                .frame(width: 170)

                if format.isLossy {
                    Text("Quality \(Int((quality * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textSecondary)
                    Slider(
                        value: Binding(
                            get: { quality },
                            set: { updateKind(.convertImage(format: format, quality: $0)) }
                        ),
                        in: 0.2...1.0
                    )
                }
            }

        case .resizeImage(let maxDim, let preserve):
            HStack(spacing: 16) {
                Stepper(
                    "Max \(maxDim)px",
                    value: Binding(
                        get: { maxDim },
                        set: { updateKind(.resizeImage(maxDimension: $0, preserveAspect: preserve)) }
                    ),
                    in: 128...8192,
                    step: 128
                )
                .font(.system(size: 11, design: .monospaced))

                Toggle(
                    "Preserve aspect",
                    isOn: Binding(
                        get: { preserve },
                        set: { updateKind(.resizeImage(maxDimension: maxDim, preserveAspect: $0)) }
                    )
                )
                .font(.system(size: 11))
            }

        case .frameScreenshot(let palette, let padding, let cornerRadius, let shadowRadius):
            VStack(alignment: .leading, spacing: 8) {
                Picker(
                    "Palette",
                    selection: Binding(
                        get: { palette },
                        set: { updateKind(.frameScreenshot(palette: $0, padding: padding, cornerRadius: cornerRadius, shadowRadius: shadowRadius)) }
                    )
                ) {
                    ForEach(FramePalette.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .frame(width: 210)

                HStack(spacing: 14) {
                    Text("Pad \(padding)")
                        .font(.system(size: 10, design: .monospaced))
                    Slider(
                        value: Binding(
                            get: { Double(padding) },
                            set: { updateKind(.frameScreenshot(palette: palette, padding: Int($0.rounded()), cornerRadius: cornerRadius, shadowRadius: shadowRadius)) }
                        ),
                        in: 16...200
                    )
                    Text("Corner \(cornerRadius)")
                        .font(.system(size: 10, design: .monospaced))
                    Slider(
                        value: Binding(
                            get: { Double(cornerRadius) },
                            set: { updateKind(.frameScreenshot(palette: palette, padding: padding, cornerRadius: Int($0.rounded()), shadowRadius: shadowRadius)) }
                        ),
                        in: 0...48
                    )
                }
            }

        case .compressPDF(let jpegQuality, let maxDPI):
            HStack(spacing: 16) {
                Text("DPI \(maxDPI)")
                    .font(.system(size: 11, design: .monospaced))
                Slider(
                    value: Binding(
                        get: { Double(maxDPI) },
                        set: { updateKind(.compressPDF(jpegQuality: jpegQuality, maxDPI: Int($0.rounded()))) }
                    ),
                    in: 72...300
                )
                Text("Q \(Int((jpegQuality * 100).rounded()))%")
                    .font(.system(size: 11, design: .monospaced))
                Slider(
                    value: Binding(
                        get: { jpegQuality },
                        set: { updateKind(.compressPDF(jpegQuality: $0, maxDPI: maxDPI)) }
                    ),
                    in: 0.25...0.95
                )
            }

        case .transcodeVideo(let preset):
            Picker(
                "Preset",
                selection: Binding(
                    get: { preset },
                    set: { updateKind(.transcodeVideo(preset: $0)) }
                )
            ) {
                ForEach(VideoPreset.allCases) { p in
                    Text(p.displayName).tag(p)
                }
            }
            .frame(width: 260)

        case .videoToGIF(let fps, let maxWidth, let maxSeconds):
            HStack(spacing: 14) {
                Stepper(
                    "\(Int(fps)) fps",
                    value: Binding(
                        get: { Int(fps) },
                        set: { updateKind(.videoToGIF(fps: Double($0), maxWidth: maxWidth, maxSeconds: maxSeconds)) }
                    ),
                    in: 4...24
                )
                .font(.system(size: 11, design: .monospaced))

                Stepper(
                    "\(maxWidth)px",
                    value: Binding(
                        get: { maxWidth },
                        set: { updateKind(.videoToGIF(fps: fps, maxWidth: $0, maxSeconds: maxSeconds)) }
                    ),
                    in: 240...1280,
                    step: 80
                )
                .font(.system(size: 11, design: .monospaced))

                Stepper(
                    "\(Int(maxSeconds))s",
                    value: Binding(
                        get: { Int(maxSeconds) },
                        set: { updateKind(.videoToGIF(fps: fps, maxWidth: maxWidth, maxSeconds: Double($0))) }
                    ),
                    in: 2...30
                )
                .font(.system(size: 11, design: .monospaced))
            }

        case .formatJSON(let sortKeys, let minified):
            HStack(spacing: 18) {
                Toggle(
                    "Sort keys",
                    isOn: Binding(
                        get: { sortKeys },
                        set: { updateKind(.formatJSON(sortKeys: $0, minified: minified)) }
                    )
                )
                Toggle(
                    "Minify output",
                    isOn: Binding(
                        get: { minified },
                        set: { updateKind(.formatJSON(sortKeys: sortKeys, minified: $0)) }
                    )
                )
            }
            .font(.system(size: 11))

        case .renamePattern(let template):
            VStack(alignment: .leading, spacing: 4) {
                TextField(
                    "{stem}-{index:03}-{hash8}.{ext}",
                    text: Binding(
                        get: { template },
                        set: { updateKind(.renamePattern(template: $0)) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))

                Text("Tokens: {stem}  {ext}  {index:03}  {date}  {hash8}")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(SluiceTheme.textTertiary)
            }

        case .shellCommand(let executable, let arguments):
            let assessment = ShellSafetyEvaluator.evaluate(executable: executable, arguments: arguments)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField(
                        "Executable",
                        text: Binding(
                            get: { executable },
                            set: { updateKind(.shellCommand(executable: $0, arguments: arguments)) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 170)

                    TextField(
                        "Arguments (space-separated; supports {input} {output})",
                        text: Binding(
                            get: { arguments.joined(separator: " ") },
                            set: {
                                let parts = $0.split(separator: " ").map(String.init)
                                updateKind(.shellCommand(executable: executable, arguments: parts))
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                }
                if let reason = assessment.reasons.first {
                    Text(reason)
                        .font(.system(size: 10))
                        .foregroundStyle(assessment.level == .blocked ? SluiceTheme.danger : SluiceTheme.textSecondary)
                }
            }

        default:
            EmptyView()
        }
    }

    private func dryRunFilename(for recipe: Recipe, sampleURL: URL) -> String {
        var ext = sampleURL.pathExtension
        var overrideBase: String?

        for step in recipe.steps {
            switch step.kind {
            case .convertImage(let format, _): ext = format.fileExtension
            case .frameScreenshot: ext = "png"
            case .mergePDF: overrideBase = "\(sampleURL.deletingPathExtension().lastPathComponent)-merged"; ext = "pdf"
            case .compressPDF: ext = "pdf"
            case .ocrPDF: ext = "md"
            case .extractPDFText: ext = "txt"
            case .transcodeVideo(let preset): ext = preset.fileExtension
            case .videoToGIF: ext = "gif"
            case .formatJSON, .csvToJSON: ext = "json"
            case .jsonToCSV: ext = "csv"
            case .renamePattern(let template):
                let base = sampleURL.deletingPathExtension()
                let previewSource = ext.isEmpty ? base : base.appendingPathExtension(ext)
                let rendered = DataTransformer.renderRenameTemplate(
                    template,
                    sourceURL: previewSource,
                    index: 1,
                    hash8: "a1b2c3d4"
                )
                return rendered
            default: break
            }
        }

        let stem = overrideBase ?? (sampleURL.deletingPathExtension().lastPathComponent + recipe.outputSuffix)
        return ext.isEmpty ? stem : "\(stem).\(ext)"
    }
}
