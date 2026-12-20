import SwiftUI

struct ReceiptsView: View {
    @Environment(SluiceState.self) private var state

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroCounter

                if state.receipts.isEmpty {
                    ContentUnavailableView(
                        "No Run Receipts Yet",
                        systemImage: "checklist",
                        description: Text("Drop files onto a recipe to generate SHA-256 verified receipts with Trash-safe undo.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    VStack(spacing: 12) {
                        ForEach(state.receipts) { receipt in
                            ReceiptRowCard(receipt: receipt)
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(SluiceTheme.canvas)
    }

    private var heroCounter: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("LIFETIME BYTES SAVED")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(SluiceTheme.kilnAmber)
                Text(FileInspector.formatBytes(state.lifetimeBytesSaved))
                    .font(.system(size: 36, weight: .heavy, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.textPrimary)
                Text("\(state.receipts.count) total \(state.receipts.count == 1 ? "run" : "runs") · \(state.receipts.filter { !$0.wasUndone }.count) active · Trash-safe rollback")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SluiceTheme.textSecondary)
            }
            Spacer()

            if !state.receipts.isEmpty {
                Button("Undo Latest Run") {
                    state.undoLatestReceipt()
                }
                .buttonStyle(.bordered)
                .disabled(!state.receipts.contains { !$0.wasUndone })
            }
        }
        .padding(20)
        .braunPanel(cornerRadius: 14, background: SluiceTheme.surface)
    }
}

private struct ReceiptRowCard: View {
    @Environment(SluiceState.self) private var state
    let receipt: RunReceipt

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(receipt.recipeName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(SluiceTheme.textPrimary)
                        if receipt.wasUndone {
                            SignalPill(text: "TRASHED / UNDONE", color: SluiceTheme.textTertiary)
                        } else if receipt.savingsBytes > 0 {
                            SignalPill(
                                text: "−\(String(format: "%.0f", receipt.savingsPercent))%",
                                color: SluiceTheme.success
                            )
                        } else if receipt.savingsBytes < 0 {
                            SignalPill(
                                text: "+\(FileInspector.formatBytes(abs(receipt.savingsBytes)))",
                                color: SluiceTheme.brushedSlate
                            )
                        }
                    }

                    Text("\(receipt.finishedAt.formatted(date: .abbreviated, time: .shortened)) · \(receipt.inputCount) in → \(receipt.artifacts.count) out · \(String(format: "%.2fs", receipt.durationSeconds))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textTertiary)
                }

                Spacer()

                if !receipt.wasUndone {
                    Button("Undo to Trash") {
                        state.undoReceipt(receipt)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            // Byte comparison meter
            byteSavingsMeter

            // Artifacts
            VStack(spacing: 5) {
                ForEach(receipt.artifacts) { artifact in
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(receipt.wasUndone ? SluiceTheme.textTertiary : SluiceTheme.success)

                        Text(artifact.fileName)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(receipt.wasUndone ? SluiceTheme.textTertiary : SluiceTheme.textPrimary)
                            .lineLimit(1)

                        Text("#\(artifact.sha256.prefix(8))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(SluiceTheme.textTertiary)

                        Spacer()

                        Text(FileInspector.formatBytes(artifact.byteSize))
                            .font(.system(size: 10, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(SluiceTheme.textSecondary)

                        if !receipt.wasUndone {
                            Button {
                                state.revealInFinder(artifact.outputURL)
                            } label: {
                                Image(systemName: "folder")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(SluiceTheme.kilnAmber)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(SluiceTheme.recessed)
                    )
                }
            }

            if !receipt.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(receipt.warnings, id: \.self) { warning in
                        Text("Warning: \(warning)")
                            .font(.system(size: 10))
                            .foregroundStyle(SluiceTheme.caution)
                    }
                }
            }
        }
        .padding(16)
        .braunPanel(cornerRadius: 12, background: SluiceTheme.surface)
    }

    private var byteSavingsMeter: some View {
        let maxBytes = max(receipt.beforeBytes, receipt.afterBytes, 1)
        let beforeRatio = CGFloat(Double(receipt.beforeBytes) / Double(maxBytes))
        let afterRatio = CGFloat(Double(receipt.afterBytes) / Double(maxBytes))

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("BEFORE \(FileInspector.formatBytes(receipt.beforeBytes))")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.textSecondary)
                Spacer()
                Text("AFTER \(FileInspector.formatBytes(receipt.afterBytes))")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(receipt.savingsBytes >= 0 ? SluiceTheme.success : SluiceTheme.brushedSlate)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(SluiceTheme.recessed)
                        .frame(height: 6)
                    Capsule()
                        .fill(SluiceTheme.brushedSlate.opacity(0.45))
                        .frame(width: max(4, geo.size.width * beforeRatio), height: 6)
                    Capsule()
                        .fill(receipt.savingsBytes >= 0 ? SluiceTheme.success : SluiceTheme.kilnAmber)
                        .frame(width: max(4, geo.size.width * afterRatio), height: 6)
                }
            }
            .frame(height: 6)
        }
    }
}
