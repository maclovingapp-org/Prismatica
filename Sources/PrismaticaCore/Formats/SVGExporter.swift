import CoreGraphics
import Foundation
import ColorEngine

/// A standalone, full-bleed SVG swatch strip.
enum SVGExporter {
    static let fontStack = "-apple-system, BlinkMacSystemFont, &apos;SF Pro Text&apos;, &apos;Helvetica Neue&apos;, Helvetica, Arial, sans-serif"

    static func svg(_ context: ExportContext) -> String {
        let options = context.options
        let width = max(1, options.width), height = max(1, options.height)
        let blocks = SwatchLayout.blocks(count: context.entries.count,
                                         in: CGRect(x: 0, y: 0, width: width, height: height),
                                         orientation: options.orientation, gap: 0)
        var description = context.headerLines()
        if options.includeAccessibility {
            let score = ColorVisionRobustness.evaluate(context.entries.map(\.srgb)).score
            description.append(String(format: "Color-vision robustness: %.0f/100 (simulations are approximations)", score))
        }

        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        out += "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" "
        out += "viewBox=\"0 0 \(width) \(height)\" role=\"img\" aria-labelledby=\"palette-title palette-desc\">\n"
        // The comment holds only fixed text: palette names may contain "--",
        // which is illegal inside XML comments. The name lives in <title>.
        out += "  <!-- Exported by Prismatica. \(context.spaceStatement()) -->\n"
        out += "  <title id=\"palette-title\">\(ExportText.xml(context.palette.name))</title>\n"
        out += "  <desc id=\"palette-desc\">\(ExportText.xml(description.joined(separator: ". ")))</desc>\n"

        for (entry, block) in zip(context.entries, blocks) {
            out += "  <g>\n"
            out += "    <rect x=\"\(n(block.minX))\" y=\"\(n(block.minY))\" width=\"\(n(block.width))\" height=\"\(n(block.height))\" "
            out += "fill=\"\(entry.srgb.hex)\""
            if entry.swatch.color.alpha < 1 { out += " fill-opacity=\"\(ExportText.number(entry.swatch.color.alpha))\"" }
            if context.usesDisplayP3 {
                let p3 = entry.output.displayP3MappedRGB
                out += " style=\"fill: color(display-p3 \(ExportText.channel(p3.r)) \(ExportText.channel(p3.g)) \(ExportText.channel(p3.b)))\""
            }
            out += "/>\n"
            out += labels(entry, block: block, context: context)
            out += "  </g>\n"
        }
        out += "</svg>\n"
        return out
    }

    private static func labels(_ entry: ExportContext.Entry, block: CGRect, context: ExportContext) -> String {
        let options = context.options
        let foreground = Contrast.bestForeground(on: entry.srgb)
        let size = SwatchLayout.labelFontSize(for: block)
        let pad = max(8, size * 0.9)
        let maxChars = max(3, Int((block.width - pad * 2) / (size * 0.56)))

        // Lines are stacked upward from the block's bottom-left corner.
        var lines: [(text: String, size: CGFloat, weight: Int)] = []
        if options.includeAccessibility {
            let report = Contrast.report(foreground, on: entry.srgb)
            lines.append((String(format: "%.1f:1 %@", report.ratio, report.badge), size * 0.75, 400))
        }
        if options.includeValues {
            lines.append((ColorFormatter.string(entry.output, format: options.valueFormat), size * 0.85, 400))
        }
        if options.includeNames {
            lines.append((entry.name, size, 600))
        }
        var out = ""
        var baseline = block.maxY - pad
        for line in lines {
            let text = truncated(line.text, maxChars: Int(CGFloat(maxChars) * size / line.size))
            out += "    <text x=\"\(n(block.minX + pad))\" y=\"\(n(baseline))\" fill=\"\(foreground.hex)\" "
            out += "font-family=\"\(fontStack)\" font-size=\"\(n(line.size))\" font-weight=\"\(line.weight)\">"
            out += ExportText.xml(text) + "</text>\n"
            baseline -= line.size * 1.35
        }
        return out
    }

    private static func truncated(_ text: String, maxChars: Int) -> String {
        text.count <= maxChars ? text : String(text.prefix(max(1, maxChars - 1))) + "…"
    }

    private static func n(_ value: CGFloat) -> String { ExportText.number(Double(value), decimals: 2) }
}
