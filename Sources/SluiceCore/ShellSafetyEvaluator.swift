import Foundation

public enum SafetyLevel: String, Codable, Sendable, Equatable {
    case safe
    case caution
    case blocked

    public var displayName: String {
        switch self {
        case .safe: return "Safe"
        case .caution: return "Caution"
        case .blocked: return "Blocked"
        }
    }

    public var symbolName: String {
        switch self {
        case .safe: return "checkmark.shield"
        case .caution: return "exclamationmark.triangle"
        case .blocked: return "xmark.octagon.fill"
        }
    }
}

public struct SafetyAssessment: Codable, Sendable, Equatable {
    public let level: SafetyLevel
    public let reasons: [String]
    public let commandPreview: String

    public init(level: SafetyLevel, reasons: [String], commandPreview: String) {
        self.level = level
        self.reasons = reasons
        self.commandPreview = commandPreview
    }

    public var isRunnable: Bool {
        level != .blocked
    }
}

public enum ShellSafetyEvaluator {
    private struct PatternRule {
        let regex: String
        let level: SafetyLevel
        let reason: String
    }

    private static let rules: [PatternRule] = [
        // Blocked patterns
        PatternRule(
            regex: #"(?:^|[;&|]\s*)sudo(?:\s|$)"#,
            level: .blocked,
            reason: "Privilege escalation via `sudo` is blocked."
        ),
        PatternRule(
            regex: #"(?:^|[;&|]\s*)(?:doas|su)(?:\s|$)"#,
            level: .blocked,
            reason: "Privilege escalation via `su`/`doas` is blocked."
        ),
        PatternRule(
            regex: #"\brm\b[^\n;&|]*(?:-[a-zA-Z]*r[a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*r|--recursive\s+--force|--force\s+--recursive)"#,
            level: .blocked,
            reason: "Recursive forced deletion (`rm -rf`) is blocked."
        ),
        PatternRule(
            regex: #"\brm\b[^\n;&|]*\s-[a-zA-Z]*r[a-zA-Z]*\b[^\n;&|]*\s-[a-zA-Z]*f[a-zA-Z]*\b"#,
            level: .blocked,
            reason: "Split recursive forced deletion (`rm -r -f`) is blocked."
        ),
        PatternRule(
            regex: #"\b(curl|wget)\b[^|]*\|\s*(?:env\s+)?(?:sh|bash|zsh|fish|python3?|perl|ruby)\b"#,
            level: .blocked,
            reason: "Piping remote downloads directly into an interpreter is blocked."
        ),
        PatternRule(
            regex: #"\bbase64\b[^|]*\|\s*(?:sh|bash|zsh)\b"#,
            level: .blocked,
            reason: "Executing base64-decoded payloads in a shell is blocked."
        ),
        PatternRule(
            regex: #"\bdd\b[^\n]*\bof=/dev/"#,
            level: .blocked,
            reason: "Raw device writes via `dd of=/dev/...` are blocked."
        ),
        PatternRule(
            regex: #"\b(mkfs(\.[a-z0-9]+)?|newfs(_[a-z0-9]+)?|fdisk)\b"#,
            level: .blocked,
            reason: "Filesystem formatting or partition tools are blocked."
        ),
        PatternRule(
            regex: #"\bdiskutil\s+(erase|partition|zeroDisk|secureErase)\b"#,
            level: .blocked,
            reason: "Destructive `diskutil` operations are blocked."
        ),
        PatternRule(
            regex: #"\bchmod\b[^\n;&|]*\s(?:0?777|a\+rwx)\b"#,
            level: .blocked,
            reason: "World-writable permission grants (`chmod 777`) are blocked."
        ),
        PatternRule(
            regex: #":\s*\(\s*\)\s*\{\s*:\s*\|\s*:\s*&\s*\}\s*;\s*:"#,
            level: .blocked,
            reason: "Fork-bomb pattern detected and blocked."
        ),
        PatternRule(
            regex: #"\b(shutdown|reboot|halt|poweroff)\b"#,
            level: .blocked,
            reason: "System power-control commands are blocked."
        ),
        PatternRule(
            regex: #"\bnc\b[^\n]*\s-e\b"#,
            level: .blocked,
            reason: "Reverse-shell netcat invocation is blocked."
        ),

        // Caution patterns
        PatternRule(
            regex: #"(?:^|[;&|]\s*)rm(?:\s|$)"#,
            level: .caution,
            reason: "Command deletes files via `rm`; verify targets carefully."
        ),
        PatternRule(
            regex: #"\b(curl|wget)\b"#,
            level: .caution,
            reason: "Command may perform outbound network requests."
        ),
        PatternRule(
            regex: #"\b(chmod|chown|xattr)\b"#,
            level: .caution,
            reason: "Command modifies file permissions or extended attributes."
        ),
        PatternRule(
            regex: #"\b(sh|bash|zsh)\s+-c\b"#,
            level: .caution,
            reason: "Executes an inline shell script string."
        ),
        PatternRule(
            regex: #"\bosascript\b"#,
            level: .caution,
            reason: "Automates macOS apps via AppleScript."
        ),
        PatternRule(
            regex: #"\b(python3?|perl|ruby|node)\b"#,
            level: .caution,
            reason: "Invokes a general-purpose scripting runtime."
        ),
        PatternRule(
            regex: #"\bdd\b"#,
            level: .caution,
            reason: "Invokes `dd` low-level copy utility."
        ),
        PatternRule(
            regex: #"\beval\b"#,
            level: .caution,
            reason: "Evaluates dynamic shell expressions."
        )
    ]

