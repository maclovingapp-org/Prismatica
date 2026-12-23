import Foundation
import ColorEngine

/// Text representations of a single color, used by Copy As, swatch labels and
/// exports.
public enum ColorFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case hex, rgb, hsl, hsb, oklab, oklch, displayP3

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .hsb: "HSB"
        case .oklab: "OKLab"
        case .oklch: "OKLCH"
        case .displayP3: "Display P3"
        }
    }
}

public enum ColorFormatter {
    public static func string(_ color: ColorValue, format: ColorFormat) -> String {
        let alphaSuffix = color.alpha < 1 ? String(format: " / %.0f%%", color.alpha * 100) : ""
        switch format {
        case .hex:
            return color.hexWithAlpha
        case .rgb:
            let (r, g, b) = color.srgbMappedRGB.bytes
            return color.alpha < 1
                ? String(format: "rgba(%d, %d, %d, %.2f)", r, g, b, color.alpha)
                : String(format: "rgb(%d, %d, %d)", r, g, b)
        case .hsl:
            let hsl = color.hsl
            return color.alpha < 1
                ? String(format: "hsla(%.0f, %.0f%%, %.0f%%, %.2f)", hsl.h, hsl.s * 100, hsl.l * 100, color.alpha)
                : String(format: "hsl(%.0f, %.0f%%, %.0f%%)", hsl.h, hsl.s * 100, hsl.l * 100)
        case .hsb:
            let hsv = color.hsv
            return String(format: "hsb(%.0f, %.0f%%, %.0f%%", hsv.h, hsv.s * 100, hsv.v * 100) + alphaSuffix + ")"
        case .oklab:
            let lab = color.lab
            return String(format: "oklab(%.2f%% %.4f %.4f", lab.l * 100, lab.a, lab.b) + alphaSuffix + ")"
        case .oklch:
            return oklchCSS(color)
        case .displayP3:
            let p3 = color.displayP3MappedRGB
            return String(format: "color(display-p3 %.4f %.4f %.4f", p3.r, p3.g, p3.b) + alphaSuffix + ")"
        }
    }

    /// CSS `oklch()`; hue is written as `none` for achromatic colors.
    public static func oklchCSS(_ color: ColorValue) -> String {
        let lch = color.oklch
        let alphaSuffix = color.alpha < 1 ? String(format: " / %.0f%%", color.alpha * 100) : ""
        let hue = lch.isAchromatic ? "none" : String(format: "%.2f", lch.h)
        return String(format: "oklch(%.2f%% %.4f %@", lch.l * 100, lch.c, hue) + alphaSuffix + ")"
    }

    /// Short secondary label text for swatches.
    public static func compact(_ color: ColorValue, format: ColorFormat) -> String {
        switch format {
        case .hex: return color.hex.replacingOccurrences(of: "#", with: "")
        case .rgb:
            let (r, g, b) = color.srgbMappedRGB.bytes
            return "\(r) \(g) \(b)"
        case .hsl:
            let h = color.hsl
            return String(format: "%.0f° %.0f%% %.0f%%", h.h, h.s * 100, h.l * 100)
        case .hsb:
            let h = color.hsv
            return String(format: "%.0f° %.0f%% %.0f%%", h.h, h.s * 100, h.v * 100)
        case .oklab:
            let l = color.lab
            return String(format: "%.2f %.3f %.3f", l.l, l.a, l.b)
        case .oklch:
            let l = color.oklch
            return String(format: "%.2f %.3f %.0f°", l.l, l.c, l.h)
        case .displayP3:
            let p = color.displayP3MappedRGB
            return String(format: "%.3f %.3f %.3f", p.r, p.g, p.b)
        }
    }
}

public enum ColorParseError: LocalizedError, Equatable {
    case empty
    case unrecognized(String)
    case outOfRange(String)

    public var errorDescription: String? {
        switch self {
        case .empty: "Enter a color value."
        case .unrecognized(let s): "“\(s)” isn’t a color Prismatica recognizes. Try #RRGGBB, rgb(), hsl(), oklch() or a CSS color name."
        case .outOfRange(let s): "“\(s)” has a component outside its valid range."
        }
    }
}

