import Foundation
import ColorEngine

public enum ImportError: LocalizedError, Equatable {
    case empty
    case noColorsFound
    case invalidJSON(String)
    case invalidGPL(line: Int, reason: String)
    case invalidASE(String)
    case unsupportedASEColorModel(String)
    case invalidLink(String)
    case unsupportedFileType(String)
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .empty: "There’s nothing to import."
        case .noColorsFound: "No colors were found."
        case .invalidJSON(let detail): "The JSON couldn’t be read: \(detail)"
        case let .invalidGPL(line, reason): "Line \(line) of the GIMP palette \(reason)"
        case .invalidASE(let detail): "The Adobe Swatch Exchange file is damaged. \(detail)"
        case .unsupportedASEColorModel(let model): "The swatch file uses the “\(model)” color model, which Prismatica can’t read."
        case .invalidLink(let detail): "The palette link isn’t valid: \(detail)"
        case .unsupportedFileType(let type): "Prismatica can’t import \(type) files."
        case .unreadable(let detail): "The file couldn’t be read. \(detail)"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .empty, .noColorsFound:
            "Paste or drop hex codes (#264653), CSS colors, a Coolors link, or a GPL, ASE, CSS or JSON palette file."
        case .invalidJSON: "Check the file in a JSON validator, or export it again from the original app."
        case .invalidGPL: "Each color line needs three numbers from 0 to 255 followed by an optional name, like “38 70 83 Deep Sea”."
        case .invalidASE: "Export the swatches again from the original app."
        case .unsupportedASEColorModel: "Convert the swatches to RGB, CMYK, LAB or Gray in the original app and export again."
        case .invalidLink: "Copy the link again; it should look like prismatica://palette/264653-2a9d8f."
        case .unsupportedFileType: "Supported files are .ase, .gpl, .css, .json and .txt."
        case .unreadable: "Save the file as UTF-8 text and try again."
        }
    }
}

public enum PaletteImporter {
    public static let maximumColorsPerPalette = GenerationRequest.maximumSize
    public static let defaultName = "Imported Palette"

    /// Detects the format from the filename extension and content sniffing
    /// ("ASEF" magic, "GIMP Palette" header, JSON, CSS custom properties,
    /// links, plain lists).
    /// Palette files are a few KB. Anything much larger is something else, dropped by mistake.
    public static let maximumFileSize = 20_000_000

    public static func importPalettes(contentsOf url: URL) throws -> [PaletteDocument] {
        // A link dragged from a browser can hold the colors itself. The app never fetches what it points to.
        guard url.isFileURL else { return try importText(url.absoluteString) }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumFileSize {
            throw ImportError.unreadable("It’s too large to be a palette.")
        }
        return try importPalettes(from: Data(contentsOf: url), filename: url.lastPathComponent)
    }

    public static func importPalettes(from data: Data, filename: String?) throws -> [PaletteDocument] {
        guard !data.isEmpty else { throw ImportError.empty }
        let ext = filename.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
        let baseName = filename.map { ($0 as NSString).deletingPathExtension }
            .map { ($0 as NSString).lastPathComponent }
            .flatMap { $0.isEmpty ? nil : $0 }

        if data.starts(with: ASEFormat.signature) {
            return try importASE(data, fallbackName: baseName)
        }
        if ext == "ase" { throw ImportError.invalidASE("It doesn’t start with the “ASEF” signature.") }
        if unsupportedExtensions.contains(ext) { throw ImportError.unsupportedFileType(ext.uppercased()) }

        let text = try decodeText(data)
        return try importText(text, suggestedName: baseName, hint: TextFormat(fileExtension: ext))
    }

    public static func importText(_ text: String, suggestedName: String? = nil) throws -> [PaletteDocument] {
        try importText(text, suggestedName: suggestedName, hint: nil)
    }

    // MARK: - Dispatch

