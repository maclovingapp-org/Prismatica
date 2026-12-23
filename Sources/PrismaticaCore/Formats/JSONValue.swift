import Foundation

/// A JSON value that keeps object keys in document order.
///
/// `JSONSerialization` returns unordered dictionaries, but palette order is
/// meaningful: `{"sand": "#…", "sea": "#…"}` must import as sand, then sea.
/// This small reader/writer keeps order and reports syntax errors by line and
/// column.
enum JSONValue: Equatable, Sendable {
    case object([(key: String, value: JSONValue)])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case let (.object(a), .object(b)):
            a.count == b.count && zip(a, b).allSatisfy { $0.key == $1.key && $0.value == $1.value }
        case let (.array(a), .array(b)): a == b
        case let (.string(a), .string(b)): a == b
        case let (.number(a), .number(b)): a == b
        case let (.bool(a), .bool(b)): a == b
        case (.null, .null): true
        default: false
        }
    }

    subscript(key: String) -> JSONValue? {
        guard case .object(let members) = self else { return nil }
        return members.first { $0.key == key }?.value
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var numberValue: Double? {
        if case .number(let n) = self { return n }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    // MARK: - Writing

    /// Pretty-printed with two-space indentation. Arrays of scalars stay on one
    /// line so channel triples read naturally.
    func prettyPrinted(indent: String = "") -> String {
        let inner = indent + "  "
        switch self {
        case .object(let members):
            if members.isEmpty { return "{}" }
            let body = members.map { "\(inner)\(ExportText.json($0.key)): \($0.value.prettyPrinted(indent: inner))" }
            return "{\n" + body.joined(separator: ",\n") + "\n\(indent)}"
        case .array(let items):
            if items.isEmpty { return "[]" }
            if items.allSatisfy(\.isScalar) {
                return "[" + items.map { $0.prettyPrinted() }.joined(separator: ", ") + "]"
            }
            return "[\n" + items.map { inner + $0.prettyPrinted(indent: inner) }.joined(separator: ",\n") + "\n\(indent)]"
        case .string(let s): return ExportText.json(s)
        case .number(let n): return ExportText.number(n)
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        }
    }

    private var isScalar: Bool {
        switch self {
        case .object, .array: false
        default: true
        }
    }

    // MARK: - Reading

    struct SyntaxError: Error, Equatable {
        let message: String
    }

    static func parse(_ text: String) throws(SyntaxError) -> JSONValue {
        var reader = Reader(scalars: Array(text.unicodeScalars))
        reader.skipWhitespace()
        let value = try reader.value(depth: 0)
        reader.skipWhitespace()
        guard reader.isAtEnd else { throw reader.error("Unexpected text after the end of the JSON value") }
        return value
    }

    private struct Reader {
        let scalars: [Unicode.Scalar]
        var index = 0
        static let maximumDepth = 256

        var isAtEnd: Bool { index >= scalars.count }
        var current: Unicode.Scalar? { isAtEnd ? nil : scalars[index] }

        func error(_ message: String) -> SyntaxError {
            var line = 1, column = 1
            for scalar in scalars[..<min(index, scalars.count)] {
                if scalar == "\n" { line += 1; column = 1 } else { column += 1 }
            }
            return SyntaxError(message: "\(message) at line \(line), column \(column).")
        }

        mutating func skipWhitespace() {
            while let c = current, c == " " || c == "\n" || c == "\r" || c == "\t" { index += 1 }
        }

        mutating func expect(_ scalar: Unicode.Scalar) throws(SyntaxError) {
            guard current == scalar else {
                throw error(current.map { "Expected “\(scalar)” but found “\($0)”" } ?? "Expected “\(scalar)” but the file ended")
            }
            index += 1
        }

        mutating func value(depth: Int) throws(SyntaxError) -> JSONValue {
            guard depth < Self.maximumDepth else { throw error("The JSON is nested too deeply") }
            guard let c = current else { throw error("The file ended where a value was expected") }
            switch c {
            case "{": return try object(depth: depth)
            case "[": return try array(depth: depth)
            case "\"": return .string(try string())
            case "t": try literal("true"); return .bool(true)
            case "f": try literal("false"); return .bool(false)
            case "n": try literal("null"); return .null
            case "-", "0"..."9": return .number(try number())
            default: throw error("Unexpected character “\(c)”")
            }
        }

        mutating func literal(_ word: String) throws(SyntaxError) {
            for scalar in word.unicodeScalars {
                guard current == scalar else { throw error("Unexpected character “\(current.map(String.init) ?? "")”") }
                index += 1
            }
        }

        mutating func object(depth: Int) throws(SyntaxError) -> JSONValue {
            index += 1
            var members: [(key: String, value: JSONValue)] = []
            skipWhitespace()
            if current == "}" { index += 1; return .object(members) }
            while true {
                skipWhitespace()
                guard current == "\"" else { throw error("Expected a quoted key") }
                let key = try string()
                skipWhitespace()
                try expect(":")
                skipWhitespace()
                members.append((key, try value(depth: depth + 1)))
                skipWhitespace()
                if current == "," { index += 1; continue }
                try expect("}")
                return .object(members)
            }
        }

        mutating func array(depth: Int) throws(SyntaxError) -> JSONValue {
            index += 1
            var items: [JSONValue] = []
            skipWhitespace()
            if current == "]" { index += 1; return .array(items) }
            while true {
                skipWhitespace()
                items.append(try value(depth: depth + 1))
                skipWhitespace()
                if current == "," { index += 1; continue }
                try expect("]")
                return .array(items)
            }
        }

        mutating func string() throws(SyntaxError) -> String {
            index += 1
            var out = String.UnicodeScalarView()
            while let c = current {
                index += 1
                switch c {
                case "\"": return String(out)
                case "\\":
                    guard let e = current else { throw error("Unterminated escape") }
                    index += 1
                    switch e {
                    case "\"": out.append("\"")
                    case "\\": out.append("\\")
                    case "/": out.append("/")
                    case "b": out.append("\u{08}")
                    case "f": out.append("\u{0C}")
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    case "u":
                        var code = try hex4()
                        // Combine UTF-16 surrogate pairs.
                        if (0xD800...0xDBFF).contains(code), current == "\\", index + 1 < scalars.count, scalars[index + 1] == "u" {
                            index += 2
                            let low = try hex4()
                            if (0xDC00...0xDFFF).contains(low) {
                                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                            }
                        }
                        out.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                    default: throw error("Invalid escape “\\\(e)”")
                    }
                default:
                    guard c.value >= 0x20 else { throw error("Unescaped control character in a string") }
                    out.append(c)
                }
            }
            throw error("Unterminated string")
        }

        mutating func hex4() throws(SyntaxError) -> UInt32 {
            guard index + 4 <= scalars.count else { throw error("Incomplete \\u escape") }
            let digits = String(String.UnicodeScalarView(scalars[index..<index + 4]))
            guard let v = UInt32(digits, radix: 16) else { throw error("Invalid \\u escape") }
            index += 4
            return v
        }

        mutating func number() throws(SyntaxError) -> Double {
            let start = index
            while let c = current, c == "-" || c == "+" || c == "." || c == "e" || c == "E" || ("0"..."9").contains(c) {
                index += 1
            }
            let token = String(String.UnicodeScalarView(scalars[start..<index]))
            guard let v = Double(token), v.isFinite else {
                index = start
                throw error("Invalid number “\(token)”")
            }
            return v
        }
    }
}
