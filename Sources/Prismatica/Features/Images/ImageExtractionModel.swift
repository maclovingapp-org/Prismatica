import SwiftUI
import AppKit
import CoreGraphics
import ColorEngine
import PrismaticaCore

/// A user-placed sampling marker on the image.
struct SampleMarker: Identifiable, Hashable {
    let id = UUID()
    var x: Double
    var y: Double
    var color: ColorValue
}

/// State and work for the Images workspace. Decoding, sampling and clustering
/// run off the main actor; every settings change cancels stale work.
@Observable
final class ImageExtractionModel {
    var image: LoadedImage?
    var sampling = ImageSamplingOptions() { didSet { if sampling != oldValue { scheduleExtraction() } } }
    var options = ExtractionOptions() { didSet { if options != oldValue { scheduleExtraction() } } }
    private(set) var result: ExtractionResult?
    private(set) var sampleCount = 0
    private(set) var lastDuration: Duration?
    private(set) var isLoading = false
    private(set) var isExtracting = false
    var markers: [SampleMarker] = [] { didSet { if markers != oldValue { scheduleExtraction(delay: .milliseconds(60)) } } }
    var excluded: [ColorValue] = [] { didSet { if excluded != oldValue { scheduleExtraction(delay: .zero) } } }
    var selectedMarkerID: UUID?
    var isOpenPanelRequested = false
    var errorMessage: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var bitmap: SamplingBitmap?

    var palette: [ColorValue] { result?.colors.map(\.color) ?? [] }

    // MARK: Loading

    func load(url: URL) {
        // Image I/O would download a link dragged from a browser, and Prismatica works offline.
        guard url.isFileURL else {
            errorMessage = "That’s a link. Save the image first, or copy it and paste it here."
            return
        }
        startLoading { try await ExtractionService.load(url: url) }
    }

    func load(data: Data, name: String) {
        startLoading { try await ExtractionService.load(data: data, name: name) }
    }

    func load(nsImage: NSImage, name: String) {
        guard let cg = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            errorMessage = "The pasted image couldn’t be read."
            return
        }
        install(ImageSampler.load(cgImage: cg, name: name))
    }

    private func startLoading(_ work: @escaping () async throws -> LoadedImage) {
        task?.cancel()
        isLoading = true
        errorMessage = nil
        task = Task { [weak self] in
            do {
                let loaded = try await work()
                guard !Task.isCancelled else { return }
                self?.install(loaded)
            } catch is CancellationError {
            } catch {
                self?.errorMessage = error.localizedDescription
            }
            self?.isLoading = false
        }
    }

    private func install(_ loaded: LoadedImage) {
        image = loaded
        bitmap = SamplingBitmap(image: loaded.displayImage)
        markers = []
        excluded = []
        result = nil
        isLoading = false
        scheduleExtraction(delay: .zero)
    }

    func clear() {
        task?.cancel()
        image = nil
        bitmap = nil
        result = nil
        markers = []
        excluded = []
        isExtracting = false
    }

    // MARK: Extraction

    func scheduleExtraction(delay: Duration = .milliseconds(120)) {
        guard let image else { return }
        task?.cancel()
        let sampling = sampling
        let options = options
        let pinned = markers.map(\.color)
        let excluded = excluded
        isExtracting = true
        task = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                if Task.isCancelled { return }
            }
            let clock = ContinuousClock()
            let start = clock.now
            do {
                let output = try await ExtractionService.extract(image: image, sampling: sampling, options: options,
                                                                 pinned: pinned, excluded: excluded)
                guard !Task.isCancelled, let self else { return }
                self.result = output.result
                self.sampleCount = output.sampleCount
                self.lastDuration = clock.now - start
                self.errorMessage = nil
            } catch is CancellationError {
                return
            } catch {
                self?.errorMessage = error.localizedDescription
            }
            self?.isExtracting = false
        }
    }

    // MARK: Markers

    func color(atX x: Double, y: Double) -> ColorValue? {
        bitmap?.color(atX: x, y: y, backdrop: sampling.backdrop)
    }

    /// Pinned colors appear in results with ids 10 000 + their marker index;
    /// automatically extracted clusters use lower ids, synthesized fills higher.
    static let pinnedIDRange = 10_000..<20_000

    func isPinned(_ extracted: ExtractedColor) -> Bool { Self.pinnedIDRange.contains(extracted.id) }

    /// Only colors that came from a place in the image can be pinned;
    /// synthesized fill colors have no location to put a marker on.
    func canPin(_ extracted: ExtractedColor) -> Bool { isPinned(extracted) || extracted.position != nil }

    /// Pins an extracted color (a marker at its source pixel) or unpins a pinned one.
    func togglePin(_ extracted: ExtractedColor) {
        if isPinned(extracted) {
            let index = extracted.id - Self.pinnedIDRange.lowerBound
            if markers.indices.contains(index) { deleteMarker(markers[index].id) }
        } else {
            include(extracted)
        }
    }

    /// Removes a color from the result: unpins it if pinned and excludes it so
    /// re-extraction doesn't bring it straight back.
    func remove(_ extracted: ExtractedColor) {
        if isPinned(extracted) {
            let index = extracted.id - Self.pinnedIDRange.lowerBound
            if markers.indices.contains(index) { markers.remove(at: index) }
        }
        exclude(extracted.color)
    }

    func addMarker(x: Double, y: Double) {
        guard let color = color(atX: x, y: y) else { return }
        let marker = SampleMarker(x: x, y: y, color: color)
        markers.append(marker)
        selectedMarkerID = marker.id
    }

    func moveMarker(_ id: UUID, x: Double, y: Double) {
        guard let i = markers.firstIndex(where: { $0.id == id }), let color = color(atX: x, y: y) else { return }
        markers[i].x = ColorMath.clamp01(x)
        markers[i].y = ColorMath.clamp01(y)
        markers[i].color = color
    }

    func deleteMarker(_ id: UUID) {
        markers.removeAll { $0.id == id }
        if selectedMarkerID == id { selectedMarkerID = nil }
    }

    func exclude(_ color: ColorValue) {
        excluded.append(color)
    }

    /// Pins a candidate cluster. Pinning a color that is already pinned is a no-op.
    func include(_ candidate: ExtractedColor) {
        excluded.removeAll { $0.distance(to: candidate.color) < 0.03 }
        guard !markers.contains(where: { $0.color.distance(to: candidate.color) < 0.01 }) else { return }
        let marker = SampleMarker(x: candidate.position?.x ?? 0.5, y: candidate.position?.y ?? 0.5, color: candidate.color)
        markers.append(marker)
    }

    func resetExclusions() { excluded = [] }

    func makeDocument() -> PaletteDocument? {
        guard let image, !palette.isEmpty else { return nil }
        let base = (image.name as NSString).deletingPathExtension
        return PaletteDocument(name: base.isEmpty ? "Image Palette" : base, colors: palette, source: .image(filename: image.name))
    }
}