    static let unsupportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "tif", "tiff", "webp", "pdf", "aco", "act", "acb", "zip", "sketch", "fig",
    ]

    enum TextFormat {
        case gpl, json, css

        init?(fileExtension: String) {
            switch fileExtension {
            case "gpl": self = .gpl
            case "json", "tokens": self = .json
            case "css", "scss", "less": self = .css
            default: return nil
            }
        }
    }

    static func importText(_ text: String, suggestedName: String?, hint: TextFormat?) throws -> [PaletteDocument] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard !trimmed.isEmpty else { throw ImportError.empty }

        if hint == .gpl || trimmed.hasPrefix(GPLFormat.signature) {
            let parsed = try GPLFormat.parse(trimmed)
            return try palettes(name: parsed.name ?? suggestedName, swatches: parsed.swatches, format: "GPL")
        }
        if hint == .json || trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            let parsed = try JSONPaletteReader.read(trimmed)
            return try palettes(name: parsed.name ?? suggestedName, swatches: parsed.swatches, format: parsed.format)
        }
        if let link = try LinkReader.read(trimmed) {
            return try palettes(name: link.name ?? suggestedName, swatches: link.swatches, format: link.format)
        }
        let headerName = TextListReader.headerName(in: trimmed)
        let css = CSSVariableReader.read(trimmed)
        if !css.isEmpty {
            return try palettes(name: headerName ?? suggestedName, swatches: css, format: "CSS")
        }
        let listed = TextListReader.read(trimmed)
        return try palettes(name: headerName ?? suggestedName, swatches: listed, format: hint == .css ? "CSS" : "Text")
    }

    /// One palette per ASE group (named after the group); ungrouped colors
    /// take the file name.
    static func importASE(_ data: Data, fallbackName: String?) throws -> [PaletteDocument] {
        let groups = try ASEFormat.parse(data).filter { !$0.swatches.isEmpty }
        guard !groups.isEmpty else { throw ImportError.noColorsFound }
        return try groups.flatMap { group in
            try palettes(name: group.name ?? fallbackName, swatches: group.swatches, format: "ASE")
        }
    }

    /// Wraps swatches in palettes, splitting into chunks of at most
    /// `maximumColorsPerPalette` named "Name (1 of 3)".
    static func palettes(name: String?, swatches: [Swatch], format: String) throws(ImportError) -> [PaletteDocument] {
        guard !swatches.isEmpty else { throw .noColorsFound }
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let baseName = trimmedName.isEmpty ? defaultName : trimmedName
        let size = maximumColorsPerPalette
        let chunkCount = (swatches.count + size - 1) / size
        return (0..<chunkCount).map { i in
            let chunk = Array(swatches[(i * size)..<min(swatches.count, (i + 1) * size)])
            let chunkName = chunkCount == 1 ? baseName : "\(baseName) (\(i + 1) of \(chunkCount))"
            return PaletteDocument(name: chunkName, swatches: chunk, source: .imported(format: format))
        }
    }

    static func decodeText(_ data: Data) throws(ImportError) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard let text = String(data: data, encoding: .utf16) else { throw .unreadable("Its UTF-16 text is damaged.") }
            return text
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        // NUL bytes mean binary data, not a legacy 8-bit text encoding.
        guard !data.contains(0) else { throw .unreadable("It doesn’t contain text Prismatica understands.") }
        guard let latin1 = String(data: data, encoding: .isoLatin1) else { throw .unreadable("Its text encoding isn’t supported.") }
        return latin1
    }

    // MARK: - Shared helpers

    /// Whether a string plausibly holds a color value. Guards against
    /// `ColorParser` accepting bare 3/4-digit hex such as "100" or "cafe"
    /// from unrelated values like `--z-index: 100`.
    static func looksLikeColor(_ value: String) -> Bool {
        let v = value.trimmingCharacters(in: .whitespaces)
        if v.hasPrefix("#") || v.contains("(") { return true }
        return (v.count == 6 || v.count == 8) && v.allSatisfy(\.isHexDigit)
    }

    static func parseColor(_ value: String) -> ColorValue? {
        guard looksLikeColor(value) else { return nil }
        return try? ColorParser.parse(value)
    }
}

