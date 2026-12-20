import SwiftUI
import UniformTypeIdentifiers

struct DropShelfView: View {
    @Environment(SluiceState.self) private var state

    private var pocketRecipes: [Recipe] {
        Array(state.allRecipes.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Drag handle + masthead
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(SluiceTheme.kilnAmber)
                    .frame(width: 4, height: 18)

                VStack(alignment: .leading, spacing: 0) {
                    Text("SLUICE SHELF")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .tracking(1.3)
                        .foregroundStyle(SluiceTheme.textPrimary)
                    Text(state.isRunning ? "Processing…" : "Drop onto a pocket")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(state.isRunning ? SluiceTheme.kilnAmber : SluiceTheme.textTertiary)
                }

                Spacer()

                Button {
                    state.toggleDropShelf()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(SluiceTheme.textSecondary)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }

            Divider()
                .overlay(SluiceTheme.hairline)

            VStack(spacing: 7) {
                ForEach(pocketRecipes) { recipe in
                    ShelfPocketChip(recipe: recipe) { urls in
                        state.selectedRecipeID = recipe.id
                        state.run(recipe: recipe, on: urls)
                    }
                }
            }

            if let progress = state.currentProgress, state.isRunning {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress.fraction)
                        .tint(SluiceTheme.kilnAmber)
                    Text(progress.currentStepTitle)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.top, 2)
            } else {
                HStack {
                    Text("SAVED")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textTertiary)
                    Spacer()
                    Text(FileInspector.formatBytes(state.lifetimeBytesSaved))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(SluiceTheme.success)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(width: 248)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(SluiceTheme.surface.opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SluiceTheme.hairlineStrong, lineWidth: 0.75)
        )
        .preferredColorScheme(.dark)
    }
}

private struct ShelfPocketChip: View {
    let recipe: Recipe
    let onDrop: ([URL]) -> Void
    @State private var isTargeted = false

    var body: some View {
        let accent = Color(hex: recipe.accentHex)

        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(accent.opacity(isTargeted ? 0.30 : 0.16))
                    .frame(width: 28, height: 28)
                Image(systemName: recipe.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(recipe.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SluiceTheme.textPrimary)
                    .lineLimit(1)
                Text(isTargeted ? "Release to process" : "\(recipe.steps.count) \(recipe.steps.count == 1 ? "step" : "steps")")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(isTargeted ? accent : SluiceTheme.textTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isTargeted ? accent.opacity(0.14) : SluiceTheme.elevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isTargeted ? accent : SluiceTheme.hairline, lineWidth: isTargeted ? 1.2 : 0.5)
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            DropURLHelper.handleDrop(providers: providers, onURLs: onDrop)
        }
        .animation(.easeOut(duration: 0.12), value: isTargeted)
    }
}