/// Parses CSS-style color strings: hex, rgb[a](), hsl[a](), hsb()/hsv(),
/// oklab(), oklch(), color(display-p3 …), color(srgb …) and named colors.
public enum ColorParser {
    public static func parse(_ input: String) throws -> ColorValue {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ";,"))
        guard !trimmed.isEmpty else { throw ColorParseError.empty }
        if let hex = ColorValue(hex: trimmed) { return hex }
        let lower = trimmed.lowercased()
        if let open = lower.firstIndex(of: "("), lower.hasSuffix(")") {
            let fn = String(lower[..<open]).trimmingCharacters(in: .whitespaces)
            let body = String(lower[lower.index(after: open)..<lower.index(before: lower.endIndex)])
            return try parseFunction(fn, body: body, original: trimmed)
        }
        let compactName = lower.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        if compactName == "transparent" { return ColorValue.black.with(alpha: 0) }
        if let entry = ColorNaming.entries.first(where: { $0.name.lowercased().replacingOccurrences(of: " ", with: "") == compactName }) {
            return entry.color
        }
        throw ColorParseError.unrecognized(trimmed)
    }

    /// All colors found in free text (hex codes and CSS color functions), in order.
    public static func findColors(in text: String) -> [ColorValue] {
        let pattern = #"(#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})\b)|((?:rgba?|hsla?|hsb|hsv|oklab|oklch|color)\([^)]*\))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            try? parse(ns.substring(with: $0.range))
        }
    }

    private static func parseFunction(_ fn: String, body: String, original: String) throws -> ColorValue {
        // Split on commas, whitespace and the slash that introduces alpha.
        var alphaToken: String?
        var main = body
        if let slash = body.firstIndex(of: "/") {
            alphaToken = String(body[body.index(after: slash)...]).trimmingCharacters(in: .whitespaces)
            main = String(body[..<slash])
        }
        var tokens = main.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\t" }).map(String.init)
        if alphaToken == nil, tokens.count == 4, ["rgba", "hsla", "rgb", "hsl"].contains(fn) {
            alphaToken = tokens.removeLast()
        }
        let alpha = try alphaToken.map { try number($0, percentScale: 1, original: original) } ?? 1

        switch fn {
        case "rgb", "rgba":
            guard tokens.count == 3 else { throw ColorParseError.unrecognized(original) }
            let v = try tokens.map { try number($0, percentScale: 1, plainScale: 1.0 / 255, original: original) }
            return ColorValue(rgb: RGB(r: v[0], g: v[1], b: v[2]), space: .sRGB, alpha: alpha)
        case "hsl", "hsla":
            guard tokens.count == 3 else { throw ColorParseError.unrecognized(original) }
            let h = try angle(tokens[0], original: original)
            let s = try number(tokens[1], percentScale: 1, plainScale: 0.01, original: original)
            let l = try number(tokens[2], percentScale: 1, plainScale: 0.01, original: original)
            return ColorValue(hsl: HSL(h: h, s: s, l: l), alpha: alpha)
        case "hsb", "hsv":
            guard tokens.count == 3 else { throw ColorParseError.unrecognized(original) }
            let h = try angle(tokens[0], original: original)
            let s = try number(tokens[1], percentScale: 1, plainScale: 0.01, original: original)
            let v = try number(tokens[2], percentScale: 1, plainScale: 0.01, original: original)
            return ColorValue(hsv: HSV(h: h, s: s, v: v), alpha: alpha)
        case "oklab":
            guard tokens.count == 3 else { throw ColorParseError.unrecognized(original) }
            let l = try number(tokens[0], percentScale: 1, original: original)
            let a = try number(tokens[1], percentScale: 0.4, original: original)
            let b = try number(tokens[2], percentScale: 0.4, original: original)
            return ColorValue(lab: OKLab(l: l, a: a, b: b), alpha: alpha)
        case "oklch":
            guard tokens.count == 3 else { throw ColorParseError.unrecognized(original) }
            let l = try number(tokens[0], percentScale: 1, original: original)
            let c = try number(tokens[1], percentScale: 0.4, original: original)
            let h = tokens[2] == "none" ? 0 : try angle(tokens[2], original: original)
            return ColorValue(oklch: OKLCH(l: l, c: c, h: h), alpha: alpha)
        case "color":
            guard tokens.count == 4 else { throw ColorParseError.unrecognized(original) }
            let space: RGBSpace
            switch tokens[0] {
            case "display-p3": space = .displayP3
            case "srgb": space = .sRGB
            default: throw ColorParseError.unrecognized(original)
            }
            let v = try tokens[1...].map { try number($0, percentScale: 1, original: original) }
            return ColorValue(rgb: RGB(r: v[0], g: v[1], b: v[2]), space: space, alpha: alpha)
        default:
            throw ColorParseError.unrecognized(original)
        }
    }

    /// Parses a number; `%` values are divided by 100 and multiplied by
    /// `percentScale`, plain values are multiplied by `plainScale`.
    private static func number(_ token: String, percentScale: Double, plainScale: Double = 1, original: String) throws -> Double {
        let t = token.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%") {
            guard let v = Double(t.dropLast()) else { throw ColorParseError.unrecognized(original) }
            return v / 100 * percentScale
        }
        guard let v = Double(t), v.isFinite else { throw ColorParseError.unrecognized(original) }
        return v * plainScale
    }

    private static func angle(_ token: String, original: String) throws -> Double {
        var t = token
        var scale = 1.0
        for (suffix, factor) in [("deg", 1.0), ("grad", 0.9), ("rad", 180 / Double.pi), ("turn", 360.0)] where t.hasSuffix(suffix) {
            t = String(t.dropLast(suffix.count))
            scale = factor
            break
        }
        guard let v = Double(t), v.isFinite else { throw ColorParseError.unrecognized(original) }
        return v * scale
    }
}
