import Foundation
import CoreGraphics
import ImageIO
import Vision
import ColorEngine

public enum ImageLoadError: LocalizedError, Equatable {
    case unreadable(String)
    case unsupported(String)
    case tooLarge(String)
    case empty

    public var errorDescription: String? {
        switch self {
        case .unreadable(let name): "“\(name)” couldn’t be opened as an image."
        case .unsupported(let name): "“\(name)” is in a format Image I/O can’t decode."
        case .tooLarge(let name): "“\(name)” has too many pixels to open."
        case .empty: "The image has no visible pixels to sample."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .tooLarge: "Make a smaller copy and open that."
        case .unreadable, .unsupported: "Try a PNG, JPEG, HEIC, TIFF or GIF file."
        case .empty: "Fully transparent images have no colors to extract."
        }
    }
}

public enum SaliencyMode: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Every visible pixel counts equally.
    case off
    /// Deterministic local-contrast and color-rarity weighting.
    case edges
    /// Apple Vision attention-based saliency (on-device), falling back to
    /// `edges` if the request fails.
    case vision

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .edges: "Contrast & Rarity"
        case .vision: "Vision Attention"
        }
    }
}

public struct ImageSamplingOptions: Codable, Hashable, Sendable {
    /// Longest side of the analysis image. 192 px ≈ 37k samples: stable
    /// statistics at interactive speed even for 100-megapixel inputs.
    public var analysisDimension = 192
    /// Semi-transparent pixels are composited over this color in linear light.
    public var backdrop: ColorValue = .white
    public var saliency: SaliencyMode = .edges
    /// 0…1 strength of the saliency weighting.
    public var saliencyStrength = 0.5

    public init() {}
}

/// A decoded image ready for display and analysis.
public struct LoadedImage: @unchecked Sendable {
    /// Orientation-corrected display image (≤ 2048 px), in its embedded color space.
    public let displayImage: CGImage
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let name: String
    public let hasAlpha: Bool
}

/// Loads images through Image I/O and converts them to perceptual samples.
///
/// Decoding uses `CGImageSourceCreateThumbnailAtIndex` with transform so EXIF
/// orientation is applied and very large files are subsampled during decode
/// rather than fully materialized. Pixels are drawn into a Display P3 context
/// so wide-gamut photos keep their colors; embedded ICC profiles are honored
/// by Core Graphics during that draw.
public enum ImageSampler {
    public static let displayDimension = 2048
    public static let maximumPixels = 600_000_000

