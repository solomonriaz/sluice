import SwiftUI

struct CommandPaletteView: View {
    @Environment(SluiceState.self) private var state
    @State private var query = ""
    @FocusState private var isSearchFocused: Bool

    private struct PaletteItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbolName: String
        let badge: String
        let action: () -> Void
    }

    private var allItems: [PaletteItem] {
        var items: [PaletteItem] = [
            PaletteItem(
                id: "action-shelf",
                title: state.isShelfVisible ? "Hide Magnetic Drop-Shelf" : "Show Magnetic Drop-Shelf",
                subtitle: "Toggle floating edge-docked recipe pockets",
                symbolName: "rectangle.leadinghalf.inset.filled",
                badge: "⇧⌘D",
                action: { state.toggleDropShelf() }
            ),
            PaletteItem(
                id: "action-browse",
                title: "Add Files to Queue…",
                subtitle: "Open macOS file chooser",
                symbolName: "plus.square",
                badge: "⌘O",
                action: { state.openFilePicker() }
            ),
            PaletteItem(
                id: "action-frame",
                title: "Open Frame Studio",
                subtitle: "Interactive screenshot framing canvas",
                symbolName: "photo.artframe",
                badge: "VIEW",
                action: { state.selectedSection = .frameStudio }
            ),
            PaletteItem(
                id: "action-receipts",
                title: "Open Receipts",
                subtitle: "Review byte savings and SHA-256 checksums",
                symbolName: "checklist.checked",
                badge: "VIEW",
                action: { state.selectedSection = .receipts }
            ),
            PaletteItem(
                id: "action-undo",
                title: "Undo Last Run (Move to Trash)",
                subtitle: "Safely rolls back most recent receipt outputs",
                symbolName: "arrow.uturn.backward",
                badge: "⇧⌘Z",
                action: { state.undoLatestReceipt() }
            ),
            PaletteItem(
                id: "action-export",
                title: "Export Recipes JSON Pack…",
                subtitle: "Share or back up recipe definitions",
                symbolName: "square.and.arrow.up",
                badge: "JSON",
                action: { state.exportRecipesPack() }
            )
        ]

        for recipe in state.allRecipes {
            items.append(
                PaletteItem(
                    id: "recipe-\(recipe.id.uuidString)",
                    title: recipe.name,
                    subtitle: recipe.summary,
                    symbolName: recipe.symbolName,
                    badge: state.queuedFiles.isEmpty ? "SELECT" : "RUN",
                    action: {
                        state.selectedRecipeID = recipe.id
                        state.selectedSection = .dropDeck
                        if !state.queuedFiles.isEmpty {
                            state.run(recipe: recipe, on: state.queuedFiles.map(\.url))
                        }
                    }
                )
            )
        }
        return items
    }

    private var filteredItems: [PaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allItems }
        return allItems.filter { item in
            let haystack = "\(item.title) \(item.subtitle) \(item.badge)".lowercased()
            return fuzzyMatch(needle: trimmed, haystack: haystack)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.52)
                .ignoresSafeArea()
                .onTapGesture {
                    state.isCommandPalettePresented = false
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SluiceTheme.kilnAmber)
                    TextField("Search recipes or commands…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(SluiceTheme.textPrimary)
                        .focused($isSearchFocused)
                        .onSubmit {
                            if let first = filteredItems.first {
                                execute(first)
                            }
                        }
                    Button {
                        state.isCommandPalettePresented = false
                    } label: {
                        Text("ESC")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(SluiceTheme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 4).fill(SluiceTheme.recessed))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider().overlay(SluiceTheme.hairline)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredItems) { item in
                            Button {
                                execute(item)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: item.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(SluiceTheme.kilnAmber)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(SluiceTheme.textPrimary)
                                        Text(item.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(SluiceTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    SignalPill(text: item.badge, color: SluiceTheme.brushedSlate)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 360)
            }
            .frame(width: 560)
            .braunPanel(cornerRadius: 16, background: SluiceTheme.elevated, highlighted: true)
            .shadow(color: .black.opacity(0.6), radius: 30, x: 0, y: 16)
        }
        .onAppear {
            isSearchFocused = true
        }
    }

    private func execute(_ item: PaletteItem) {
        state.isCommandPalettePresented = false
        item.action()
    }

    private func fuzzyMatch(needle: String, haystack: String) -> Bool {
        if haystack.contains(needle) { return true }
        var hIndex = haystack.startIndex
        for char in needle {
            guard let found = haystack[hIndex...].firstIndex(of: char) else {
                return false
            }
            hIndex = haystack.index(after: found)
        }
        return true
    }
}
