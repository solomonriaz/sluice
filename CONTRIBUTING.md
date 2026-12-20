# Contributing to Sluice

Thank you for helping improve **Sluice** — a local-first, native macOS file-pipeline studio.

## Development Requirements

- macOS 14.0+ (Sonoma or newer)
- Xcode 16+ (Swift 5.10+)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Architecture Rules

1. **Keep `SluiceCore` UI-free.** Do not import `SwiftUI` or `AppKit` inside `Sources/SluiceCore`. All core processors must remain testable via `swift test`.
2. **Never overwrite user originals.** Output paths must always flow through `FileInspector.uniqueOutputURL(...)` and staging directories.
3. **Never permanently delete user outputs.** Undo/rollback must use `FileManager.default.trashItem`.
4. **Gate all shell steps.** Any custom shell command execution must pass through `ShellSafetyEvaluator` and require explicit user approval.
5. **Do not commit `.xcodeproj`.** Edit `project.yml` and regenerate locally with `xcodegen generate`.

## Running Checks Locally

```bash
# Run pure engine unit tests
swift test

# Generate Xcode project and build universal Release app
make build

# Verify ad-hoc code signature and universal binary
make verify
```

## Pull Request Checklist

- [ ] `swift test` passes with zero regressions.
- [ ] New pipeline steps or transformers include deterministic XCTest coverage.
- [ ] No new external binary dependencies or telemetry added.
- [ ] `make verify` succeeds on macOS.
