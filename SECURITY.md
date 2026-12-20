# Security Policy

## Local-First Privacy Guarantee

Sluice runs **100% locally on your Mac**:

- No cloud uploads, analytics, crash reporting, or telemetry.
- No third-party runtime binaries downloaded at runtime.
- Image, PDF, video, CSV/JSON, hashing, and OCR processing use Apple system frameworks (`ImageIO`, `CoreGraphics`, `PDFKit`, `AVFoundation`, `Vision`, `CryptoKit`).
- Original input files are never overwritten or deleted.
- Generated outputs are placed in atomic staging directories first and assigned collision-safe filenames.
- Rollback/Undo moves generated outputs to the macOS Trash rather than calling permanent deletion APIs.

## Custom Shell Step Safeguards

Sluice ships with an optional custom shell step capability for advanced users. Because shell execution carries inherent risk:

- Shell steps are **disabled by default** in Settings.
- Every shell step is evaluated by `ShellSafetyEvaluator`, blocking destructive patterns (`rm -rf`, `sudo`, pipe-to-shell downloads, `dd`, `mkfs`, `chmod 777`, fork bombs, etc.).
- Even steps classified as `safe` or `caution` require explicit per-run user confirmation before executing.

## Reporting a Vulnerability

If you discover a security issue — particularly a path traversal, overwrite bug, or shell-safety bypass — please report it responsibly via a private GitHub Security Advisory on [solomonriaz/sluice](https://github.com/solomonriaz/sluice/security/advisories). Do not open public issues with exploit details for unpatched vulnerabilities.
