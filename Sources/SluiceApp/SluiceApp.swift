import SwiftUI
import AppKit

@main
struct SluiceApp: App {
    @State private var state = SluiceState()

    var body: some Scene {
        WindowGroup("Sluice", id: "studio") {
            StudioView()
                .environment(state)
                .preferredColorScheme(.dark)
                .frame(minWidth: 940, minHeight: 620)
        }
        .defaultSize(width: 1140, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Files…") {
                    state.openFilePicker()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandMenu("Sluice") {
                Button("Command Palette…") {
                    state.isCommandPalettePresented.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button(state.isShelfVisible ? "Hide Magnetic Drop-Shelf" : "Show Magnetic Drop-Shelf") {
                    state.toggleDropShelf()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Run Selected Recipe") {
                    state.runSelectedRecipe()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(state.queuedFiles.isEmpty || state.isRunning)

                Divider()

                Button("Undo Last Run (Move to Trash)") {
                    state.undoLatestReceipt()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra("Sluice", systemImage: "tray.and.arrow.down.fill") {
            MenuBarView()
                .environment(state)
                .preferredColorScheme(.dark)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(state)
                .preferredColorScheme(.dark)
        }
    }
}
