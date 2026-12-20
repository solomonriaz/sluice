import Foundation
import CoreFoundation

public enum DataTransformerError: LocalizedError, Sendable {
    case invalidUTF8
    case invalidJSON(String)
    case invalidCSV(String)
    case notArrayOfObjects

    public var errorDescription: String? {
        switch self {
        case .invalidUTF8:
            return "Input data is not valid UTF-8 text."
        case .invalidJSON(let message):
            return "Invalid JSON: \(message)"
        case .invalidCSV(let message):
            return "Invalid CSV: \(message)"
        case .notArrayOfObjects:
            return "JSON-to-CSV conversion expects an array of objects (or a single object)."
        }
    }
}

public enum DataTransformer {
    // MARK: - RFC-4180 CSV Parser & Serializer

    public static func parseCSV(_ input: String, delimiter: Character = ",") throws -> [[String]] {
        var source = input
        if source.hasPrefix("\u{FEFF}") {
            source.removeFirst()
        }
        guard !source.isEmpty else { return [] }

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        var fieldStarted = false

        var index = source.startIndex
        while index < source.endIndex {
            let char = source[index]

            if inQuotes {
                if char == "\"" {
                    let next = source.index(after: index)
                    if next < source.endIndex && source[next] == "\"" {
                        currentField.append("\"")
                        index = source.index(after: next)
                        continue
                    } else {
                        inQuotes = false
                        index = next
                        continue
                    }
                } else {
                    currentField.append(char)
                    index = source.index(after: index)
                    continue
                }
            } else {
                if char == "\"" {
                    if !currentField.isEmpty {
                        throw DataTransformerError.invalidCSV("Unexpected quote inside unquoted field.")
                    }
                    inQuotes = true
                    fieldStarted = true
                    index = source.index(after: index)
                    continue
                } else if char == delimiter {
                    currentRow.append(currentField)
                    currentField = ""
                    fieldStarted = true
                    index = source.index(after: index)
                    continue
                } else if char == "\r" {
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                    fieldStarted = false
                    let next = source.index(after: index)
                    if next < source.endIndex && source[next] == "\n" {
                        index = source.index(after: next)
                    } else {
                        index = next
                    }
                    continue
                } else if char == "\n" {
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                    fieldStarted = false
                    index = source.index(after: index)
                    continue
                } else {
                    currentField.append(char)
                    fieldStarted = true
                    index = source.index(after: index)
                    continue
                }
            }
        }

        if inQuotes {
            throw DataTransformerError.invalidCSV("Unclosed quoted field.")
        }

        if fieldStarted || !currentRow.isEmpty || !currentField.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        return rows
    }

    public static func serializeCSV(
        rows: [[String]],
        delimiter: Character = ",",
        lineEnding: String = "\n"
    ) -> String {
        let delimiterString = String(delimiter)
        return rows.map { row in
            row.map { field in
                let needsQuoting = field.contains(delimiter) ||
                    field.contains("\"") ||
                    field.contains("\n") ||
                    field.contains("\r")
                if needsQuoting {
                    let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
                    return "\"\(escaped)\""
                }
                return field
            }.joined(separator: delimiterString)
        }.joined(separator: lineEnding) + (rows.isEmpty ? "" : lineEnding)
    }

    // MARK: - CSV <-> JSON

    public static func csvToJSON(
        _ csvData: Data,
        pretty: Bool = true,
        sortKeys: Bool = true,
        coerceTypes: Bool = false,
        delimiter: Character = ","
    ) throws -> Data {
        guard let text = String(data: csvData, encoding: .utf8) else {
            throw DataTransformerError.invalidUTF8
        }

        let rows = try parseCSV(text, delimiter: delimiter)
        guard let rawHeaders = rows.first else {
            return Data("[]\n".utf8)
        }

        // Deduplicate and fill blank headers deterministically
        var headers: [String] = []
        var counts: [String: Int] = [:]
        for (idx, header) in rawHeaders.enumerated() {
            let trimmed = header.trimmingCharacters(in: .whitespaces)
            let base = trimmed.isEmpty ? "column_\(idx + 1)" : trimmed
            let seen = counts[base, default: 0]
            counts[base] = seen + 1
            headers.append(seen == 0 ? base : "\(base)_\(seen + 1)")
        }

        var objects: [[String: Any]] = []
        for row in rows.dropFirst() {
            var dict: [String: Any] = [:]
            for (idx, header) in headers.enumerated() {
                let rawValue = idx < row.count ? row[idx] : ""
                if coerceTypes {
                    dict[header] = coerceScalar(rawValue)
                } else {
                    dict[header] = rawValue
                }
            }
            objects.append(dict)
        }

        var options: JSONSerialization.WritingOptions = [.withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        if sortKeys { options.insert(.sortedKeys) }

        var output = try JSONSerialization.data(withJSONObject: objects, options: options)
        if pretty {
            output.append(0x0A)
        }
        return output
    }

    public static func jsonToCSV(_ jsonData: Data, delimiter: Character = ",") throws -> Data {
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: jsonData, options: [])
        } catch {
            throw DataTransformerError.invalidJSON(error.localizedDescription)
        }

