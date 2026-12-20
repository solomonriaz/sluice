import SwiftUI
import AppKit

struct MenuBarView: View {
    @Environment(SluiceState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(state.isRunning ? SluiceTheme.kilnAmber : SluiceTheme.success)
                        .frame(width: 8, height: 8)
                    Text("SLUICE")
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .tracking(1.4)
                        .foregroundStyle(SluiceTheme.textPrimary)
                }
                Spacer()
                Text(FileInspector.formatBytes(state.lifetimeBytesSaved) + " saved")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.success)
            }

            Divider()
                .overlay(SluiceTheme.hairline)

            Button {
                state.toggleDropShelf()
            } label: {
                HStack {
                    Image(systemName: state.isShelfVisible ? "sidebar.right" : "rectangle.leadinghalf.inset.filled")
                        .foregroundStyle(SluiceTheme.kilnAmber)
                    Text(state.isShelfVisible ? "Hide Magnetic Drop-Shelf" : "Show Magnetic Drop-Shelf")
                    Spacer()
                    Text("⇧⌘D")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                openWindow(id: "studio")
                NSApp.activate()
            } label: {
                HStack {
                    Image(systemName: "macwindow")
                        .foregroundStyle(SluiceTheme.brushedSlate)
                    Text("Open Sluice Studio")
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let recent = state.receipts.first {
                Divider()
                    .overlay(SluiceTheme.hairline)

                VStack(alignment: .leading, spacing: 4) {
                    Text("LATEST RECEIPT")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(SluiceTheme.textTertiary)
                    HStack {
                        Text(recent.recipeName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(SluiceTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if recent.savingsBytes > 0 && !recent.wasUndone {
                            Text("−\(FileInspector.formatBytes(recent.savingsBytes))")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(SluiceTheme.success)
                        }
                    }
                    Text("\(recent.artifacts.count) file(s) · \(recent.finishedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(SluiceTheme.textTertiary)
                }
            }

            Divider()
                .overlay(SluiceTheme.hairline)

            HStack {
                Button("Undo Last") {
                    state.undoLatestReceipt()
                }
                .font(.system(size: 11))
                .buttonStyle(.plain)
                .foregroundStyle(SluiceTheme.textSecondary)
                .disabled(!state.receipts.contains { !$0.wasUndone })

                Spacer()

                Button("Quit Sluice") {
                    NSApp.terminate(nil)
                }
                .font(.system(size: 11))
                .buttonStyle(.plain)
                .foregroundStyle(SluiceTheme.danger)
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(SluiceTheme.surface)
    }
}
