import Foundation

/// The engine's canonical color.
///
/// Colors are stored in OKLab (D65) with straight (non-premultiplied) alpha and
/// the RGB space they were authored in. OKLab is unbounded, so a single value
/// can represent anything from sRGB through Display P3 and beyond without
/// clipping; every other representation is derived on demand. `authoredSpace`
/// is metadata used for display and export decisions ("this was picked as a
/// P3 color"), never for math.
public struct ColorValue: Hashable, Sendable, Codable {
    public var lab: OKLab
    public var alpha: Double
    public var authoredSpace: RGBSpace

    public init(lab: OKLab, alpha: Double = 1, authoredSpace: RGBSpace = .sRGB) {
        self.lab = lab.isUsable ? lab : lab.limited
        self.alpha = alpha.isNaN ? 1 : ColorMath.clamp01(alpha)
        self.authoredSpace = authoredSpace
    }

    public init(oklch: OKLCH, alpha: Double = 1, authoredSpace: RGBSpace = .sRGB) {
        self.init(lab: oklch.lab, alpha: alpha, authoredSpace: authoredSpace)
    }

    /// Creates a color from gamma-encoded RGB in the given space.
    public init(rgb: RGB, space: RGBSpace = .sRGB, alpha: Double = 1) {
        let lin = (ColorMath.decodeSRGB(rgb.r), ColorMath.decodeSRGB(rgb.g), ColorMath.decodeSRGB(rgb.b))
        self.init(linearRGB: lin, space: space, alpha: alpha)
    }

    public init(linearRGB lin: ColorMath.Vector3, space: RGBSpace, alpha: Double = 1) {
        let matrix = space == .sRGB ? ColorMath.linearSRGBToLMS : ColorMath.linearP3ToLMS
        let lms = matrix.apply(lin)
        let lab = ColorMath.lmsPrimeToOKLab.apply((cbrt(lms.0), cbrt(lms.1), cbrt(lms.2)))
        self.init(lab: OKLab(l: lab.0, a: lab.1, b: lab.2), alpha: alpha, authoredSpace: space)
    }

    public init(xyz: XYZ, alpha: Double = 1, authoredSpace: RGBSpace = .sRGB) {
        let lms = ColorMath.xyzToLMS.apply((xyz.x, xyz.y, xyz.z))
        let lab = ColorMath.lmsPrimeToOKLab.apply((cbrt(lms.0), cbrt(lms.1), cbrt(lms.2)))
        self.init(lab: OKLab(l: lab.0, a: lab.1, b: lab.2), alpha: alpha, authoredSpace: authoredSpace)
    }

    public init(hsl: HSL, alpha: Double = 1) {
        self.init(rgb: ColorSpaces.hslToRGB(hsl), space: .sRGB, alpha: alpha)
    }

    public init(hsv: HSV, alpha: Double = 1) {
        self.init(rgb: ColorSpaces.hsvToRGB(hsv), space: .sRGB, alpha: alpha)
    }

    /// Parses `#RGB`, `#RGBA`, `#RRGGBB` or `#RRGGBBAA` (the `#` is optional).
    public init?(hex: String) {
        guard let parsed = ColorSpaces.parseHex(hex) else { return nil }
        self.init(rgb: parsed.rgb, space: .sRGB, alpha: parsed.alpha)
    }

    /// 8-bit sRGB convenience initializer.
    public init(r8: Int, g8: Int, b8: Int, alpha: Double = 1) {
        self.init(rgb: RGB(r: Double(r8) / 255, g: Double(g8) / 255, b: Double(b8) / 255), space: .sRGB, alpha: alpha)
    }

    // MARK: - Derived representations

    public var oklch: OKLCH { lab.lch }

    /// Linear-light RGB in `space`, unclamped.
    public func linearRGB(in space: RGBSpace) -> ColorMath.Vector3 {
        let lmsP = ColorMath.okLabToLMSPrime.apply((lab.l, lab.a, lab.b))
        let lms = (lmsP.0 * lmsP.0 * lmsP.0, lmsP.1 * lmsP.1 * lmsP.1, lmsP.2 * lmsP.2 * lmsP.2)
        let matrix = space == .sRGB ? ColorMath.lmsToLinearSRGB : ColorMath.lmsToLinearP3
        return matrix.apply(lms)
    }

