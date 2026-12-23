import SwiftUI
import AppKit
import ColorEngine
import PrismaticaCore

extension ColorValue {
    /// A SwiftUI color that preserves wide-gamut values (Display P3 components,
    /// which may exceed sRGB).
    var swiftUIColor: Color {
        let p3 = displayP3MappedRGB
        return Color(.displayP3, red: p3.r, green: p3.g, blue: p3.b, opacity: alpha)
    }

    var nsColor: NSColor {
        let p3 = displayP3MappedRGB
        return NSColor(displayP3Red: p3.r, green: p3.g, blue: p3.b, alpha: alpha)
    }

    /// The accessible foreground (black / white / near-black / near-white)
    /// for text and icons drawn directly on this color.
    var foreground: Color { Contrast.bestForeground(on: self).swiftUIColor }

    init?(nsColor: NSColor) {
        if let p3 = nsColor.usingColorSpace(.displayP3) {
            self.init(rgb: RGB(r: Double(p3.redComponent), g: Double(p3.greenComponent), b: Double(p3.blueComponent)),
                      space: .displayP3, alpha: Double(p3.alphaComponent))
            if isInGamut(.sRGB) { authoredSpace = .sRGB }
        } else if let srgb = nsColor.usingColorSpace(.sRGB) {
            self.init(rgb: RGB(r: Double(srgb.redComponent), g: Double(srgb.greenComponent), b: Double(srgb.blueComponent)),
                      space: .sRGB, alpha: Double(srgb.alphaComponent))
        } else {
            return nil
        }
    }

    init?(swiftUIColor: Color) {
        self.init(nsColor: NSColor(swiftUIColor))
    }
}

extension Color {
    init(_ value: ColorValue) { self = value.swiftUIColor }
}
