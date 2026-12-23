import CoreGraphics

/// Divides a rectangle into equal swatch blocks. Coordinates are top-left
/// origin; the PDF/PNG renderer converts when drawing.
enum SwatchLayout {
    static func blocks(count: Int, in rect: CGRect, orientation: ExportOrientation, gap: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let n = CGFloat(count)
        switch orientation {
        case .horizontal:
            let w = max(0, (rect.width - gap * (n - 1)) / n)
            return (0..<count).map { i in
                CGRect(x: rect.minX + CGFloat(i) * (w + gap), y: rect.minY, width: w, height: rect.height)
            }
        case .vertical:
            let h = max(0, (rect.height - gap * (n - 1)) / n)
            return (0..<count).map { i in
                CGRect(x: rect.minX, y: rect.minY + CGFloat(i) * (h + gap), width: rect.width, height: h)
            }
        }
    }

    /// Label font size for a block: proportional to its short side, clamped
    /// to stay legible without overflowing narrow strips.
    static func labelFontSize(for block: CGRect, minimum: CGFloat = 9, maximum: CGFloat = 26) -> CGFloat {
        min(maximum, max(minimum, min(block.width * 0.11, block.height * 0.2)))
    }
}
