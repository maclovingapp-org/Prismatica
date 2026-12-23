import Foundation
import ColorEngine

/// CSS custom properties, utility classes, OKLCH and Tailwind output.
enum CSSExporter {
    static let p3SupportsQuery = "@supports (color: color(display-p3 1 1 1))"
    static let oklchSupportsQuery = "@supports (color: oklch(0% 0 0))"

    static func variables(_ context: ExportContext) -> String {
        var out = header(context)
        out += rootBlock(context, indent: "") { $0.srgb.hexWithAlpha }
        if context.usesDisplayP3 {
            out += "\n\(p3SupportsQuery) {\n"
            out += rootBlock(context, indent: "  ", names: false) { ColorFormatter.string($0.output, format: .displayP3) }
            out += "}\n"
        }
        return out
    }

    static func classes(_ context: ExportContext) -> String {
        var out = header(context)
        out += classRules(context, indent: "") { $0.srgb.hexWithAlpha }
        if context.usesDisplayP3 {
            out += "\n\(p3SupportsQuery) {\n"
            out += classRules(context, indent: "  ") { ColorFormatter.string($0.output, format: .displayP3) }
            out += "}\n"
        }
        return out
    }

    static func oklch(_ context: ExportContext) -> String {
        var lines = context.headerLines()
        lines[1] += context.usesDisplayP3 ? "; OKLCH values keep the Display P3 color" : "; OKLCH values match the sRGB fallbacks"
        var out = "/* " + lines.map(ExportText.cssComment).joined(separator: "\n   ") + " */\n"
        out += rootBlock(context, indent: "") { $0.srgb.hexWithAlpha }
        out += "\n\(oklchSupportsQuery) {\n"
        out += rootBlock(context, indent: "  ", names: false) { ColorFormatter.oklchCSS($0.output) }
        out += "}\n"
        return out
    }

    /// Tailwind v3 config plus a commented v4 `@theme` alternative.
    ///
    /// Tailwind derives utilities from the key (`bg-primary`), and v4 requires
    /// the `--color-` namespace, so the default `color` prefix is not repeated
    /// in keys; any other prefix becomes part of the key (`brand-primary`).
    static func tailwind(_ context: ExportContext) -> String {
        let prefix = ExportNaming.slug(context.options.tokenPrefix, fallback: "")
        let key: (ExportContext.Entry) -> String = { entry in
            prefix.isEmpty || prefix == "color" ? entry.baseToken : "\(prefix)-\(entry.baseToken)"
        }
        var out = "// \(context.headerLines()[0])\n"
        out += "// Config values: sRGB hex"
        out += context.palette.containsWideGamut ? " (wide-gamut colors are gamut-mapped to sRGB)\n" : "\n"
        out += context.usesDisplayP3
            ? "// @theme values: OKLCH (Display P3)\n"
            : "// @theme values: OKLCH (sRGB)\n"
        out += "module.exports = {\n  theme: {\n    extend: {\n      colors: {\n"
        for entry in context.entries {
            out += "        \(ExportText.javaScript(key(entry))): \(ExportText.javaScript(entry.srgb.hexWithAlpha)),"
            out += context.options.includeNames ? " // \(entry.name)\n" : "\n"
        }
        out += "      },\n    },\n  },\n};\n\n"
        out += "/* Tailwind CSS v4 alternative (add to your main CSS file):\n@theme {\n"
        for entry in context.entries {
            out += "  --color-\(key(entry)): \(ColorFormatter.oklchCSS(entry.output));\n"
        }
        out += "}\n*/\n"
        return out
    }

    // MARK: - Pieces

    private static func header(_ context: ExportContext) -> String {
        "/* " + context.headerLines().map(ExportText.cssComment).joined(separator: "\n   ") + " */\n"
    }

    /// A `:root` block. The display name is added as a comment when it adds
    /// information beyond the token (a role token, or a custom name whose slug
    /// loses punctuation); the importer reads it back as the swatch name.
    private static func rootBlock(_ context: ExportContext, indent: String, names: Bool = true,
                                  value: (ExportContext.Entry) -> String) -> String {
        var out = "\(indent):root {\n"
        for entry in context.entries {
            out += "\(indent)  --\(entry.token): \(value(entry));"
            if names, context.options.includeNames, ExportNaming.humanized(entry.baseToken) != entry.name {
                out += " /* \(ExportText.cssComment(entry.name)) */"
            }
            out += "\n"
        }
        return out + "\(indent)}\n"
    }

    private static func classRules(_ context: ExportContext, indent: String,
                                   value: (ExportContext.Entry) -> String) -> String {
        var out = ""
        for entry in context.entries {
            let v = value(entry)
            out += "\(indent).bg-\(entry.baseToken) { background-color: \(v); }\n"
            out += "\(indent).text-\(entry.baseToken) { color: \(v); }\n"
            out += "\(indent).border-\(entry.baseToken) { border-color: \(v); }\n"
        }
        return out
    }
}