    /// Gamma-encoded RGB in `space`, unclamped (may be outside 0…1 when the
    /// color is out of gamut).
    public func rgb(in space: RGBSpace) -> RGB {
        let lin = linearRGB(in: space)
        return RGB(r: ColorMath.encodeSRGB(lin.0), g: ColorMath.encodeSRGB(lin.1), b: ColorMath.encodeSRGB(lin.2))
    }

    public var srgb: RGB { rgb(in: .sRGB) }
    public var displayP3: RGB { rgb(in: .displayP3) }

    public var xyz: XYZ {
        let lmsP = ColorMath.okLabToLMSPrime.apply((lab.l, lab.a, lab.b))
        let lms = (lmsP.0 * lmsP.0 * lmsP.0, lmsP.1 * lmsP.1 * lmsP.1, lmsP.2 * lmsP.2 * lmsP.2)
        let v = ColorMath.lmsToXYZ.apply(lms)
        return XYZ(x: v.0, y: v.1, z: v.2)
    }

    /// Whether the color can be represented in `space` without mapping.
    public func isInGamut(_ space: RGBSpace, epsilon: Double = 1e-5) -> Bool {
        let lin = linearRGB(in: space)
        return lin.0 >= -epsilon && lin.0 <= 1 + epsilon
            && lin.1 >= -epsilon && lin.1 <= 1 + epsilon
            && lin.2 >= -epsilon && lin.2 <= 1 + epsilon
    }

    /// The narrowest supported gamut containing this color, or nil if it is
    /// outside Display P3 as well.
    public var containingGamut: RGBSpace? {
        if isInGamut(.sRGB) { return .sRGB }
        if isInGamut(.displayP3) { return .displayP3 }
        return nil
    }

    /// A gamut-mapped copy suitable for output in `space` (CSS Color 4
    /// OKLCH chroma reduction; see `GamutMapper`).
    public func mapped(to space: RGBSpace) -> ColorValue {
        GamutMapper.map(self, to: space)
    }

    /// sRGB channels after gamut mapping, guaranteed in 0…1.
    public var srgbMappedRGB: RGB { mapped(to: .sRGB).srgb.clamped }

    /// Display P3 channels after gamut mapping, guaranteed in 0…1.
    public var displayP3MappedRGB: RGB { mapped(to: .displayP3).displayP3.clamped }

    /// Hex in sRGB (after gamut mapping), uppercase `#RRGGBB`.
    public var hex: String { ColorSpaces.hexString(srgbMappedRGB, alpha: nil) }

    /// Hex with alpha when alpha < 1.
    public var hexWithAlpha: String {
        ColorSpaces.hexString(srgbMappedRGB, alpha: alpha < 1 ? alpha : nil)
    }

    public var hsl: HSL { ColorSpaces.rgbToHSL(srgbMappedRGB) }
    public var hsv: HSV { ColorSpaces.rgbToHSV(srgbMappedRGB) }

    // MARK: - Utilities

    /// ΔEOK to another color, ignoring alpha.
    @inline(__always)
    public func distance(to other: ColorValue) -> Double { lab.distance(to: other.lab) }

    public func with(alpha newAlpha: Double) -> ColorValue {
        var copy = self
        copy.alpha = newAlpha.isNaN ? 1 : ColorMath.clamp01(newAlpha)
        return copy
    }

    public func withOKLCH(l: Double? = nil, c: Double? = nil, h: Double? = nil) -> ColorValue {
        let current = oklch
        let next = OKLCH(l: ColorMath.clamp01(l ?? current.l), c: max(0, c ?? current.c), h: h ?? current.h)
        return ColorValue(oklch: next, alpha: alpha, authoredSpace: authoredSpace)
    }

    public var isFinite: Bool { lab.l.isFinite && lab.a.isFinite && lab.b.isFinite && alpha.isFinite }

    public static let white = ColorValue(rgb: RGB(r: 1, g: 1, b: 1))
    public static let black = ColorValue(rgb: RGB(r: 0, g: 0, b: 0))
}

extension ColorValue: CustomStringConvertible {
    public var description: String {
        let lch = oklch
        return String(format: "%@ oklch(%.3f %.3f %.1f)", hex, lch.l, lch.c, lch.h)
    }
}
