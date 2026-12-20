import SwiftUI
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct FrameStudioView: View {
    @Environment(SluiceState.self) private var state

    @State private var sourceURL: URL?
    @State private var sourceImageData: Data?
    @State private var previewImage: NSImage?
    @State private var lastFramedPNG: Data?

    @State private var selectedPalette: FramePalette = .obsidian
    @State private var padding: Double = 72
    @State private var cornerRadius: Double = 18
    @State private var shadowRadius: Double = 32
    @State private var isDropTargeted = false

    var body: some View {
        HSplitView {
            canvasPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            controlsPane
                .frame(minWidth: 270, idealWidth: 295, maxWidth: 330)
        }
        .background(SluiceTheme.canvas)
        .onAppear {
            if sourceImageData == nil {
                sourceImageData = SampleWindowRenderer.makeSamplePNG()
            }
            renderPreview()
        }
        .onChange(of: selectedPalette) { _, _ in renderPreview() }
        .onChange(of: padding) { _, _ in renderPreview() }
        .onChange(of: cornerRadius) { _, _ in renderPreview() }
        .onChange(of: shadowRadius) { _, _ in renderPreview() }
    }

    private var canvasPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FRAME STUDIO")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(SluiceTheme.kilnAmber)
                    Text(sourceURL?.lastPathComponent ?? "Built-in Studio Sample Window")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(SluiceTheme.textPrimary)
                }
                Spacer()

                Button("Choose Image…") {
                    chooseImage()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if sourceURL != nil {
                    Button("Use Sample") {
                        sourceURL = nil
                        sourceImageData = SampleWindowRenderer.makeSamplePNG()
                        renderPreview()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(SluiceTheme.recessed)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? SluiceTheme.kilnAmber : SluiceTheme.hairline,
                                style: StrokeStyle(lineWidth: isDropTargeted ? 2.0 : 0.75, dash: isDropTargeted ? [8, 5] : [])
                            )
                    )

                if let previewImage {
                    Image(nsImage: previewImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(24)
                } else {
                    ContentUnavailableView("Drop a Screenshot", systemImage: "photo.artframe")
                }

                if isDropTargeted {
                    Text("Release to load into Frame Studio")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(SluiceTheme.kilnAmber))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                DropURLHelper.handleDrop(providers: providers) { urls in
                    if let first = urls.first {
                        loadImage(from: first)
                    }
                }
            }
        }
        .padding(24)
    }

    private var controlsPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("STUDIO PALETTE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.3)
                    .foregroundStyle(SluiceTheme.textTertiary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(FramePalette.allCases) { palette in
                        let isSelected = selectedPalette == palette
                        Button {
                            selectedPalette = palette
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(rgba: palette.startColor), Color(rgba: palette.midColor), Color(rgba: palette.endColor)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(height: 30)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                                    )

                                Text(palette.displayName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(SluiceTheme.textPrimary)
                                Text(palette.tagline)
                                    .font(.system(size: 9))
                                    .foregroundStyle(SluiceTheme.textTertiary)
                                    .lineLimit(1)
                            }
                            .padding(8)
                            .braunPanel(
                                cornerRadius: 9,
                                background: isSelected ? SluiceTheme.elevated : SluiceTheme.recessed,
                                highlighted: isSelected
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider().overlay(SluiceTheme.hairline)

            VStack(alignment: .leading, spacing: 14) {
                sliderControl(title: "PADDING", value: $padding, range: 0...180, unit: "px")
                sliderControl(title: "CORNER RADIUS", value: $cornerRadius, range: 0...48, unit: "px")
                sliderControl(title: "SHADOW DEPTH", value: $shadowRadius, range: 0...80, unit: "px")
            }

            Spacer()

            VStack(spacing: 8) {
                Button {
                    copyToClipboard()
                } label: {
                    Label("Copy PNG to Clipboard", systemImage: "doc.on.clipboard")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(SluiceTheme.kilnAmber)
                .disabled(lastFramedPNG == nil)

                Button {
                    exportPNGToDisk()
                } label: {
                    Label("Export Framed PNG…", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(lastFramedPNG == nil)
            }
        }
        .padding(20)
        .background(SluiceTheme.surface)
    }

    private func sliderControl(title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(SluiceTheme.textTertiary)
                Spacer()
                Text("\(Int(value.wrappedValue.rounded()))\(unit)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(SluiceTheme.textPrimary)
            }
            Slider(value: value, in: range)
                .tint(SluiceTheme.kilnAmber)
        }
    }

    private func renderPreview() {
        guard let sourceImageData else { return }
        if let png = try? ImageProcessor.frameScreenshot(
            data: sourceImageData,
            palette: selectedPalette,
            padding: Int(padding.rounded()),
            cornerRadius: Int(cornerRadius.rounded()),
            shadowRadius: Int(shadowRadius.rounded())
        ) {
            lastFramedPNG = png
            previewImage = NSImage(data: png)
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadImage(from: url)
        }
    }

    private func loadImage(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            sourceURL = url
            sourceImageData = data
            renderPreview()
        } catch {
            state.showToast("Could not load image: \(error.localizedDescription)", isError: true)
        }
    }

    private func copyToClipboard() {
        guard let png = lastFramedPNG else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        state.showToast("Copied framed PNG to clipboard")
    }

    private func exportPNGToDisk() {
        guard let png = lastFramedPNG else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let baseName = sourceURL?.deletingPathExtension().lastPathComponent ?? "sluice-frame"
        panel.nameFieldStringValue = "\(baseName)-framed.png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try png.write(to: url, options: .atomic)
                state.showToast("Exported \(url.lastPathComponent)")
            } catch {
                state.showToast("Export failed: \(error.localizedDescription)", isError: true)
            }
        }
    }
}

