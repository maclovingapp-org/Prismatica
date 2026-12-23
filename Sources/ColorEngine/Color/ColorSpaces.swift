import Foundation

/// Cylindrical sRGB models, hex serialization and CIE Lab (D50).
public enum ColorSpaces {
    // MARK: - HSL / HSV (CSS Color 4 § 7 and the conventional HSV definition)

    public static func rgbToHSL(_ rgb: RGB) -> HSL {
        let r = rgb.r, g = rgb.g, b = rgb.b
        let maxV = max(r, g, b), minV = min(r, g, b)
        let l = (maxV + minV) / 2
        let d = maxV - minV
        var h = 0.0, s = 0.0
        if d > 1e-12 {
            s = (l == 0 || l == 1) ? 0 : (maxV - l) / min(l, 1 - l)
            h = hueFromRGB(r: r, g: g, b: b, maxV: maxV, d: d)
        }
        return HSL(h: h, s: ColorMath.clamp01(s), l: ColorMath.clamp01(l))
    }

    public static func hslToRGB(_ hsl: HSL) -> RGB {
        let h = ColorMath.normalizeHue(hsl.h)
        let s = ColorMath.clamp01(hsl.s), l = ColorMath.clamp01(hsl.l)
        func f(_ n: Double) -> Double {
            let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
            let a = s * min(l, 1 - l)
            return l - a * max(-1, min(k - 3, 9 - k, 1))
        }
        return RGB(r: f(0), g: f(8), b: f(4))
    }

    public static func rgbToHSV(_ rgb: RGB) -> HSV {
        let r = rgb.r, g = rgb.g, b = rgb.b
        let maxV = max(r, g, b), minV = min(r, g, b)
        let d = maxV - minV
        let s = maxV <= 1e-12 ? 0 : d / maxV
        let h = d > 1e-12 ? hueFromRGB(r: r, g: g, b: b, maxV: maxV, d: d) : 0
        return HSV(h: h, s: ColorMath.clamp01(s), v: ColorMath.clamp01(maxV))
    }

    public static func hsvToRGB(_ hsv: HSV) -> RGB {
        let h = ColorMath.normalizeHue(hsv.h)
        let s = ColorMath.clamp01(hsv.s), v = ColorMath.clamp01(hsv.v)
        func f(_ n: Double) -> Double {
            let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
            return v - v * s * max(0, min(k, 4 - k, 1))
        }
        return RGB(r: f(5), g: f(3), b: f(1))
    }

    private static func hueFromRGB(r: Double, g: Double, b: Double, maxV: Double, d: Double) -> Double {
        var h: Double
        if maxV == r {
            h = (g - b) / d + (g < b ? 6 : 0)
        } else if maxV == g {
            h = (b - r) / d + 2
        } else {
            h = (r - g) / d + 4
        }
        h *= 60
        return ColorMath.normalizeHue(h)
    }

    // MARK: - Hex

    public static func parseHex(_ input: String) -> (rgb: RGB, alpha: Double)? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() } else if s.lowercased().hasPrefix("0x") { s.removeFirst(2) }
        guard [3, 4, 6, 8].contains(s.count), s.allSatisfy(\.isHexDigit) else { return nil }
        if s.count <= 4 {
            s = String(s.flatMap { [$0, $0] })
        }
        guard let value = UInt64(s, radix: 16) else { return nil }
        let hasAlpha = s.count == 8
        let shift: UInt64 = hasAlpha ? 8 : 0
        let r = Double((value >> (16 + shift)) & 0xFF) / 255
        let g = Double((value >> (8 + shift)) & 0xFF) / 255
        let b = Double((value >> shift) & 0xFF) / 255
        let a = hasAlpha ? Double(value & 0xFF) / 255 : 1
        return (RGB(r: r, g: g, b: b), a)
    }

    public static func hexString(_ rgb: RGB, alpha: Double?) -> String {
        let (r, g, b) = rgb.bytes
        if let alpha {
            let a = UInt8((ColorMath.clamp01(alpha) * 255).rounded())
            return String(format: "#%02X%02X%02X%02X", r, g, b, a)
        }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    // MARK: - CIE Lab (D50)

    private static let labEpsilon = 216.0 / 24389.0
    private static let labKappa = 24389.0 / 27.0

    public static func cieLab(from color: ColorValue) -> CIELab {
        let xyz65 = color.xyz
        let d50 = ColorMath.d65ToD50.apply((xyz65.x, xyz65.y, xyz65.z))
        let w = ColorMath.d50White
        let xr = d50.0 / w.0, yr = d50.1 / w.1, zr = d50.2 / w.2
        func f(_ t: Double) -> Double { t > labEpsilon ? cbrt(t) : (labKappa * t + 16) / 116 }
        let fx = f(xr), fy = f(yr), fz = f(zr)
        return CIELab(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    public static func color(fromCIELab lab: CIELab, alpha: Double = 1) -> ColorValue {
        let fy = (lab.l + 16) / 116
        let fx = lab.a / 500 + fy
        let fz = fy - lab.b / 200
        let xr = fx * fx * fx > labEpsilon ? fx * fx * fx : (116 * fx - 16) / labKappa
        let yr = lab.l > labKappa * labEpsilon ? pow((lab.l + 16) / 116, 3) : lab.l / labKappa
        let zr = fz * fz * fz > labEpsilon ? fz * fz * fz : (116 * fz - 16) / labKappa
        let w = ColorMath.d50White
        let d65 = ColorMath.d50ToD65.apply((xr * w.0, yr * w.1, zr * w.2))
        return ColorValue(xyz: XYZ(x: d65.0, y: d65.1, z: d65.2), alpha: alpha)
    }
}