// MARK: - Links

/// `prismatica://palette/…` and Coolors-style dash-separated hex.
enum LinkReader {
    struct Result {
        var name: String?
        var swatches: [Swatch]
        var format: String
    }

    static let dashedHex = #"(?<![0-9A-Fa-f])([0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?(?:-[0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?)+)(?![0-9A-Fa-f])"#

    static func read(_ text: String) throws(ImportError) -> Result? {
        if text.lowercased().hasPrefix("\(PaletteShareLink.scheme)://") {
            return try prismatica(text)
        }
        // Only treat single-token input as a link, so prose that happens to
        // contain a dashed hex run still goes through the list reader.
        guard !text.contains(where: \.isWhitespace),
              let regex = try? NSRegularExpression(pattern: dashedHex),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let colors = text[range].split(separator: "-").compactMap { ColorValue(hex: String($0)) }
        let format: String
        if text.lowercased().contains("coolors.co") { format = "Coolors" } else if text.contains("://") { format = "Link" } else { format = "Text" }
        return Result(name: nil, swatches: colors.map { Swatch(color: $0) }, format: format)
    }

    private static func prismatica(_ text: String) throws(ImportError) -> Result {
        guard let components = URLComponents(string: text) else { throw .invalidLink("It couldn’t be parsed as a URL.") }
        guard components.host?.lowercased() == PaletteShareLink.host else {
            throw .invalidLink("Expected prismatica://\(PaletteShareLink.host)/…")
        }
        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !path.isEmpty else { throw .invalidLink("It doesn’t contain any colors.") }
        var colors: [ColorValue] = []
        for part in path.split(separator: "-") {
            guard part.count == 6 || part.count == 8, let color = ColorValue(hex: String(part)) else {
                throw .invalidLink("“\(part)” isn’t a 6- or 8-digit hex color.")
            }
            colors.append(color)
        }
        let name = components.queryItems?.first { $0.name == "name" }?.value
        return Result(name: name, swatches: colors.map { Swatch(color: $0) }, format: "Prismatica Link")
    }
}

// MARK: - CSS

/// CSS custom properties (`--name: value;`), in document order.
enum CSSVariableReader {
    static let declaration = #"--([A-Za-z0-9_-]+)\s*:\s*([^;{}\n]+?)\s*(?:;|(?=\})|$)(?:[ \t]*/\*\s*(.*?)\s*\*/)?"#

    static func read(_ text: String) -> [Swatch] {
        guard let regex = try? NSRegularExpression(pattern: declaration, options: [.anchorsMatchLines]) else { return [] }
        var order: [String] = []
        var found: [String: (color: ColorValue, comment: String?)] = [:]
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let nameRange = Range(match.range(at: 1), in: text),
                  let valueRange = Range(match.range(at: 2), in: text),
                  let color = PaletteImporter.parseColor(String(text[valueRange])) else { continue }
            let name = String(text[nameRange])
            let comment = Range(match.range(at: 3), in: text).map { String(text[$0]) }.flatMap { $0.isEmpty ? nil : $0 }
            if let existing = found[name] {
                // A redeclaration (typically inside `@supports`) is a progressive
                // enhancement: adopt it only when it carries wide-gamut
                // information; otherwise the exact hex fallback wins.
                let adopt = !color.isInGamut(.sRGB, epsilon: 1e-3)
                found[name] = (adopt ? color : existing.color, existing.comment ?? comment)
            } else {
                order.append(name)
                found[name] = (color, comment)
            }
        }
        let stripped = stripCommonPrefix(order)
        return zip(order, stripped).compactMap { original, short in
            guard let entry = found[original] else { return nil }
            let role = SemanticRole.allCases.first { $0.tokenName == short }
            return Swatch(color: entry.color, customName: entry.comment ?? ExportNaming.humanized(short), role: role)
        }
    }

    /// Drops a shared first segment such as `color-` when every name has one.
    static func stripCommonPrefix(_ names: [String]) -> [String] {
        let firstSegments = Set(names.map { $0.split(separator: "-", maxSplits: 1).first.map(String.init) ?? $0 })
        guard firstSegments.count == 1, let prefix = firstSegments.first,
              names.allSatisfy({ $0.count > prefix.count + 1 && $0.hasPrefix(prefix + "-") }) else { return names }
        return names.map { String($0.dropFirst(prefix.count + 1)) }
    }
}