private enum SampleWindowRenderer {
    static func makeSamplePNG() -> Data? {
        let width = 760
        let height = 460
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        // Window body
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Top toolbar
        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1))
        ctx.fill(CGRect(x: 0, y: height - 46, width: width, height: 46))

        // Traffic lights
        let dots: [(CGFloat, CGColor)] = [
            (26, CGColor(srgbRed: 0.94, green: 0.33, blue: 0.31, alpha: 1)),
            (46, CGColor(srgbRed: 0.96, green: 0.72, blue: 0.24, alpha: 1)),
            (66, CGColor(srgbRed: 0.25, green: 0.78, blue: 0.38, alpha: 1))
        ]
        for (x, color) in dots {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: x, y: CGFloat(height - 29), width: 12, height: 12))
        }

        // Left sidebar
        ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 170, height: height - 46))

        // Sidebar indicator pills
        for i in 0..<5 {
            let y = CGFloat(height - 92 - i * 38)
            ctx.setFillColor(
                i == 0
                    ? CGColor(srgbRed: 0.98, green: 0.45, blue: 0.09, alpha: 0.85)
                    : CGColor(srgbRed: 0.32, green: 0.36, blue: 0.43, alpha: 0.45)
            )
            let pill = CGPath(roundedRect: CGRect(x: 20, y: y, width: i == 0 ? 130 : 108, height: 14), cornerWidth: 7, cornerHeight: 7, transform: nil)
            ctx.addPath(pill)
            ctx.fillPath()
        }

        // Main dashboard cards
        let card1 = CGPath(roundedRect: CGRect(x: 200, y: 248, width: 526, height: 132), cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1))
        ctx.addPath(card1)
        ctx.fillPath()

        // Amber bar telemetry inside top card
        let barHeights: [CGFloat] = [34, 58, 42, 76, 64, 92, 84, 70, 52, 88, 66, 98]
        for (i, h) in barHeights.enumerated() {
            let bx = CGFloat(226 + i * 40)
            let bar = CGPath(roundedRect: CGRect(x: bx, y: 270, width: 24, height: h), cornerWidth: 5, cornerHeight: 5, transform: nil)
            ctx.setFillColor(
                i == barHeights.count - 1
                    ? CGColor(srgbRed: 0.98, green: 0.45, blue: 0.09, alpha: 1.0)
                    : CGColor(srgbRed: 0.58, green: 0.64, blue: 0.72, alpha: 0.45)
            )
            ctx.addPath(bar)
            ctx.fillPath()
        }

        // Lower two cards
        for col in 0..<2 {
            let x = CGFloat(200 + col * 272)
            let card = CGPath(roundedRect: CGRect(x: x, y: 40, width: 254, height: 184), cornerWidth: 12, cornerHeight: 12, transform: nil)
            ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1))
            ctx.addPath(card)
            ctx.fillPath()

            for row in 0..<4 {
                let ry = CGFloat(176 - row * 34)
                let line = CGPath(roundedRect: CGRect(x: x + 22, y: ry, width: CGFloat(190 - row * 24), height: 12), cornerWidth: 6, cornerHeight: 6, transform: nil)
                ctx.setFillColor(CGColor(srgbRed: 0.58, green: 0.64, blue: 0.72, alpha: row == 0 ? 0.65 : 0.28))
                ctx.addPath(line)
                ctx.fillPath()
            }
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
