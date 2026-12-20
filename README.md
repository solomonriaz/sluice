<p align="center">
  <img src="./docs/assets/icon.png" alt="Sluice App Icon" width="128" height="128" />
</p>

<h1 align="center">Sluice</h1>

<p align="center">
  <strong>Zero-cloud, Dieter Rams-inspired native macOS file-pipeline studio.</strong><br />
  Drop images, PDFs, videos, CSVs, or JSON onto tactile recipes — powered exclusively by Apple frameworks.
</p>

<p align="center">
  <a href="https://github.com/solomonriaz/sluice/actions/workflows/ci.yml">
    <img src="https://github.com/solomonriaz/sluice/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <a href="./LICENSE">
    <img src="https://img.shields.io/badge/license-MIT-F97316.svg" alt="MIT License" />
  </a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-181A1E.svg" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/swift-5.10-F05138.svg" alt="Swift 5.10" />
  <img src="https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-94A3B8.svg" alt="Universal Binary" />
</p>

---

## Why Sluice?

Most file utilities either upload your private files to someone else's cloud, bundle gigabytes of unverified command-line binaries, or make you memorize arcane flags for everyday tasks.

**Sluice** turns macOS system frameworks (`ImageIO`, `CoreGraphics`, `PDFKit`, `AVFoundation`, `Vision`, and `CryptoKit`) into a fast, tactile, local-first workstation with:

- **Magnetic Drop-Shelf** (`⇧⌘D`) — A floating, non-activating `NSPanel` docked to your left or right screen edge. Drag files straight onto recipe pockets without switching windows.
- **Studio Screenshot Frame** — Live interactive canvas with 6 curated backdrops (**Obsidian**, **Nordic Ice**, **Sunset**, **Sage**, **Graphite**, **Paper**), adjustable padding, corner radius, ambient drop shadow, clipboard copy, and lossless PNG export.
- **Magic-Byte Inspection** — Detects true formats (`PNG`, `JPEG`, `GIF`, `HEIC`, `WebP`, `TIFF`, `PDF`, `MP4`, `MOV`, `JSON`, `CSV`, etc.), flags embedded **EXIF / GPS** metadata, and computes streaming **SHA-256** checksums.
- **Safe, Atomic Pipelines** — Outputs stage in temporary directories first, use collision-safe naming (`-2`, `-3`, …), **never overwrite originals**, and emit verified receipts with **Trash-only Undo**.
- **Visual Recipe Builder** — Chain, reorder, duplicate, import, and export custom `.json` recipe packs with live dry-run output previews.
- **Gated Shell Steps** — Optional custom shell steps are disabled by default, audited by `ShellSafetyEvaluator`, blocked on destructive patterns (`rm -rf`, `sudo`, pipe-to-shell, `dd`, `mkfs`, `chmod 777`), and require explicit per-run confirmation.

---

## Architecture

```mermaid
flowchart LR
    Drop["Drop Deck / Magnetic Shelf"] --> Inspect["FileInspector\n(Magic Bytes · ImageIO · SHA-256)"]
    Inspect --> Recommend["RecipeRecommender"]
    Recommend --> Engine["PipelineEngine Actor\n(Atomic Temp Staging)"]

    subgraph Core["SluiceCore (Pure Swift 5.10, UI-free)"]
        Engine --> Img["ImageProcessor\n(ImageIO · CoreGraphics)"]
        Engine --> PDF["PDFProcessor\n(PDFKit · Vision OCR)"]
        Engine --> Media["MediaProcessor\n(AVFoundation · GIF)"]
        Engine --> Data["DataTransformer\n(RFC-4180 CSV · JSON · Rename)"]
        Engine --> Shell["ShellSafetyEvaluator\n(Gated & Audited)"]
    end

    Engine --> Out["Collision-Safe Outputs\n(Never Overwrites Originals)"]
    Engine --> Receipts["receipts.json\n(SHA-256 Verified · Trash Undo)"]
```

---

