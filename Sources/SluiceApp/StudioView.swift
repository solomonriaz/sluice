import SwiftUI

struct StudioView: View {
    @Environment(SluiceState.self) private var state

    var body: some View {
        @Bindable var state = state

        ZStack {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 260)
            } detail: {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(SluiceTheme.canvas)
            }
            .background(SluiceTheme.canvas)

            if state.isCommandPalettePresented {
                CommandPaletteView()
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(20)
            }

            if let toast = state.toast {
                VStack {
                    Spacer()
                    toastView(toast)
                        .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(30)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.18), value: state.isCommandPalettePresented)
        .animation(.easeOut(duration: 0.2), value: state.toast?.id)
        .sheet(item: $state.shellConfirmation) { request in
            ShellConfirmationSheet(request: request)
        }
    }

    private var sidebar: some View {
        @Bindable var state = state

        return VStack(alignment: .leading, spacing: 0) {
            // Brand masthead
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [SluiceTheme.kilnAmber, Color(hex: "#C2410C")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("SLUICE")
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(SluiceTheme.textPrimary)
                    Text("Local File Pipeline")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(SluiceTheme.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 16)

            Divider()
                .overlay(SluiceTheme.hairline)

            List(StudioSection.allCases, selection: $state.selectedSection) { section in
                HStack(spacing: 10) {
                    Image(systemName: section.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(state.selectedSection == section ? SluiceTheme.kilnAmber : SluiceTheme.textSecondary)
                        .frame(width: 18)
                    Text(section.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(state.selectedSection == section ? SluiceTheme.textPrimary : SluiceTheme.textSecondary)
                    Spacer()
                    if section == .dropDeck && !state.queuedFiles.isEmpty {
                        Text("\(state.queuedFiles.count)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(SluiceTheme.kilnAmber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(SluiceTheme.kilnAmber.opacity(0.16)))
                    } else if section == .receipts && !state.receipts.isEmpty {
                        Text("\(state.receipts.count)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(SluiceTheme.textTertiary)
                    }
                }
                .padding(.vertical, 4)
                .tag(section)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Divider()
                .overlay(SluiceTheme.hairline)

            // Bottom telemetry meter & Magnetic Shelf toggle
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SAVED")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(SluiceTheme.textTertiary)
                    Spacer()
                    Text(FileInspector.formatBytes(state.lifetimeBytesSaved))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(state.lifetimeBytesSaved > 0 ? SluiceTheme.success : SluiceTheme.textSecondary)
                }

                Button {
                    state.toggleDropShelf()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: state.isShelfVisible ? "sidebar.right" : "rectangle.leadinghalf.inset.filled")
                            .font(.system(size: 11, weight: .semibold))
                        Text(state.isShelfVisible ? "Hide Drop-Shelf" : "Magnetic Drop-Shelf")
                            .font(.system(size: 11, weight: .semibold))
                        Spacer()
                        Text("⇧⌘D")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(SluiceTheme.textTertiary)
                    }
                    .foregroundStyle(state.isShelfVisible ? SluiceTheme.kilnAmber : SluiceTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .braunPanel(
                        cornerRadius: 8,
                        background: state.isShelfVisible ? SluiceTheme.kilnAmber.opacity(0.12) : SluiceTheme.elevated,
                        highlighted: state.isShelfVisible
                    )
                }
                .buttonStyle(.plain)

                Button {
                    state.isCommandPalettePresented = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                        Text("Command Palette")
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                        Text("⌘K")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(SluiceTheme.textTertiary)
                    }
                    .foregroundStyle(SluiceTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(SluiceTheme.recessed)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(SluiceTheme.hairline, lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
        .background(SluiceTheme.surface)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch state.selectedSection {
        case .dropDeck:
            DropDeckView()
        case .recipes:
            RecipesView()
        case .frameStudio:
            FrameStudioView()
        case .receipts:
            ReceiptsView()
        }
    }

    private func toastView(_ toast: ToastBanner) -> some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(toast.isError ? SluiceTheme.danger : SluiceTheme.success)
            Text(toast.message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SluiceTheme.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule(style: .continuous)
                .fill(SluiceTheme.elevated)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    toast.isError ? SluiceTheme.danger.opacity(0.45) : SluiceTheme.hairlineStrong,
                    lineWidth: 0.75
                )
        )
        .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 8)
    }
}

private struct ShellConfirmationSheet: View {
    @Environment(SluiceState.self) private var state
    let request: ShellConfirmationRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: request.hasBlocked ? "xmark.octagon.fill" : "terminal.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(request.hasBlocked ? SluiceTheme.danger : SluiceTheme.caution)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.hasBlocked ? "Shell Step Blocked" : "Approve Shell Step")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(SluiceTheme.textPrimary)
                    Text("Recipe: \(request.recipe.name)")
                        .font(.system(size: 12))
                        .foregroundStyle(SluiceTheme.textSecondary)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(request.assessments, id: \.stepID) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                SafetyBadge(assessment: entry.assessment)
                                Spacer()
                            }
                            Text(entry.assessment.commandPreview)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(SluiceTheme.textPrimary)
                                .textSelection(.enabled)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(SluiceTheme.recessed)
                                )
                            ForEach(entry.assessment.reasons, id: \.self) { reason in
                                Text("• \(reason)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(SluiceTheme.textSecondary)
                            }
                        }
                        .padding(12)
                        .braunPanel(cornerRadius: 10, background: SluiceTheme.elevated)
                    }
                }
            }
            .frame(maxHeight: 260)

            HStack {
                Spacer()
                Button("Cancel") {
                    state.shellConfirmation = nil
                }
                .keyboardShortcut(.cancelAction)

                if !request.hasBlocked {
                    Button("Approve & Run") {
                        state.confirmShellRun(request)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SluiceTheme.kilnAmber)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 500)
        .background(SluiceTheme.surface)
    }
}
