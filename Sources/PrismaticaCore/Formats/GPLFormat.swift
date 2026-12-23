import Foundation
import ColorEngine

/// GIMP palette (`.gpl`): a text header followed by `R G B<TAB>Name` lines.
enum GPLFormat {
    static let signature = "GIMP Palette"

    static func write(_ context: ExportContext) -> String {
        var lines = [signature, "Name: \(context.paletteName)", "Columns: \(max(1, context.entries.count))"]
        lines += context.headerLines(fallbacks: false).map { "# \($0)" }
        lines.append("#")
        for entry in context.entries {
            let (r, g, b) = entry.srgb.srgbMappedRGB.bytes
            let label = context.options.includeNames ? entry.name : entry.srgb.hex
            lines.append(String(format: "%3d %3d %3d", r, g, b) + "\t" + label)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    struct Parsed {
        var name: String?
        var swatches: [Swatch]
    }

    /// Parses a GIMP palette. Supports the GIMP 2.10 `Channels: RGBA` header,
    /// in which case each color line carries a fourth (alpha) number.
    static func parse(_ text: String) throws(ImportError) -> Parsed {
        let lines = text.components(separatedBy: .newlines)
        guard let headerIndex = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
              lines[headerIndex].trimmingCharacters(in: .whitespaces).hasPrefix(signature) else {
            throw .invalidGPL(line: 1, reason: "doesn’t start with “GIMP Palette”.")
        }
        var parsed = Parsed(name: nil, swatches: [])
        var channels = 3
        for (offset, raw) in lines.enumerated().dropFirst(headerIndex + 1) {
            let lineNumber = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let value = headerValue(line, key: "Name") {
                parsed.name = value.isEmpty ? nil : value
                continue
            }
            if headerValue(line, key: "Columns") != nil { continue }
            if let value = headerValue(line, key: "Channels") {
                channels = value.uppercased() == "RGBA" ? 4 : 3
                continue
            }
            parsed.swatches.append(try swatch(line, lineNumber: lineNumber, channels: channels))
        }
        return parsed
    }

    private static func headerValue(_ line: String, key: String) -> String? {
        guard line.lowercased().hasPrefix(key.lowercased() + ":") else { return nil }
        return String(line.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
    }

    private static func swatch(_ line: String, lineNumber: Int, channels: Int) throws(ImportError) -> Swatch {
        let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        var numbers: [Int] = []
        for token in tokens.prefix(channels) {
            guard let v = Int(token) else { break }
            numbers.append(v)
        }
        guard numbers.count == channels else {
            let expected = channels == 4 ? "R G B A" : "R G B"
            let count = numbers.count == 1 ? "1 number" : "\(numbers.count) numbers"
            throw .invalidGPL(line: lineNumber, reason: "has \(count); expected \(expected).")
        }
        if let bad = numbers.first(where: { !(0...255).contains($0) }) {
            throw .invalidGPL(line: lineNumber, reason: "has the value \(bad); values must be between 0 and 255.")
        }
        let name = tokens.dropFirst(channels).joined(separator: " ")
        let alpha = channels == 4 ? Double(numbers[3]) / 255 : 1
        let color = ColorValue(r8: numbers[0], g8: numbers[1], b8: numbers[2], alpha: alpha)
        // GIMP writes "Untitled" for unnamed colors; hex labels carry no name either.
        let isPlaceholder = name.isEmpty || name == "Untitled" || (name.hasPrefix("#") && ColorValue(hex: name) != nil)
        return Swatch(color: color, customName: isPlaceholder ? nil : name)
    }
}