    public static func evaluate(executable: String, arguments: [String]) -> SafetyAssessment {
        let trimmedExec = executable.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = ([trimmedExec] + arguments).joined(separator: " ").trimmingCharacters(in: .whitespaces)

        guard !trimmedExec.isEmpty else {
            return SafetyAssessment(
                level: .blocked,
                reasons: ["Executable path cannot be empty."],
                commandPreview: preview
            )
        }

        // Check normalized basename if user supplied a full path (e.g. /bin/rm)
        let baseExec = URL(fileURLWithPath: trimmedExec).lastPathComponent
        let normalizedCommand = ([baseExec] + arguments).joined(separator: " ")

        var blockedReasons: [String] = []
        var cautionReasons: [String] = []

        for rule in rules {
            guard let expression = try? NSRegularExpression(pattern: rule.regex, options: [.caseInsensitive]) else {
                continue
            }
            let rawRange = NSRange(preview.startIndex..<preview.endIndex, in: preview)
            let normRange = NSRange(normalizedCommand.startIndex..<normalizedCommand.endIndex, in: normalizedCommand)

            let matchedRaw = expression.firstMatch(in: preview, options: [], range: rawRange) != nil
            let matchedNorm = expression.firstMatch(in: normalizedCommand, options: [], range: normRange) != nil

            if matchedRaw || matchedNorm {
                switch rule.level {
                case .blocked:
                    if !blockedReasons.contains(rule.reason) {
                        blockedReasons.append(rule.reason)
                    }
                case .caution:
                    if !cautionReasons.contains(rule.reason) {
                        cautionReasons.append(rule.reason)
                    }
                case .safe:
                    break
                }
            }
        }

        if !blockedReasons.isEmpty {
            return SafetyAssessment(
                level: .blocked,
                reasons: blockedReasons,
                commandPreview: preview
            )
        }

        if !cautionReasons.isEmpty {
            return SafetyAssessment(
                level: .caution,
                reasons: cautionReasons,
                commandPreview: preview
            )
        }

        return SafetyAssessment(
            level: .safe,
            reasons: ["No risky patterns detected. Explicit user approval is still required before execution."],
            commandPreview: preview
        )
    }
}
