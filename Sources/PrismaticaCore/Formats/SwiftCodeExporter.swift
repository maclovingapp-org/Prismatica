import Foundation
import ColorEngine

/// A self-contained Swift file with SwiftUI `Color` and AppKit `NSColor`
/// constants.
enum SwiftCodeExporter {
    static func code(_ context: ExportContext) -> String {
        let p3 = context.usesDisplayP3
        var out = context.headerLines(fallbacks: false).map { "// \($0)" }.joined(separator: "\n")
        out += "\n\nimport SwiftUI\nimport AppKit\n\nextension Color {\n"
        for entry in context.entries {
            let c = components(entry, p3: p3)
            out += docComment(entry, context: context)
            out += "    static let \(entry.swiftIdentifier) = Color(\(p3 ? ".displayP3" : ".sRGB"), "
            out += "red: \(c.r), green: \(c.g), blue: \(c.b), opacity: \(c.a))\n"
        }
        out += "}\n\nextension NSColor {\n"
        for entry in context.entries {
            let c = components(entry, p3: p3)
            out += docComment(entry, context: context)
            // Computed rather than stored: NSColor isn't Sendable, so a stored
            // global would not compile under Swift 6 strict concurrency.
            out += "    static var \(entry.swiftIdentifier): NSColor { NSColor(\(p3 ? "displayP3Red" : "srgbRed"): "
            out += "\(c.r), green: \(c.g), blue: \(c.b), alpha: \(c.a)) }\n"
        }
        out += "}\n"
        return out
    }

    private static func components(_ entry: ExportContext.Entry, p3: Bool) -> (r: String, g: String, b: String, a: String) {
        let rgb = p3 ? entry.output.displayP3MappedRGB : entry.srgb.srgbMappedRGB
        let alpha = entry.swatch.color.alpha
        return (ExportText.channel(rgb.r), ExportText.channel(rgb.g), ExportText.channel(rgb.b),
                alpha >= 1 ? "1" : ExportText.channel(alpha))
    }

    private static func docComment(_ entry: ExportContext.Entry, context: ExportContext) -> String {
        guard context.options.includeNames else { return "" }
        var parts = [entry.name, entry.srgb.hexWithAlpha]
        if let role = entry.swatch.role { parts.append("role: \(role.displayName)") }
        return "    /// \(parts.joined(separator: " · "))\n"
    }
}
