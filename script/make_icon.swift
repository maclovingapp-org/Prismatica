#!/usr/bin/env swift
// Draws Prismatica's app icon with Core Graphics and packs it with iconutil:
// a glass tile with two cut corners on a white plate, lit by a soft spectrum
// blended in OKLab, with a little colored light spilling under it.
// Sizes of 32 px and below use a larger, plainer tile so the shape still reads.
//
// Usage: swiftc -O script/make_icon.swift -o /tmp/make_icon && /tmp/make_icon <output-dir>
// (`swift script/make_icon.swift <output-dir>` works too, but is slower.)
// Produces <output-dir>/AppIcon.icns and AppIcon-1024.png.

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import simd

typealias Point = SIMD2<Double>
typealias Triple = SIMD3<Double>

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: - Color (OKLab)

func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
func encoded(_ x: Double) -> Double {
    let v = max(0, min(1, x))
    return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
}

func oklab(_ hex: UInt32) -> Triple {
    let r = linear(Double(hex >> 16 & 255) / 255), g = linear(Double(hex >> 8 & 255) / 255), b = linear(Double(hex & 255) / 255)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return Triple(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
}

func rgb(_ c: Triple) -> Triple {
    let l = pow(c.x + 0.3963377774 * c.y + 0.2158037573 * c.z, 3)
    let m = pow(c.x - 0.1055613458 * c.y - 0.0638541728 * c.z, 3)
    let s = pow(c.x - 0.0894841775 * c.y - 1.2914855480 * c.z, 3)
    return Triple(encoded(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                  encoded(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                  encoded(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
}

/// A soft light on the tile. Positions run 0...1 from the tile's top-left corner.
struct Light {
    let position: Point, color: Triple, weight: Double
    init(_ x: Double, _ y: Double, _ hex: UInt32, _ weight: Double = 1) {
        position = Point(x, y); color = oklab(hex); self.weight = weight
    }
}

let lights: [Light] = [
    Light(0.32, 0.00, 0xFF7F86), Light(0.02, 0.24, 0xFF8C6B), Light(0.56, 0.06, 0xF59BC4, 0.8),
    Light(0.00, 0.55, 0xFFC452), Light(0.04, 0.90, 0xFFE45E), Light(0.34, 1.00, 0xBDF07A), Light(0.36, 0.55, 0xFFE2A0, 0.7),
    Light(0.62, 0.92, 0x6FEBB4), Light(0.84, 0.74, 0x62D3F5), Light(1.00, 0.46, 0x8FA8FF), Light(0.68, 0.60, 0xA8F0E4, 0.7),
    Light(0.92, 0.10, 0xFFFFFF, 1.3), Light(0.70, 0.28, 0xFDF4FA, 0.9),
]

// MARK: - Tile (1024 pt grid, y down)

struct Tile {
    let side: Double, radius: Double, cut: Double
    /// Scales the spilled light, the bevel line, the white highlight and the chroma.
    let glow: Double, bevel: Double, white: Double, chroma: Double
    let origin: Double
    let corners: [Point]

    static let regular = Tile(side: 560, radius: 66, cut: 160, glow: 1, bevel: 1, white: 1, chroma: 1)
    static let small = Tile(side: 628, radius: 60, cut: 214, glow: 0.3, bevel: 0, white: 0.45, chroma: 1.3)

    init(side: Double, radius r: Double, cut: Double, glow: Double, bevel: Double, white: Double, chroma: Double) {
        self.side = side; radius = r; self.cut = cut
        self.glow = glow; self.bevel = bevel; self.white = white; self.chroma = chroma
        origin = (1024 - side) / 2
        let near = origin + r, far = origin + side - r, k = cut - r * 0.5858
        corners = [Point(near + k, near), Point(far, near), Point(far, far - k),
                   Point(far - k, far), Point(near, far), Point(near, near + k)]
    }

    /// Signed distance to the rounded tile: negative inside.
    func distance(_ p: Point) -> Double {
        var d = simd_length_squared(p - corners[0]), sign = 1.0, j = corners.count - 1
        for i in corners.indices {
            let e = corners[j] - corners[i], w = p - corners[i]
            let b = w - e * max(0, min(1, simd_dot(w, e) / simd_dot(e, e)))
            d = min(d, simd_dot(b, b))
            let a1 = p.y >= corners[i].y, a2 = p.y < corners[j].y, a3 = e.x * w.y > e.y * w.x
            if (a1 && a2 && a3) || (!a1 && !a2 && !a3) { sign = -sign }
            j = i
        }
        return sign * d.squareRoot() - radius
    }

    func color(_ p: Point) -> Triple {
        let u = (p - Point(origin, origin)) / side
        var sum = Triple.zero, total = 0.0
        for light in lights {
            let offset = u - light.position
            let dim = light.color.x > 0.96 ? white : 1
            let w = light.weight * dim * exp(-simd_dot(offset, offset) / (2 * 0.185 * 0.185)) + 1e-9
            sum += light.color * w; total += w
        }
        let c = sum / total
        return Triple(c.x, c.y * chroma, c.z * chroma)
    }
}

func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

func drawTile(_ tile: Tile, size: Int) -> CGImage {
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    let scale = 1024 / Double(size)
    pixels.withUnsafeMutableBufferPointer { buffer in
        nonisolated(unsafe) let out = buffer
        DispatchQueue.concurrentPerform(iterations: size) { y in
            for x in 0..<size {
                let p = Point((Double(x) + 0.5) * scale, (Double(y) + 0.5) * scale)
                let d = tile.distance(p)
                if d > 120 { continue }
                let inside = max(0, min(1, 0.5 - d / scale))
                let base = tile.color(p)

                // Colored light on the plate, stronger and wider toward the bottom.
                let spill = max(0, tile.distance(p - Point(0, 14)))
                let low = smoothstep(tile.origin, tile.origin + tile.side, p.y)
                let glow = tile.glow * (0.24 + 0.34 * low) * exp(-spill / (17 + 11 * low)) * (1 - smoothstep(70, 110, spill))
                let glowColor = rgb(Triple(base.x, base.y * 1.15, base.z * 1.15))

                // Bevel: a bright line just inside the edge, strongest on the top-left.
                var c = rgb(base)
                let gradient = Point(tile.distance(p + Point(1, 0)) - tile.distance(p - Point(1, 0)),
                                     tile.distance(p + Point(0, 1)) - tile.distance(p - Point(0, 1)))
                let facing = simd_dot(simd_normalize(gradient + Point(1e-6, 0)), simd_normalize(Point(-0.75, -0.66)))
                let depth = -d
                let line = exp(-pow((depth - 7.5) / 3.4, 2)) * (0.34 + 0.34 * max(0, facing) + 0.20 * max(0, -facing))
                c += (Triple(1, 1, 1) - c) * min(1, tile.bevel * (line + exp(-max(0, depth) / 30) * 0.10))
                c -= c * tile.bevel * exp(-pow((depth - 1) / 2.2, 2)) * 0.035

                let alpha = inside + glow * (1 - inside)
                let premultiplied = c * inside + glowColor * glow * (1 - inside)
                // A trace of noise keeps the soft gradients free of banding.
                let noise = (Double((x &* 73_856_093 ^ y &* 19_349_663) & 255) / 255 - 0.5) * 0.9 * alpha
                let i = (y * size + x) * 4
                for channel in 0..<3 { out[i + channel] = UInt8(max(0, min(255, premultiplied[channel] * 255 + noise + 0.5))) }
                out[i + 3] = UInt8(max(0, min(255, alpha * 255 + 0.5)))
            }
        }
    }
    return CGContext(data: &pixels, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: sRGB,
                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

// MARK: - Icon

func canvas(_ size: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    return ctx
}

func drawIcon(_ tile: Tile, size: Int) -> CGImage {
    let ctx = canvas(size), s = CGFloat(size) / 1024
    ctx.scaleBy(x: s, y: s)
    // macOS icon grid: an 824 pt plate centered in 1024 with a soft shadow.
    let plate = Path(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerRadius: 186, style: .continuous).cgPath
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 24 * s, color: CGColor(gray: 0, alpha: 0.28))
    ctx.addPath(plate)
    ctx.setFillColor(CGColor(gray: 0.96, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.addPath(plate)
    ctx.clip()
    let shade = CGGradient(colorsSpace: sRGB, colors: [
        CGColor(gray: 1, alpha: 1), CGColor(gray: 0.985, alpha: 1), CGColor(gray: 0.915, alpha: 1),
    ] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(shade, start: CGPoint(x: 430, y: 924), end: CGPoint(x: 594, y: 100),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.draw(drawTile(tile, size: size), in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    // Bright inner edge, then a hairline so the plate holds on white.
    for (gray, alpha, width) in [(1.0, 0.95, 18.0), (0.0, 0.13, 5.0)] {
        ctx.addPath(plate)
        ctx.setStrokeColor(CGColor(gray: gray, alpha: alpha))
        ctx.setLineWidth(width)
        ctx.strokePath()
    }
    return ctx.makeImage()!
}

let regularMaster = drawIcon(.regular, size: 2048)
let smallMaster = drawIcon(.small, size: 1024)

/// The icon at `size` pixels. Small sizes step down by halves so edges stay crisp.
func render(size: Int) -> CGImage {
    var image = size <= 32 ? smallMaster : regularMaster
    while image.width / 2 >= size {
        let ctx = canvas(image.width / 2)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        image = ctx.makeImage()!
    }
    return image
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "icon", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw NSError(domain: "icon", code: 2) }
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
let iconset = FileManager.default.temporaryDirectory.appending(path: "Prismatica-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try writePNG(render(size: base), to: iconset.appending(path: "icon_\(base)x\(base).png"))
    try writePNG(render(size: base * 2), to: iconset.appending(path: "icon_\(base)x\(base)@2x.png"))
}
try writePNG(render(size: 1024), to: outputDir.appending(path: "AppIcon-1024.png"))
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", outputDir.appending(path: "AppIcon.icns").path]
try process.run()
process.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
guard process.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(outputDir.appending(path: "AppIcon.icns").path)")