## Built-In Recipes

| Recipe | Steps | Best For |
| --- | --- | --- |
| **Privacy Strip & Optimize** | `stripMetadata` → `resizeImage(2400)` | Removing EXIF/GPS/TIFF/IPTC and capping oversized photos |
| **Studio Screenshot Frame** | `stripMetadata` → `frameScreenshot(obsidian)` | Polishing captures for READMEs, docs, and release notes |
| **Merge PDFs** | `mergePDF` | Combining multiple PDFs into one ordered document |
| **PDF Shrink & Clean** | `compressPDF(144 DPI, 65%)` | Trimming bloated PDFs for email and upload |
| **PDF to Markdown (OCR)** | `ocrPDF` | Extracting scanned PDF pages via Vision accurate OCR |
| **Video → Crisp GIF** | `videoToGIF(12 fps, 640px, 12s)` | Turning short recordings into smooth looping GIFs |
| **Video → Compact MP4** | `transcodeVideo(720p H.264)` | Native AVFoundation transcoding for easy sharing |
| **JSON / CSV Swiss Knife** | `formatJSON` (auto-parses CSV) | Pretty-printing, key sorting, minifying, or parsing CSV |
| **CSV → JSON** | `csvToJSON` | Full RFC-4180 parsing (quotes, escaped `""`, newlines) |
| **Batch Rename + SHA-256** | `renamePattern` → `checksumManifest` | Templated naming + verified `SHA256SUMS.txt` output |

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘K` | Open fuzzy Command Palette |
| `⇧⌘D` | Toggle Magnetic Drop-Shelf |
| `⌘↩` | Run selected recipe on queued files |
| `⌘O` | Browse and queue files |
| `⇧⌘Z` | Undo last run (moves outputs to macOS Trash) |
| `⌘,` | Open Settings |

---

## Privacy & Safety Guarantees

- **100% offline**: Zero cloud APIs, zero analytics, zero telemetry, zero downloaded executables.
- **Non-destructive by design**: Input files are copied into an isolated staging directory; final outputs always pass through `FileInspector.uniqueOutputURL(...)`.
- **Reversible history**: Rolling back a receipt calls `FileManager.default.trashItem`, never permanent deletion.
- **Audited extensibility**: Custom shell steps remain off until enabled in Settings and are checked against `ShellSafetyEvaluator` on every run.

---

## Installation

### Download Prebuilt Universal DMG

1. Grab the latest `Sluice-macOS.dmg` from [Releases](https://github.com/solomonriaz/sluice/releases) (or the [CI workflow artifacts](https://github.com/solomonriaz/sluice/actions/workflows/ci.yml)).
2. Drag **Sluice.app** into `/Applications`.
3. Because open-source CI builds are ad-hoc signed rather than Apple-notarized, clear Gatekeeper quarantine once if macOS prompts:

```bash
xattr -cr /Applications/Sluice.app
```

### Build from Source

Requires **macOS 14.0+**, **Xcode 16+** (Swift 5.10+), and **XcodeGen**.

```bash
git clone https://github.com/solomonriaz/sluice.git
cd sluice

# Run pure SluiceCore unit tests
swift test

# Generate Sluice.xcodeproj and build universal Release app
brew install xcodegen   # if not installed
make build

# Verify signature & universal binary, or package DMG
make verify
make dmg
```

---

## Part of the Native macOS Suite

Sluice sits alongside companion local-first macOS utilities built with the same native SwiftUI + pure-core discipline:

- **[Kestrel](https://github.com/solomonriaz/kestrel)** — Companion native macOS utility by Solomon
- **[Calibre](https://github.com/solomonriaz/calibre)** — Companion native macOS utility by Solomon

---

## Contributing & Security

- Contributions are welcome — see [CONTRIBUTING.md](./CONTRIBUTING.md).
- Report security or safety issues via [SECURITY.md](./SECURITY.md).

## License

MIT License © 2026 [Solomon](https://github.com/solomonriaz).
