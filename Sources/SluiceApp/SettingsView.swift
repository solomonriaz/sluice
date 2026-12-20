import SwiftUI

struct SettingsView: View {
    @Environment(SluiceState.self) private var state

    var body: some View {
        @Bindable var state = state

        Form {
            Section("Output Destination") {
                Picker("Save outputs", selection: $state.outputMode) {
                    ForEach(OutputDestinationMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                if state.outputMode == .dedicatedFolder {
                    HStack {
                        Text(state.dedicatedOutputPath.isEmpty ? "No folder chosen" : state.dedicatedOutputPath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(state.dedicatedOutputPath.isEmpty ? SluiceTheme.textTertiary : SluiceTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Choose…") {
                            state.chooseDedicatedOutputFolder()
                        }
                    }
                }

                TextField("Global filename suffix override (optional)", text: $state.suffixOverride)
                    .font(.system(size: 12, design: .monospaced))
                Text("Leave empty to use each recipe's default suffix (e.g. -clean, -framed, -compact).")
                    .font(.system(size: 10))
                    .foregroundStyle(SluiceTheme.textTertiary)
            }

            Section("Magnetic Drop-Shelf") {
                Picker("Dock edge", selection: $state.shelfDockEdge) {
                    ForEach(ShelfDockEdge.allCases) { edge in
                        Text(edge.displayName).tag(edge)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Security & Custom Shell Steps") {
                Toggle("Allow custom shell command steps", isOn: $state.allowShellCommands)
                Text("Disabled by default. Every custom shell step is audited by ShellSafetyEvaluator and still requires explicit per-run confirmation. Destructive commands (rm -rf, sudo, pipe-to-shell) are always blocked.")
                    .font(.system(size: 11))
                    .foregroundStyle(SluiceTheme.textSecondary)
            }

            Section("History & Storage") {
                HStack {
                    Text("\(state.receipts.count) stored receipt(s)")
                        .font(.system(size: 12, design: .monospaced))
                    Spacer()
                    Button("Clear Receipt History", role: .destructive) {
                        state.clearHistory()
                    }
                    .disabled(state.receipts.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 400)
        .background(SluiceTheme.canvas)
    }
}
