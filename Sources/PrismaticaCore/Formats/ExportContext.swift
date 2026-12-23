import Foundation
import ColorEngine

/// Everything an individual exporter needs, resolved once: output colors in
/// the right space, unique token names and the header text.
struct ExportContext: Sendable {
    struct Entry: Sendable {
        let swatch: Swatch
        /// Single-line display name.
        let name: String
        /// Unprefixed, deduplicated kebab-case token (`primary`, `deep-sea-2`).
        let baseToken: String
        /// `baseToken` with the option's prefix (`color-primary`).
        let token: String
        /// Deduplicated lowerCamelCase Swift identifier.
        let swiftIdentifier: String
        /// Gamut-mapped to sRGB; every format's fallback value.
        let srgb: ColorValue
        /// The value to emit when the format writes the chosen space: mapped to
        /// Display P3 in P3 mode, otherwise equal to `srgb`.
        let output: ColorValue
    }

    let palette: PaletteDocument
    let format: ExportFormat
    let options: ExportOptions
    let entries: [Entry]

    init(palette: PaletteDocument, format: ExportFormat, options: ExportOptions) {
        self.palette = palette
        self.format = format
        self.options = options
        let useP3 = options.colorSpace == .displayP3 && format.supportsDisplayP3
        let bases = ExportNaming.unique(palette.swatches.map(ExportNaming.baseToken), separator: "-")
        let identifiers = ExportNaming.unique(bases.map(ExportNaming.swiftIdentifier), separator: "")
        let prefix = ExportNaming.slug(options.tokenPrefix, fallback: "")
        entries = palette.swatches.indices.map { i in
            let swatch = palette.swatches[i]
            let srgb = swatch.color.mapped(to: .sRGB)
            return Entry(swatch: swatch,
                         name: ExportNaming.singleLine(swatch.displayName),
                         baseToken: bases[i],
                         token: prefix.isEmpty ? bases[i] : "\(prefix)-\(bases[i])",
                         swiftIdentifier: identifiers[i],
                         srgb: srgb,
                         output: useP3 ? swatch.color.mapped(to: .displayP3) : srgb)
        }
    }

    /// True when this export writes Display P3 values.
    var usesDisplayP3: Bool { options.colorSpace == .displayP3 && format.supportsDisplayP3 }

    var paletteName: String { ExportNaming.singleLine(palette.name) }

    /// The explicit color-space statement every text export carries.
    /// - Parameter fallbacks: whether P3 output also carries sRGB fallbacks.
    func spaceStatement(fallbacks: Bool = true) -> String {
        if usesDisplayP3 {
            return fallbacks ? "Values: Display P3 (sRGB fallbacks included)" : "Values: Display P3"
        }
        if options.colorSpace == .displayP3 {
            return "Values: sRGB (this format can’t store Display P3; wide-gamut colors are gamut-mapped to sRGB)"
        }
        return palette.containsWideGamut ? "Values: sRGB (wide-gamut colors are gamut-mapped to sRGB)" : "Values: sRGB"
    }

    /// Header lines: palette name, color count and color space.
    func headerLines(fallbacks: Bool = true) -> [String] {
        let count = entries.count == 1 ? "1 color" : "\(entries.count) colors"
        return ["Prismatica palette: \(paletteName) (\(count))", spaceStatement(fallbacks: fallbacks)]
    }
}

/// Token and identifier naming shared by the code exporters.
enum ExportNaming {
    /// Role token when the swatch has a role, otherwise its slugified name.
    static func baseToken(_ swatch: Swatch) -> String {
        if let role = swatch.role { return role.tokenName }
        return slug(swatch.displayName, fallback: "color")
    }

    /// Lowercase ASCII kebab-case. Diacritics are folded so "Crème" → "creme".
    static func slug(_ text: String, fallback: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        let mapped = folded.unicodeScalars.map { scalar -> Character in
            let isAlnum = (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9")
            return isAlnum ? Character(scalar) : "-"
        }
        let collapsed = String(mapped).split(separator: "-").joined(separator: "-")
        return collapsed.isEmpty ? fallback : collapsed
    }

    /// Appends `-2`, `-3` … (or `2`, `3` … for identifiers) to repeated names,
    /// preserving order. A generated suffix never collides with a later
    /// literal name because every candidate is checked against all used names.
    static func unique(_ names: [String], separator: String) -> [String] {
        var used = Set<String>()
        return names.map { name in
            var candidate = name
            var n = 2
            while used.contains(candidate) {
                candidate = "\(name)\(separator)\(n)"
                n += 1
            }
            used.insert(candidate)
            return candidate
        }
    }

    /// Names that already exist on `Color` / `NSColor` (declaring them again
    /// makes call sites ambiguous) plus Swift keywords.
    static let reservedIdentifiers: Set<String> = [
        "black", "white", "gray", "red", "green", "blue", "orange", "yellow", "pink", "purple", "brown",
        "cyan", "mint", "teal", "indigo", "magenta", "clear", "primary", "secondary", "accentColor",
        "darkGray", "lightGray", "textColor", "labelColor", "linkColor", "controlColor", "separatorColor",
        "init", "self", "super", "default", "class", "struct", "enum", "protocol", "extension", "func",
        "let", "var", "static", "public", "private", "internal", "import", "return", "if", "else", "for",
        "while", "switch", "case", "in", "is", "as", "nil", "true", "false", "operator", "subscript",
        "where", "throw", "throws", "try", "catch", "guard", "defer", "repeat", "do", "break", "continue",
        "fallthrough", "inout", "any", "some", "Type", "Self", "actor", "async", "await",
    ]

    /// lowerCamelCase identifier from a kebab-case token; prefixed with
    /// `color` when it would start with a digit, suffixed with `Color` when
    /// it would shadow an existing member or keyword.
    static func swiftIdentifier(_ token: String) -> String {
        let words = token.split(separator: "-").map(String.init)
        guard let first = words.first else { return "color" }
        var identifier = first + words.dropFirst().map(capitalizedFirst).joined()
        if let c = identifier.first, c.isNumber { identifier = "color" + capitalizedFirst(identifier) }
        if reservedIdentifiers.contains(identifier) { identifier += "Color" }
        return identifier
    }

    static func capitalizedFirst(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }

    /// Collapses newlines and tabs so names are safe on a single line.
    static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// "deep-sea" → "Deep Sea".
    static func humanized(_ token: String) -> String {
        token.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "." || $0 == " " })
            .map { capitalizedFirst(String($0)) }
            .joined(separator: " ")
    }
}

/// Deterministic number and string escaping helpers.
enum ExportText {
    /// Rounds to `decimals` places and trims trailing zeros ("1", "0.149").
    static func number(_ value: Double, decimals: Int = 4) -> String {
        guard value.isFinite else { return "0" }
        var s = String(format: "%.\(decimals)f", value)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s == "-0" ? "0" : s
    }

    /// Fixed four-decimal channel value ("0.1490").
    static func channel(_ value: Double) -> String {
        String(format: "%.4f", min(1, max(0, value)))
    }

    static func xml(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            // Control characters other than tab/newline are not legal XML 1.0.
            case _ where scalar.value < 0x20 && scalar != "\t" && scalar != "\n": out += " "
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func json(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// Single-quoted JavaScript string literal.
    static func javaScript(_ text: String) -> String {
        var out = "'"
        for scalar in text.unicodeScalars {
            switch scalar {
            case "'": out += "\\'"
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "'"
    }

    /// Text safe inside a `/* … */` comment.
    static func cssComment(_ text: String) -> String {
        text.replacingOccurrences(of: "*/", with: "* /")
    }
}