    public static func load(url: URL) throws -> LoadedImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw ImageLoadError.unreadable(url.lastPathComponent)
        }
        return try load(source: source, name: url.lastPathComponent)
    }

    public static func load(data: Data, name: String) throws -> LoadedImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ImageLoadError.unreadable(name)
        }
        return try load(source: source, name: name)
    }

    public static func load(cgImage: CGImage, name: String) -> LoadedImage {
        LoadedImage(displayImage: cgImage, pixelWidth: cgImage.width, pixelHeight: cgImage.height, name: name,
                    hasAlpha: hasAlpha(cgImage))
    }

    private static func load(source: CGImageSource, name: String) throws -> LoadedImage {
        guard CGImageSourceGetCount(source) > 0 else { throw ImageLoadError.unsupported(name) }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var width = props?[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = props?[kCGImagePropertyPixelHeight] as? Int ?? 0
        // Some formats are decoded whole before they're made smaller, at 4 bytes a pixel or more.
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixels <= maximumPixels else { throw ImageLoadError.tooLarge(name) }
        if let orientation = props?[kCGImagePropertyOrientation] as? UInt32, orientation >= 5 {
            swap(&width, &height)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: displayDimension,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageLoadError.unsupported(name)
        }
        return LoadedImage(displayImage: image, pixelWidth: max(width, image.width), pixelHeight: max(height, image.height),
                           name: name, hasAlpha: hasAlpha(image))
    }

    private static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    // MARK: Sampling

    /// Converts an image to weighted OKLab samples. Runs on the caller's
    /// thread; call it from a background task.
    public static func samples(from image: CGImage, options: ImageSamplingOptions,
                               isCancelled: @Sendable () -> Bool = { false }) throws -> [PixelSample] {
        let scale = min(1, Double(options.analysisDimension) / Double(max(image.width, image.height)))
        let w = max(1, Int((Double(image.width) * scale).rounded()))
        let h = max(1, Int((Double(image.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ImageLoadError.unsupported("image")
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { throw ImageLoadError.empty }
        let pixels = data.bindMemory(to: UInt8.self, capacity: w * h * 4)

        // Decode LUT for the sRGB/P3 transfer curve.
        let decode = (0...255).map { ColorMath.decodeSRGB(Double($0) / 255) }
        let backdrop = options.backdrop.linearRGB(in: .displayP3)

        var labs = [OKLab?](repeating: nil, count: w * h)
        for y in 0..<h {
            if y % 32 == 0, isCancelled() { throw CancellationError() }
            for x in 0..<w {
                let i = (y * w + x) * 4
                let a = Double(pixels[i + 3]) / 255
                guard a >= 0.02 else { continue }
                // Un-premultiply in encoded space, then composite in linear light.
                let r = decode[min(255, Int((Double(pixels[i]) / a).rounded()))]
                let g = decode[min(255, Int((Double(pixels[i + 1]) / a).rounded()))]
                let b = decode[min(255, Int((Double(pixels[i + 2]) / a).rounded()))]
                let lin = (r * a + backdrop.0 * (1 - a), g * a + backdrop.1 * (1 - a), b * a + backdrop.2 * (1 - a))
                labs[y * w + x] = ColorValue(linearRGB: lin, space: .displayP3).lab
            }
        }

        let weights = try saliencyWeights(labs: labs, width: w, height: h, image: image, options: options, isCancelled: isCancelled)
        var out: [PixelSample] = []
        out.reserveCapacity(w * h)
        // Bitmap memory is top-row first, so y = 0 is the top of the image.
        for y in 0..<h {
            for x in 0..<w {
                guard let lab = labs[y * w + x] else { continue }
                let alpha = Double(pixels[(y * w + x) * 4 + 3]) / 255
                out.append(PixelSample(lab: lab, weight: weights[y * w + x] * alpha,
                                       x: (Double(x) + 0.5) / Double(w), y: (Double(y) + 0.5) / Double(h)))
            }
        }
        guard !out.isEmpty else { throw ImageLoadError.empty }
        return out
    }

    private static func saliencyWeights(labs: [OKLab?], width w: Int, height h: Int, image: CGImage,
                                        options: ImageSamplingOptions, isCancelled: @Sendable () -> Bool) throws -> [Double] {
        let strength = ColorMath.clamp01(options.saliencyStrength)
        guard options.saliency != .off, strength > 0 else { return [Double](repeating: 1, count: w * h) }
        if options.saliency == .vision, let map = visionSaliency(image: image, width: w, height: h) {
            return map.map { 1 + strength * 3 * $0 }
        }
        // Deterministic fallback: local contrast (ΔEOK to right/down
        // neighbours) blended with global rarity (distance from mean color).
        var mean = (0.0, 0.0, 0.0)
        var count = 0.0
        for lab in labs.compactMap({ $0 }) { mean.0 += lab.l; mean.1 += lab.a; mean.2 += lab.b; count += 1 }
        guard count > 0 else { return [Double](repeating: 1, count: w * h) }
        let meanLab = OKLab(l: mean.0 / count, a: mean.1 / count, b: mean.2 / count)
        var edge = [Double](repeating: 0, count: w * h)
        var rarity = [Double](repeating: 0, count: w * h)
        var maxEdge = 1e-9, maxRarity = 1e-9
        for y in 0..<h {
            if y % 32 == 0, isCancelled() { throw CancellationError() }
            for x in 0..<w {
                guard let lab = labs[y * w + x] else { continue }
                var e = 0.0
                if x + 1 < w, let r = labs[y * w + x + 1] { e += lab.distance(to: r) }
                if y + 1 < h, let d = labs[(y + 1) * w + x] { e += lab.distance(to: d) }
                edge[y * w + x] = e
                maxEdge = max(maxEdge, e)
                let rr = lab.distance(to: meanLab) + 0.5 * lab.lch.c
                rarity[y * w + x] = rr
                maxRarity = max(maxRarity, rr)
            }
        }
        return (0..<(w * h)).map { i in
            let s = 0.5 * min(1, edge[i] / (maxEdge * 0.5)) + 0.5 * rarity[i] / maxRarity
            return 1 + strength * 3 * s
        }
    }

    /// Samples Vision's attention heat map at the analysis resolution.
    private static func visionSaliency(image: CGImage, width w: Int, height h: Int) -> [Double]? {
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }
        let buffer = observation.pixelBuffer
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let mw = CVPixelBufferGetWidth(buffer), mh = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var values = [Double](repeating: 0, count: w * h)
        var maxV = 1e-9
        for y in 0..<h {
            for x in 0..<w {
                let mx = min(mw - 1, x * mw / w)
                let my = min(mh - 1, y * mh / h)
                let row = base.advanced(by: my * rowBytes).assumingMemoryBound(to: Float32.self)
                let v = Double(row[mx])
                values[y * w + x] = v
                maxV = max(maxV, v)
            }
        }
        return values.map { $0 / maxV }
    }
}