        let records: [[String: Any]]
        if let array = parsed as? [[String: Any]] {
            records = array
        } else if let single = parsed as? [String: Any] {
            records = [single]
        } else {
            throw DataTransformerError.notArrayOfObjects
        }

        guard !records.isEmpty else {
            return Data()
        }

        var keySet = Set<String>()
        for record in records {
            keySet.formUnion(record.keys)
        }
        let headers = keySet.sorted()

        var rows: [[String]] = [headers]
        for record in records {
            let row = headers.map { key -> String in
                guard let value = record[key] else { return "" }
                return stringifyJSONValue(value)
            }
            rows.append(row)
        }

        let csvString = serializeCSV(rows: rows, delimiter: delimiter)
        guard let output = csvString.data(using: .utf8) else {
            throw DataTransformerError.invalidUTF8
        }
        return output
    }

    // MARK: - JSON Formatting

    public static func formatJSON(
        _ jsonData: Data,
        sortKeys: Bool = true,
        minified: Bool = false
    ) throws -> Data {
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed])
        } catch {
            throw DataTransformerError.invalidJSON(error.localizedDescription)
        }

        var options: JSONSerialization.WritingOptions = [.withoutEscapingSlashes]
        if !minified { options.insert(.prettyPrinted) }
        if sortKeys { options.insert(.sortedKeys) }

        var data = try JSONSerialization.data(withJSONObject: parsed, options: options)
        if !minified {
            data.append(0x0A)
        }
        return data
    }

    // MARK: - Batch Rename Templates

    public static func renderRenameTemplate(
        _ template: String,
        sourceURL: URL,
        index: Int,
        date: Date = Date(),
        hash8: String
    ) -> String {
        let trimmedTemplate = template.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTemplate = trimmedTemplate.isEmpty ? "{stem}-{index:03}.{ext}" : trimmedTemplate

        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        let shortHash = String(hash8.lowercased().prefix(8))
        let hasExtToken = effectiveTemplate.contains("{ext}")

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let dateString = formatter.string(from: date)

        var rendered = effectiveTemplate
            .replacingOccurrences(of: "{stem}", with: stem)
            .replacingOccurrences(of: "{ext}", with: ext)
            .replacingOccurrences(of: "{date}", with: dateString)
            .replacingOccurrences(of: "{hash8}", with: shortHash)
            .replacingOccurrences(of: "{index}", with: String(index))

        // Replace padded {index:0N} tokens in reverse order so ranges remain valid
        if let regex = try? NSRegularExpression(pattern: #"\{index:0?(\d+)\}"#, options: []) {
            let fullRange = NSRange(rendered.startIndex..<rendered.endIndex, in: rendered)
            let matches = regex.matches(in: rendered, options: [], range: fullRange).reversed()
            for match in matches {
                guard let matchRange = Range(match.range, in: rendered),
                      let widthRange = Range(match.range(at: 1), in: rendered),
                      let width = Int(rendered[widthRange]) else {
                    continue
                }
                let clampedWidth = max(1, min(12, width))
                let formatted = String(format: "%0\(clampedWidth)d", index)
                rendered.replaceSubrange(matchRange, with: formatted)
            }
        }

        // Remove trailing orphan dot if source had no extension
        if ext.isEmpty && rendered.hasSuffix(".") {
            rendered.removeLast()
        }

        rendered = FileInspector.sanitizeFilenameComponent(rendered)

        if !hasExtToken && !ext.isEmpty {
            let suffix = ".\(ext)"
            if !rendered.lowercased().hasSuffix(suffix.lowercased()) {
                rendered += suffix
            }
        }

        return rendered
    }

    // MARK: - SHA-256 Checksum Manifest

    public static func checksumManifest(entries: [(fileName: String, sha256: String)]) -> Data {
        let lines = entries
            .sorted { $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending }
            .map { "\($0.sha256.lowercased())  \($0.fileName)" }
        let body = lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
        return Data(body.utf8)
    }

    // MARK: - Private Helpers

    private static func coerceScalar(_ raw: String) -> Any {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return NSNull() }
        if trimmed.lowercased() == "true" { return true }
        if trimmed.lowercased() == "false" { return false }
        if let intVal = Int(trimmed), !(trimmed.count > 1 && trimmed.hasPrefix("0")) {
            return intVal
        }
        if let doubleVal = Double(trimmed), !(trimmed.count > 1 && trimmed.hasPrefix("0") && !trimmed.hasPrefix("0.")) {
            return doubleVal
        }
        return raw
    }

    private static func stringifyJSONValue(_ value: Any) -> String {
        if value is NSNull { return "" }
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return String(describing: value)
    }
}