// MARK: - Plain text

/// Lines or free text containing colors, with simple name capture:
/// `Deep Sea: #12344A`, `#12344A Deep Sea` and `Deep Sea #12344A`.
enum TextListReader {
    static func read(_ text: String) -> [Swatch] {
        var swatches: [Swatch] = []
        var inBlockComment = false
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if inBlockComment {
                if line.contains("*/") { inBlockComment = false }
                continue
            }
            if line.hasPrefix("/*") {
                inBlockComment = !line.contains("*/")
                continue
            }
            if line.isEmpty || isComment(line) { continue }
            line = stripBullet(line)
            swatches += parseLine(line)
        }
        return swatches
    }

    /// The palette name from a Prismatica export header, if present.
    static func headerName(in text: String) -> String? {
        let pattern = #"Prismatica palette: (.+?) \(\d+ colors?\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func isComment(_ line: String) -> Bool {
        line.hasPrefix("//") || line.hasPrefix(";") || line == "#" || line.hasPrefix("# ") || line.hasPrefix("#\t")
    }

    static func stripBullet(_ line: String) -> String {
        for bullet in ["- ", "* ", "• ", "– "] where line.hasPrefix(bullet) {
            return String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    static func parseLine(_ line: String) -> [Swatch] {
        let colors = ColorParser.findColors(in: line)
        if colors.count > 1 { return colors.map { Swatch(color: $0) } }
        if colors.count == 1 {
            let name = nameAndColor(in: line)
            return [Swatch(color: name?.color ?? colors[0], customName: name?.name)]
        }
        // Bare hex without '#', one per line or with a name.
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        for (i, token) in tokens.enumerated() {
            let cleaned = token.trimmingCharacters(in: CharacterSet(charactersIn: ",;:"))
            guard (cleaned.count == 6 || cleaned.count == 8), cleaned.allSatisfy(\.isHexDigit),
                  let color = ColorValue(hex: cleaned) else { continue }
            var rest = tokens
            rest.remove(at: i)
            return [Swatch(color: color, customName: cleanName(rest.joined(separator: " ")))]
        }
        return []
    }

    /// Splits a single-color line into a name and a color, or nil when the
    /// line isn't in one of the simple shapes.
    static func nameAndColor(in line: String) -> (name: String, color: ColorValue)? {
        var candidates: [(name: String, value: String)] = []
        // "Name: value" (the last colon, so names may contain colons).
        if let colon = line.range(of: ":", options: .backwards) {
            candidates.append((String(line[..<colon.lowerBound]), String(line[colon.upperBound...])))
        }
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens.count > 1 {
            // "#hex Name" and "Name #hex".
            candidates.append((tokens.dropFirst().joined(separator: " "), tokens[0]))
            candidates.append((tokens.dropLast().joined(separator: " "), tokens[tokens.count - 1]))
        }
        // "rgb(…) Name" and "Name rgb(…)".
        if let close = line.firstIndex(of: ")") {
            candidates.append((String(line[line.index(after: close)...]), String(line[...close])))
        }
        if let open = line.range(of: #"[a-z0-9-]+\("#, options: [.regularExpression, .backwards]), line.hasSuffix(")") {
            candidates.append((String(line[..<open.lowerBound]), String(line[open.lowerBound...])))
        }
        for candidate in candidates {
            guard let color = try? ColorParser.parse(candidate.value), candidate.value.contains(where: { $0 == "#" || $0 == "(" }),
                  let name = cleanName(candidate.name) else { continue }
            return (name, color)
        }
        return nil
    }

    /// Trims separators and quotes; rejects strings that aren't name-like.
    static func cleanName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t:=,;-–—\"'`|"))
        guard !name.isEmpty, name.count <= 60, name.contains(where: \.isLetter),
              ColorParser.findColors(in: name).isEmpty else { return nil }
        return name
    }
}

