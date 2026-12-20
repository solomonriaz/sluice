import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class DropShelfPanelController {
    private let panel: NSPanel
    private var currentEdge: ShelfDockEdge = .right
    private let panelWidth: CGFloat = 248
    private let panelHeight: CGFloat = 468

    init(state: SluiceState) {
        let contentRect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        let panel = NSPanel(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(
            rootView: DropShelfView()
                .environment(state)
        )
        self.panel = panel
    }

    func showShelf(on edge: ShelfDockEdge) {
        currentEdge = edge
        let target = dockedFrame(for: edge)
        panel.setFrame(target, display: true)
        panel.orderFrontRegardless()
    }

    func hideShelf() {
        panel.orderOut(nil)
    }

    func updateDockEdge(_ edge: ShelfDockEdge) {
        currentEdge = edge
        guard panel.isVisible else { return }
        let target = dockedFrame(for: edge)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
        }
    }

    private func dockedFrame(for edge: ShelfDockEdge) -> NSRect {
        let screenFrame = NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 12
        let x: CGFloat
        switch edge {
        case .right:
            x = screenFrame.maxX - panelWidth - margin
        case .left:
            x = screenFrame.minX + margin
        }
        let y = screenFrame.midY - (panelHeight / 2.0)
        return NSRect(x: x, y: y, width: panelWidth, height: panelHeight)
    }
}
