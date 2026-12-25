import Foundation

/// Deterministic, 2-space indented JSON serializer matching `JSON.stringify(value, null, 2) + "\n"`.
/// Preserves key order and avoids Swift JSONEncoder's `"key" : value` spacing so git diffs stay clean.
enum CleanJSON {
    enum Value {
        case object([(String, Value)])
        case array([Value])
        case string(String)
        case number(Double)
        case integer(Int)
        case null
    }

    static func serialize(_ value: Value) -> String {
        render(value, indentLevel: 0) + "\n"
    }

    static func encodeString(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x00..<0x20:
                out += String(format: "\\u%04x", scalar.value)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }

    private static func formatNumber(_ value: Double) -> String {
        if value.isFinite && value.truncatingRemainder(dividingBy: 1) == 0 && abs(value) < 1e15 {
            return String(Int(value))
        }
        // Keep concise decimal representation without trailing zeroes
        return String(format: "%.6f", value)
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }

    private static func render(_ value: Value, indentLevel: Int) -> String {
        let indent = String(repeating: "  ", count: indentLevel)
        let childIndent = String(repeating: "  ", count: indentLevel + 1)

        switch value {
        case .string(let s):
            return encodeString(s)
        case .integer(let i):
            return String(i)
        case .number(let d):
            return formatNumber(d)
        case .null:
            return "null"
        case .array(let items):
            if items.isEmpty { return "[]" }
            let rendered = items.map { "\(childIndent)\(render($0, indentLevel: indentLevel + 1))" }
            return "[\n" + rendered.joined(separator: ",\n") + "\n\(indent)]"
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            let rendered = pairs.map { key, val in
                "\(childIndent)\(encodeString(key)): \(render(val, indentLevel: indentLevel + 1))"
            }
            return "{\n" + rendered.joined(separator: ",\n") + "\n\(indent)}"
        }
    }
}
