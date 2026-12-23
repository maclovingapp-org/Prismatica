#!/usr/bin/env swift
// Generates the deterministic image fixtures used by the extraction tests.
// Usage: swift script/make_image_fixtures.swift Tests/PrismaticaCoreTests/Fixtures/images
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Tests/PrismaticaCoreTests/Fixtures/images")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func canvas(_ w: Int, _ h: Int, draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx)
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ name: String, type: UTType = .png) throws {
    let url = out.appending(path: name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw NSError(domain: "fixture", code: 1) }
    print("wrote \(name)")
}

/// Deterministic value noise so the "photo" has texture.
var state: UInt64 = 0x5EED
func noise() -> CGFloat {
    state = state &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat((state >> 33) % 1000) / 1000
}

// Photo-like landscape: gradient sky, sun, layered hills, textured field and water.
try save(canvas(640, 420) { c in
    let sky = CGGradient(colorsSpace: space, colors: [rgb(0x2E6FB7), rgb(0xA9D3F0)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(sky, start: CGPoint(x: 0, y: 420), end: CGPoint(x: 0, y: 200), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
    c.setFillColor(rgb(0xF6C445)); c.fillEllipse(in: CGRect(x: 470, y: 300, width: 70, height: 70))
    c.setFillColor(rgb(0x3F6B3A)); c.fill(CGRect(x: 0, y: 120, width: 640, height: 110))
    c.setFillColor(rgb(0x6E9A4A))
    c.addEllipse(in: CGRect(x: -120, y: 60, width: 520, height: 220)); c.fillPath()
    c.setFillColor(rgb(0x1F4E6B)); c.fill(CGRect(x: 0, y: 0, width: 640, height: 90))
    for _ in 0..<5000 {
        let x = noise() * 640, y = 90 + noise() * 90
        c.setFillColor(rgb(0x7FA956, 0.35)); c.fill(CGRect(x: x, y: y, width: 3, height: 3))
        let wx = noise() * 640, wy = noise() * 90
        c.setFillColor(rgb(0x8FC1D9, 0.25)); c.fill(CGRect(x: wx, y: wy, width: 6, height: 1.5))
    }
    c.setFillColor(rgb(0xC0392B)); c.fill(CGRect(x: 300, y: 110, width: 26, height: 22)) // small red barn accent
}, "photo.jpg", type: .jpeg)

// Flat illustration: five solid shapes.
try save(canvas(600, 400) { c in
    c.setFillColor(rgb(0xF4EBDC)); c.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
    c.setFillColor(rgb(0xE76F51)); c.fillEllipse(in: CGRect(x: 60, y: 120, width: 180, height: 180))
    c.setFillColor(rgb(0x2A9D8F)); c.fill(CGRect(x: 280, y: 80, width: 140, height: 240))
    c.setFillColor(rgb(0xE9C46A)); c.fill(CGRect(x: 440, y: 200, width: 120, height: 120))
    c.setFillColor(rgb(0x264653)); c.fill(CGRect(x: 0, y: 0, width: 600, height: 50))
}, "illustration.png")

// UI screenshot: dominant white, dark toolbar, blue button, red badge, gray text.
try save(canvas(800, 500) { c in
    c.setFillColor(rgb(0xFFFFFF)); c.fill(CGRect(x: 0, y: 0, width: 800, height: 500))
    c.setFillColor(rgb(0x1E1E24)); c.fill(CGRect(x: 0, y: 450, width: 800, height: 50))
    c.setFillColor(rgb(0xF2F2F5)); c.fill(CGRect(x: 0, y: 0, width: 180, height: 450))
    c.setFillColor(rgb(0x0A64D8)); c.fill(CGRect(x: 600, y: 380, width: 140, height: 40))
    c.setFillColor(rgb(0xE5383B)); c.fillEllipse(in: CGRect(x: 760, y: 462, width: 26, height: 26))
    c.setFillColor(rgb(0x8E8E93))
    for i in 0..<9 { c.fill(CGRect(x: 220, y: 80 + i * 32, width: 300 - (i % 3) * 60, height: 10)) }
}, "screenshot.png")

// Transparency: orange disc with a soft, partially transparent edge on a clear background.
try save(canvas(400, 400) { c in
    c.clear(CGRect(x: 0, y: 0, width: 400, height: 400))
    c.setFillColor(rgb(0xF08A24, 0.5)); c.fillEllipse(in: CGRect(x: 60, y: 60, width: 280, height: 280))
    c.setFillColor(rgb(0xF08A24)); c.fillEllipse(in: CGRect(x: 90, y: 90, width: 220, height: 220))
    c.setFillColor(rgb(0x5B2A86)); c.fillEllipse(in: CGRect(x: 170, y: 170, width: 60, height: 60))
}, "transparent.png")

// Monochrome: grayscale gradient with texture.
try save(canvas(500, 300) { c in
    let g = CGGradient(colorsSpace: space, colors: [rgb(0x111111), rgb(0xEEEEEE)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 500, y: 0), options: [])
    for _ in 0..<2000 {
        let v = noise()
        c.setFillColor(CGColor(gray: v, alpha: 0.3))
        c.fill(CGRect(x: noise() * 500, y: noise() * 300, width: 4, height: 4))
    }
}, "monochrome.png")

// Dominant background: 97% beige with small magenta and teal accents.
try save(canvas(600, 400) { c in
    c.setFillColor(rgb(0xE8DCC8)); c.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
    c.setFillColor(rgb(0xD1127A)); c.fillEllipse(in: CGRect(x: 120, y: 150, width: 44, height: 44))
    c.setFillColor(rgb(0x0E8C8C)); c.fillEllipse(in: CGRect(x: 420, y: 220, width: 40, height: 40))
    c.setFillColor(rgb(0x2B2118)); c.fill(CGRect(x: 250, y: 60, width: 90, height: 8))
}, "dominant-background.png")
