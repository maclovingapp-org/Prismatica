import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ColorEngine

/// Renders a palette sheet (title, swatch blocks, optional accessibility
/// summary, footer) as PNG or single-page PDF using only CoreGraphics and
/// CoreText, so it is safe to call from any thread.
public enum PaletteSheetRenderer {
    public static let sizeRange = 16...8192
    public static let scaleRange = 1...4

    public static func png(_ palette: PaletteDocument, options: ExportOptions) throws -> Data {
        try validate(options)
        let scale = min(scaleRange.upperBound, max(scaleRange.lowerBound, options.imageScale))
        let space = try colorSpace(options.colorSpace)
        guard let context = CGContext(data: nil, width: options.width * scale, height: options.height * scale,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ExportError.renderingFailed("Couldn’t create a \(options.width * scale) × \(options.height * scale) bitmap.")
        }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        SheetDrawing(context: context, space: space, palette: palette, options: options).draw()
        guard let image = context.makeImage() else { throw ExportError.renderingFailed("Couldn’t create the image.") }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw ExportError.renderingFailed("PNG encoding isn’t available.")
        }
        // ImageIO embeds the image's ICC profile (sRGB or Display P3).
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 72 * scale,
            kCGImagePropertyDPIHeight: 72 * scale,
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExportError.renderingFailed("PNG encoding failed.") }
        return data as Data
    }

    public static func pdf(_ palette: PaletteDocument, options: ExportOptions) throws -> Data {
        try validate(options)
        let space = try colorSpace(options.colorSpace)
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: options.width, height: options.height)
        let info: [CFString: Any] = [kCGPDFContextTitle: palette.name, kCGPDFContextCreator: "Prismatica"]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else {
            throw ExportError.renderingFailed("Couldn’t create a PDF context.")
        }
        context.beginPDFPage(nil)
        context.setFillColorSpace(space)
        context.setStrokeColorSpace(space)
        SheetDrawing(context: context, space: space, palette: palette, options: options).draw()
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    static func validate(_ options: ExportOptions) throws {
        guard sizeRange.contains(options.width), sizeRange.contains(options.height) else {
            throw ExportError.invalidSize(width: options.width, height: options.height)
        }
    }

    static func colorSpace(_ space: RGBSpace) throws -> CGColorSpace {
        let name = space == .displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB
        guard let colorSpace = CGColorSpace(name: name) else {
            throw ExportError.renderingFailed("The \(space.displayName) color space isn’t available.")
        }
        return colorSpace
    }
}

/// One sheet's drawing pass. Layout is computed in top-left coordinates and
/// converted to CoreGraphics' bottom-left origin when drawing.
private struct SheetDrawing {
    let context: CGContext
    let space: CGColorSpace
    let palette: PaletteDocument
    let options: ExportOptions

    var size: CGSize { CGSize(width: options.width, height: options.height) }
    static let background = ColorValue(r8: 0xFC, g8: 0xFC, b8: 0xFD)
    static let ink = ColorValue(r8: 0x1D, g8: 0x1D, b8: 0x1F)
    static let secondaryInk = ColorValue(r8: 0x6E, g8: 0x6E, b8: 0x73)
    static let hairline = ColorValue(r8: 0xD8, g8: 0xD8, b8: 0xDC)

    /// Colors as the sheet shows them: gamut-mapped into the output space.
    var shownColors: [ColorValue] { palette.colors.map { $0.mapped(to: options.colorSpace) } }

    func draw() {
        context.textMatrix = .identity
        let minSide = min(size.width, size.height)
        let margin = max(16, minSide * 0.06)
        let width = size.width - margin * 2

        fill(CGRect(origin: .zero, size: size), color: Self.background)

        // Title.
        let titleSize = clamp(minSide * 0.05, 14, 44)
        drawText(palette.name, font: font(titleSize, bold: true), color: Self.ink,
                 x: margin, baseline: margin + titleSize * 0.9, maxWidth: width)
        let swatchTop = margin + titleSize * 1.7

        // Footer.
        let footerSize = clamp(minSide * 0.018, 8, 14)
        let footerBaseline = size.height - margin * 0.6
        let count = palette.swatches.count == 1 ? "1 color" : "\(palette.swatches.count) colors"
        drawText("Values shown in \(options.colorSpace.displayName) · \(count)", font: font(footerSize, bold: false),
                 color: Self.secondaryInk, x: margin, baseline: footerBaseline, maxWidth: width * 0.7)
        drawText("Prismatica", font: font(footerSize, bold: true), color: Self.secondaryInk,
                 x: margin, baseline: footerBaseline, maxWidth: width, alignRight: true)
        var swatchBottom = footerBaseline - footerSize * 2.2

        // Accessibility summary, sized to leave at least 40 % of the sheet
        // for swatches.
        if options.includeAccessibility {
            let columns = palette.swatches.count > 6 && width >= 480 ? 2 : 1
            let rows = (palette.swatches.count + columns - 1) / columns
            let lines = CGFloat(rows + 2)
            let available = max(0, swatchBottom - swatchTop - size.height * 0.4)
            let textSize = clamp(min(minSide * 0.017, available / (lines * 1.55)), 6, 13)
            let sectionHeight = textSize * 1.55 * lines
            let sectionTop = swatchBottom - sectionHeight
            drawAccessibility(top: sectionTop, x: margin, width: width, textSize: textSize, columns: columns)
            swatchBottom = sectionTop - textSize * 1.2
        }

        let gap = max(4, minSide * 0.012)
        let area = CGRect(x: margin, y: swatchTop, width: width, height: max(1, swatchBottom - swatchTop))
        let blocks = SwatchLayout.blocks(count: palette.swatches.count, in: area, orientation: options.orientation, gap: gap)
        for (index, block) in blocks.enumerated() {
            drawSwatch(index: index, in: block)
        }
    }