/// A small RGBA copy of the display image for instant point sampling.
private final class SamplingBitmap {
    private let width: Int
    private let height: Int
    private let data: [UInt8]

    init?(image: CGImage) {
        let scale = min(1, 1024.0 / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        guard let space = CGColorSpace(name: CGColorSpace.displayP3) else { return nil }
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        width = w
        height = h
        guard ok else { return nil }
        data = buffer
    }

    /// Averages a 3×3 neighbourhood to avoid picking a single noisy pixel.
    func color(atX x: Double, y: Double, backdrop: ColorValue) -> ColorValue? {
        let cx = Int(ColorMath.clamp01(x) * Double(width - 1))
        let cy = Int(ColorMath.clamp01(y) * Double(height - 1))
        var r = 0.0, g = 0.0, b = 0.0, a = 0.0, n = 0.0
        for dy in -1...1 {
            for dx in -1...1 {
                let px = min(max(cx + dx, 0), width - 1), py = min(max(cy + dy, 0), height - 1)
                let i = (py * width + px) * 4
                let alpha = Double(data[i + 3]) / 255
                a += alpha
                if alpha > 0 {
                    r += ColorMath.decodeSRGB(Double(data[i]) / 255 / alpha) * alpha
                    g += ColorMath.decodeSRGB(Double(data[i + 1]) / 255 / alpha) * alpha
                    b += ColorMath.decodeSRGB(Double(data[i + 2]) / 255 / alpha) * alpha
                }
                n += 1
            }
        }
        let meanAlpha = a / n
        let bd = backdrop.linearRGB(in: .displayP3)
        let lin = (r / n + bd.0 * (1 - meanAlpha), g / n + bd.1 * (1 - meanAlpha), b / n + bd.2 * (1 - meanAlpha))
        let color = ColorValue(linearRGB: lin, space: .displayP3)
        return color.isInGamut(.sRGB) ? ColorValue(lab: color.lab, authoredSpace: .sRGB) : color
    }
}