// MARK: - JSON

/// Prismatica's own JSON plus generic shapes: arrays of color strings,
/// name → color objects and W3C design tokens nested to any depth.
enum JSONPaletteReader {
    struct Result {
        var name: String?
        var swatches: [Swatch]
        var format: String
    }

    static func read(_ text: String) throws(ImportError) -> Result {
        let root: JSONValue
        do {
            root = try JSONValue.parse(text)
        } catch {
            throw .invalidJSON(error.message)
        }
        if root["generator"]?.stringValue == JSONTokenExporter.generator, let colors = root["colors"]?.arrayValue {
            return try prismatica(root, colors: colors)
        }
        return generic(root)
    }

    private static func prismatica(_ root: JSONValue, colors: [JSONValue]) throws(ImportError) -> Result {
        let isP3 = root["colorSpace"]?.stringValue == "display-p3"
        var swatches: [Swatch] = []
        for (i, entry) in colors.enumerated() {
            let alpha = entry["alpha"]?.numberValue ?? 1
            var color: ColorValue?
            // Wide-gamut colors come back from their P3 channels; sRGB colors
            // from the hex, which is exact at 8 bits.
            if isP3, entry["gamut"]?.stringValue != "srgb",
               let p3 = entry["displayP3"]?.arrayValue?.compactMap(\.numberValue), p3.count == 3 {
                color = ColorValue(rgb: RGB(r: p3[0], g: p3[1], b: p3[2]), space: .displayP3, alpha: alpha)
            } else if let hex = entry["hex"]?.stringValue, let parsed = ColorValue(hex: hex) {
                color = parsed.alpha < 1 ? parsed : parsed.with(alpha: alpha)
            } else if let value = entry["$value"]?.stringValue {
                color = try? ColorParser.parse(value)
            }
            guard let color else { throw .invalidJSON("Color \(i + 1) has no valid “hex” value.") }
            let role = entry["role"]?.stringValue.flatMap(SemanticRole.init(rawValue:))
            let name = entry["name"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            swatches.append(Swatch(color: color, customName: name, role: role))
        }
        return Result(name: root["name"]?.stringValue, swatches: swatches, format: "JSON")
    }

    // MARK: Generic

    private struct Found {
        /// Object keys and array positions leading to the value.
        var path: [PathComponent]
        var explicitName: String?
        var value: JSONValue
        var isToken: Bool
    }

    private enum PathComponent: Equatable {
        case key(String)
        case index(Int)
    }

    private static let ignoredKeys: Set<String> = ["name", "title", "description", "type", "id", "generator", "version", "colorspace"]
    private static let valueKeys = ["$value", "value", "hex", "color"]

    private static func generic(_ root: JSONValue) -> Result {
        var found: [Found] = []
        walk(root, path: [], into: &found)
        let byPath = Dictionary(found.map { (dotted($0.path), $0.value) }, uniquingKeysWith: { first, _ in first })
        let names = names(for: found)
        let swatches: [Swatch] = zip(found, names).compactMap { item, name in
            guard let color = resolve(item.value, lookup: byPath, depth: 0) else { return nil }
            return Swatch(color: color, customName: item.explicitName ?? name)
        }
        let paletteName = root["name"]?.stringValue ?? root["title"]?.stringValue
        return Result(name: paletteName, swatches: swatches, format: found.contains(where: \.isToken) ? "Design Tokens" : "JSON")
    }

    private static func walk(_ value: JSONValue, path: [PathComponent], into found: inout [Found]) {
        switch value {
        case .object(let members):
            if let key = valueKeys.first(where: { value[$0].map(isColorCandidate) ?? false }), let tokenValue = value[key] {
                found.append(Found(path: path, explicitName: value["name"]?.stringValue, value: tokenValue,
                                   isToken: key == "$value" || key == "value"))
                return
            }
            for member in members where !member.key.hasPrefix("$") && !ignoredKeys.contains(member.key.lowercased()) {
                walk(member.value, path: path + [.key(member.key)], into: &found)
            }
        case .array(let items):
            for (i, item) in items.enumerated() { walk(item, path: path + [.index(i)], into: &found) }
        case .string(let s):
            if isColorCandidate(.string(s)) { found.append(Found(path: path, explicitName: nil, value: value, isToken: false)) }
        default:
            break
        }
    }

    private static func isColorCandidate(_ value: JSONValue) -> Bool {
        switch value {
        case .string(let s): PaletteImporter.looksLikeColor(s) || alias(s) != nil
        case .object: value["hex"]?.stringValue != nil || value["components"]?.arrayValue != nil
        default: false
        }
    }

    /// `{color.base.blue}` → "color.base.blue".
    private static func alias(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("{"), t.hasSuffix("}"), t.count > 2 else { return nil }
        return String(t.dropFirst().dropLast())
    }

    private static func resolve(_ value: JSONValue, lookup: [String: JSONValue], depth: Int) -> ColorValue? {
        switch value {
        case .string(let s):
            if let target = alias(s) {
                guard depth < 8, let next = lookup[target] else { return nil }
                return resolve(next, lookup: lookup, depth: depth + 1)
            }
            return PaletteImporter.parseColor(s)
        case .object:
            let alpha = value["alpha"]?.numberValue ?? 1
            if let hex = value["hex"]?.stringValue, let color = ColorValue(hex: hex) {
                return color.alpha < 1 ? color : color.with(alpha: alpha)
            }
            // DTCG 2025 structured colors.
            guard let c = value["components"]?.arrayValue?.compactMap(\.numberValue), c.count == 3 else { return nil }
            switch value["colorSpace"]?.stringValue {
            case "srgb": return ColorValue(rgb: RGB(r: c[0], g: c[1], b: c[2]), space: .sRGB, alpha: alpha)
            case "display-p3": return ColorValue(rgb: RGB(r: c[0], g: c[1], b: c[2]), space: .displayP3, alpha: alpha)
            case "oklch": return ColorValue(oklch: OKLCH(l: c[0], c: c[1], h: c[2]), alpha: alpha)
            default: return nil
            }
        default:
            return nil
        }
    }

    private static func dotted(_ path: [PathComponent]) -> String {
        path.map { component -> String in
            switch component {
            case .key(let k): k
            case .index(let i): String(i)
            }
        }.joined(separator: ".")
    }

    /// Names from key paths with the prefix shared by every token removed
    /// ("color.blue.500" + "color.red.500" → "Blue 500", "Red 500"). Values
    /// that sit directly in an array are unnamed.
    private static func names(for found: [Found]) -> [String?] {
        let keyPaths: [[String]?] = found.map { item in
            if case .index = item.path.last { return nil }
            return item.path.compactMap { if case .key(let k) = $0 { k } else { nil } }
        }
        let named = keyPaths.compactMap { $0 }
        var common = 0
        if let first = named.first, named.count > 1 {
            let shortest = named.map(\.count).min() ?? 0
            while common < shortest - 1, named.allSatisfy({ $0[common] == first[common] }) { common += 1 }
        }
        return keyPaths.map { path in
            guard let path, !path.isEmpty else { return nil }
            let words = path.dropFirst(min(common, path.count - 1)).map(ExportNaming.humanized)
            return words.joined(separator: " ")
        }
    }
}