    // MARK: - Sections

    private func drawSwatch(index: Int, in block: CGRect) {
        let swatch = palette.swatches[index]
        let shown = shownColors[index]
        let radius = min(12, min(block.width, block.height) * 0.08)
        let path = CGPath(roundedRect: flipped(block), cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.addPath(path)
        context.setFillColor(cgColor(shown))
        context.fillPath()
        // Near-white swatches get a hairline so they don't vanish into the page.
        if Contrast.ratio(shown, Self.background) < 1.15 {
            context.addPath(path)
            context.setStrokeColor(cgColor(Self.hairline))
            context.setLineWidth(1)
            context.strokePath()
        }

        let foreground = Contrast.bestForeground(on: Contrast.composite(shown, over: Self.background))
        let labelSize = SwatchLayout.labelFontSize(for: block)
        let pad = max(6, labelSize * 0.8)
        let maxWidth = block.width - pad * 2
        var baseline = block.maxY - pad
        if options.includeValues {
            drawText(ColorFormatter.string(shown, format: options.valueFormat), font: font(labelSize * 0.82, bold: false),
                     color: foreground, x: block.minX + pad, baseline: baseline, maxWidth: maxWidth)
            baseline -= labelSize * 1.2
        }
        if options.includeNames {
            drawText(swatch.displayName, font: font(labelSize, bold: true), color: foreground,
                     x: block.minX + pad, baseline: baseline, maxWidth: maxWidth)
        }
    }

    private func drawAccessibility(top: CGFloat, x: CGFloat, width: CGFloat, textSize: CGFloat, columns: Int) {
        let lineHeight = textSize * 1.55
        let regular = font(textSize, bold: false)
        drawText("Accessibility", font: font(textSize, bold: true), color: Self.ink,
                 x: x, baseline: top + textSize, maxWidth: width)
        let columnWidth = width / CGFloat(columns)
        let rows = (palette.swatches.count + columns - 1) / columns
        for (index, swatch) in palette.swatches.enumerated() {
            let column = index / rows, row = index % rows
            let left = x + CGFloat(column) * columnWidth
            let baseline = top + textSize + lineHeight * CGFloat(row + 1)
            let chip = CGRect(x: left, y: baseline - textSize * 0.8, width: textSize * 0.9, height: textSize * 0.9)
            fill(chip, color: shownColors[index])

            let white = Contrast.report(shownColors[index], on: .white)
            let black = Contrast.report(shownColors[index], on: .black)
            let nameX = chip.maxX + textSize * 0.5
            // Wide enough for typical names without pushing the ratios far away.
            let nameWidth = min(columnWidth * 0.34, textSize * 12)
            drawText(swatch.displayName, font: regular, color: Self.ink, x: nameX, baseline: baseline, maxWidth: nameWidth)
            let summary = String(format: "vs white %.2f:1 %@   vs black %.2f:1 %@", white.ratio, white.badge, black.ratio, black.badge)
            drawText(summary, font: regular, color: Self.secondaryInk, x: nameX + nameWidth + textSize * 0.5,
                     baseline: baseline, maxWidth: max(0, left + columnWidth - (nameX + nameWidth + textSize)))
        }
        let score = ColorVisionRobustness.evaluate(palette.colors).score
        let note = String(format: "Color-vision robustness: %.0f/100 (protanopia, deuteranopia, tritanopia). ", score)
            + "Simulations are approximations of typical color-vision deficiencies."
        drawText(note, font: regular, color: Self.secondaryInk, x: x,
                 baseline: top + textSize + lineHeight * CGFloat(rows + 1), maxWidth: width)
    }

    // MARK: - Primitives

    private func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
    }

    private func fill(_ rect: CGRect, color: ColorValue) {
        context.setFillColor(cgColor(color))
        context.fill(flipped(rect))
    }

    /// A CGColor in the sheet's color space from components mapped into it.
    private func cgColor(_ color: ColorValue) -> CGColor {
        let rgb = options.colorSpace == .displayP3 ? color.displayP3MappedRGB : color.srgbMappedRGB
        let components = [rgb.r, rgb.g, rgb.b, color.alpha].map { CGFloat($0) }
        return CGColor(colorSpace: space, components: components)
            ?? CGColor(srgbRed: components[0], green: components[1], blue: components[2], alpha: components[3])
    }

    private func font(_ size: CGFloat, bold: Bool) -> CTFont {
        CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    /// Draws one line of text, truncated with an ellipsis to `maxWidth`.
    private func drawText(_ text: String, font: CTFont, color: ColorValue, x: CGFloat, baseline: CGFloat,
                          maxWidth: CGFloat, alignRight: Bool = false) {
        guard maxWidth > 1, !text.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(color),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        let fitted = CTLineCreateTruncatedLine(line, Double(maxWidth), .end, ellipsis) ?? ellipsis
        let lineWidth = CGFloat(CTLineGetTypographicBounds(fitted, nil, nil, nil))
        let originX = alignRight ? x + maxWidth - lineWidth : x
        context.textPosition = CGPoint(x: originX, y: size.height - baseline)
        CTLineDraw(fitted, context)
    }

    private func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(high, max(low, value))
    }
}
