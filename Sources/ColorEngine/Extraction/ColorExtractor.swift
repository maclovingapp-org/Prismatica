import Foundation

/// One perceptual sample of an image, already converted to OKLab.
public struct PixelSample: Sendable, Hashable {
    public var lab: OKLab
    /// Saliency × opacity weight (≥ 0).
    public var weight: Double
    /// Normalized position (0…1, origin top-left).
    public var x: Double
    public var y: Double

    public init(lab: OKLab, weight: Double, x: Double, y: Double) {
        self.lab = lab; self.weight = weight; self.x = x; self.y = y
    }
}

public struct ExtractionOptions: Codable, Hashable, Sendable {
    public static let minimumCount = 2
    public static let maximumCount = 20

    /// Number of colors to return (2…20).
    public var count: Int = 5
    /// 0 = population decides; 1 = strongly damp very large regions so a
    /// dominant background cannot crowd out accents.
    public var backgroundSuppression: Double = 0.6
    /// −1…1: soften or intensify chroma of the selected representatives.
    public var chromaAdjustment: Double = 0
    /// 0…1: stretch lightness of the selected set around its mean.
    public var contrastAdjustment: Double = 0
    /// 0…1: preference for separated colors over population coverage.
    public var separationPreference: Double = 0.5
    /// Target gamut for the returned colors.
    public var gamut: RGBSpace = .sRGB
    /// Clusters closer than this ΔEOK are merged.
    public var mergeDistance: Double = 0.035
    /// Clusters below this share of total weight are treated as noise.
    public var noiseShare: Double = 0.004
    public var seed: UInt64 = 0x5052_4953_4D41 // "PRISMA"

    public init() {}
}

public struct ExtractedColor: Sendable, Hashable, Identifiable {
    public var id: Int
    public var color: ColorValue
    /// Share of (weighted) image area represented by the cluster, 0…1.
    public var population: Double
    /// Normalized location of the representative pixel; nil if synthesized.
    public var position: (x: Double, y: Double)?

    public static func == (lhs: ExtractedColor, rhs: ExtractedColor) -> Bool {
        lhs.id == rhs.id && lhs.color == rhs.color && lhs.population == rhs.population
            && lhs.position?.x == rhs.position?.x && lhs.position?.y == rhs.position?.y
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(color)
    }
}

public struct ExtractionResult: Sendable, Hashable {
    /// Selected palette, most important first.
    public var colors: [ExtractedColor]
    /// All clusters after merging and noise removal (candidate strip).
    public var candidates: [ExtractedColor]
}

/// Perceptual palette extraction.
///
/// 1. Samples are binned on a fine OKLab grid (fast, order-independent).
/// 2. Weighted k-means++ (seeded, deterministic) over-clusters the bins.
/// 3. Clusters closer than `mergeDistance` merge; noise clusters drop out.
/// 4. Each cluster is represented by its medoid bin — a color that actually
///    occurs in the image — rather than a muddy average.
/// 5. A greedy subset selection balances damped population (so a giant
///    background cannot erase accents), chroma salience and separation.
public enum ColorExtractor {
    struct Bin {
        var lab: OKLab
        var weight: Double
        var x: Double
        var y: Double
    }

    public static func extract(samples: [PixelSample], options: ExtractionOptions,
                               pinned: [ColorValue] = [], excluded: [ColorValue] = [],
                               isCancelled: @Sendable () -> Bool = { false }) throws -> ExtractionResult {
        let bins = binSamples(samples)
        guard !bins.isEmpty else {
            let pinnedOnly = pinned.enumerated().map { ExtractedColor(id: 10_000 + $0.offset, color: $0.element, population: 0, position: nil) }
            return ExtractionResult(colors: pinnedOnly, candidates: pinnedOnly)
        }
        if isCancelled() { throw CancellationError() }

        let k = min(bins.count, max(options.count * 3, 16), 64)
        var clusters = kMeans(bins: bins, k: k, seed: options.seed)
        if isCancelled() { throw CancellationError() }
        clusters = merge(clusters, distance: options.mergeDistance)

        let totalWeight = clusters.reduce(0) { $0 + $1.weight }
        guard totalWeight > 0 else { return ExtractionResult(colors: [], candidates: []) }
        clusters = clusters.filter { $0.weight / totalWeight >= options.noiseShare || $0.lab.lch.c > 0.12 }
        clusters.removeAll { c in excluded.contains { $0.lab.distance(to: c.lab) < 0.03 } }
        clusters.sort { $0.weight > $1.weight }

        let candidates: [ExtractedColor] = clusters.enumerated().map { i, c in
            ExtractedColor(id: i, color: finalize(c.lab, options: options, mean: nil), population: c.weight / totalWeight,
                           position: (c.x, c.y))
        }

        // Greedy selection. Each pick maximizes
        //   damped population × chroma salience × hue-family novelty
        //   × neutral crowding × separation from what is already chosen,
        // so a large background, a sky gradient or a column of grays cannot
        // crowd out small but meaningful accents.
        var chosen: [Int] = []
        var chosenLabs: [OKLab] = pinned.map(\.lab)
        var chosenFamilies = Set(pinned.map { HueFamily.classify($0) })
        var chosenNeutrals = pinned.filter { $0.oklch.c < 0.035 }.count
        let target = max(0, options.count - pinned.count)
        let sepWeight = 0.3 + 0.7 * ColorMath.clamp01(options.separationPreference)
        let gamma = 1 - 0.6 * ColorMath.clamp01(options.backgroundSuppression)
        while chosen.count < target {
            var bestIndex = -1
            var bestScore = -Double.infinity
            for (i, c) in clusters.enumerated() where !chosen.contains(i) {
                // A cluster that duplicates a pinned (or already chosen) color
                // would just repeat it.
                if chosenLabs.contains(where: { $0.distance(to: c.lab) < options.mergeDistance }) { continue }
                let share = c.weight / totalWeight
                var importance = pow(share, gamma)
                if share > 0.3 { importance *= 1 - 0.5 * options.backgroundSuppression * (share - 0.3) / 0.7 }
                let chroma = c.lab.lch.c
                importance *= 1 + 3 * min(chroma, 0.25)
                let family = HueFamily.classify(ColorValue(lab: c.lab))
                if family == .neutral {
                    if chosenNeutrals >= 2 { importance *= pow(0.6, Double(chosenNeutrals - 1)) }
                } else if !chosenFamilies.contains(family) {
                    importance *= 1.8
                }
                let nearest = chosenLabs.map { $0.distance(to: c.lab) }.min() ?? 1
                let separation = ColorMath.smoothstep(0.03, 0.18, nearest)
                let score = importance * (1 - sepWeight + sepWeight * separation)
                if score > bestScore { bestScore = score; bestIndex = i }
            }
            guard bestIndex >= 0 else { break }
            chosen.append(bestIndex)
            chosenLabs.append(clusters[bestIndex].lab)
            let family = HueFamily.classify(ColorValue(lab: clusters[bestIndex].lab))
            chosenFamilies.insert(family)
            if family == .neutral { chosenNeutrals += 1 }
        }

        var selected: [ExtractedColor] = pinned.enumerated().map {
            ExtractedColor(id: 10_000 + $0.offset, color: $0.element, population: 0, position: nil)
        }
        selected += chosen.map { candidates[$0] }

        // Not enough distinct clusters (flat or monochrome images): fill by
        // interpolating between the lightest and darkest selections.
        if selected.count < options.count, selected.count >= 1 {
            let sortedByL = selected.sorted { $0.color.lab.l < $1.color.lab.l }
            let dark = sortedByL.first?.color ?? .black
            let light = sortedByL.last?.color ?? .white
            let lo = dark.lab.l < 0.25 ? dark : GradientInterpolator.interpolate(dark, .black, t: 0.5, space: .oklab)
            let hi = light.lab.l > 0.85 ? light : GradientInterpolator.interpolate(light, .white, t: 0.5, space: .oklab)
            // Evenly spaced stops, refined in rounds with a shrinking minimum
            // distance, so even two-color images can fill 20 slots.
            var synthetic = 0
            var minimumDistance = 0.03
            var steps = max(3, options.count)
            while selected.count < options.count && synthetic < 400 {
                for k in 0..<steps where selected.count < options.count {
                    let c = GradientInterpolator.interpolate(lo, hi, t: Double(k) / Double(steps - 1), space: .oklab, gamut: options.gamut)
                    synthetic += 1
                    if !selected.contains(where: { $0.color.distance(to: c) < minimumDistance }) {
                        selected.append(ExtractedColor(id: 20_000 + synthetic, color: c, population: 0, position: nil))
                    }
                }
                minimumDistance *= 0.6
                steps = steps * 2 - 1
            }
        }

        // Style/contrast tuning on the final set.
        let meanL = selected.map(\.color.lab.l).reduce(0, +) / Double(max(1, selected.count))
        for i in selected.indices where selected[i].id < 10_000 {
            selected[i].color = finalize(selected[i].color.lab, options: options, mean: meanL)
        }
        return ExtractionResult(colors: selected, candidates: candidates)
    }

    private static func finalize(_ lab: OKLab, options: ExtractionOptions, mean: Double?) -> ColorValue {
        var lch = lab.lch
        if let mean {
            lch.c *= 1 + 0.6 * ColorMath.clamp(options.chromaAdjustment, -1, 1)
            lch.l = ColorMath.clamp01(mean + (lch.l - mean) * (1 + 0.8 * ColorMath.clamp01(options.contrastAdjustment)))
        }
        let color = ColorValue(oklch: lch, authoredSpace: options.gamut)
        return GamutMapper.map(color, to: options.gamut)
    }

    // MARK: Binning

    static func binSamples(_ samples: [PixelSample]) -> [Bin] {
        // 48 lightness × 40 × 40 a/b cells across ±0.4.
        var table: [Int: (sumL: Double, sumA: Double, sumB: Double, w: Double, x: Double, y: Double, bestW: Double)] = [:]
        for s in samples where s.weight > 0 && s.weight.isFinite && s.lab.l.isFinite && s.lab.a.isFinite && s.lab.b.isFinite {
            let li = min(47, max(0, Int(s.lab.l * 48)))
            let ai = min(39, max(0, Int((s.lab.a + 0.4) / 0.8 * 40)))
            let bi = min(39, max(0, Int((s.lab.b + 0.4) / 0.8 * 40)))
            let key = (li * 40 + ai) * 40 + bi
            var entry = table[key] ?? (0, 0, 0, 0, s.x, s.y, 0)
            entry.sumL += s.lab.l * s.weight
            entry.sumA += s.lab.a * s.weight
            entry.sumB += s.lab.b * s.weight
            entry.w += s.weight
            if s.weight > entry.bestW { entry.bestW = s.weight; entry.x = s.x; entry.y = s.y }
            table[key] = entry
        }
        // Sorted keys: dictionary order is randomized per process.
        return table.keys.sorted().compactMap { key in
            guard let e = table[key], e.w > 0 else { return nil }
            return Bin(lab: OKLab(l: e.sumL / e.w, a: e.sumA / e.w, b: e.sumB / e.w), weight: e.w, x: e.x, y: e.y)
        }
    }

    // MARK: Clustering

    struct Cluster {
        var lab: OKLab
        var weight: Double
        var x: Double
        var y: Double
    }

    static func kMeans(bins: [Bin], k: Int, seed: UInt64, iterations: Int = 16) -> [Cluster] {
        var rng = SeededGenerator(seed: seed)
        // k-means++ initialisation, weighted by bin weight.
        var centers: [OKLab] = []
        let heaviest = bins.indices.max { bins[$0].weight < bins[$1].weight } ?? 0
        centers.append(bins[heaviest].lab)
        var dist = bins.map { $0.lab.distance(to: centers[0]) }
        while centers.count < k {
            let weights = bins.indices.map { bins[$0].weight * dist[$0] * dist[$0] }
            if weights.reduce(0, +) <= 1e-12 { break }
            let pick = rng.weightedIndex(weights)
            centers.append(bins[pick].lab)
            for i in bins.indices { dist[i] = min(dist[i], bins[i].lab.distance(to: bins[pick].lab)) }
        }
        var assignment = [Int](repeating: 0, count: bins.count)
        for _ in 0..<iterations {
            var changed = false
            for i in bins.indices {
                var best = 0
                var bestD = Double.infinity
                for (c, center) in centers.enumerated() {
                    let d = bins[i].lab.distance(to: center)
                    if d < bestD { bestD = d; best = c }
                }
                if assignment[i] != best { assignment[i] = best; changed = true }
            }
            var sums = [(Double, Double, Double, Double)](repeating: (0, 0, 0, 0), count: centers.count)
            for i in bins.indices {
                let w = bins[i].weight
                sums[assignment[i]].0 += bins[i].lab.l * w
                sums[assignment[i]].1 += bins[i].lab.a * w
                sums[assignment[i]].2 += bins[i].lab.b * w
                sums[assignment[i]].3 += w
            }
            for c in centers.indices where sums[c].3 > 0 {
                centers[c] = OKLab(l: sums[c].0 / sums[c].3, a: sums[c].1 / sums[c].3, b: sums[c].2 / sums[c].3)
            }
            if !changed { break }
        }
        // Medoid representatives: the heaviest bin closest to each centroid.
        var clusters: [Cluster] = []
        for c in centers.indices {
            let members = bins.indices.filter { assignment[$0] == c }
            guard !members.isEmpty else { continue }
            let weight = members.reduce(0) { $0 + bins[$1].weight }
            let medoid = members.min { a, b in
                let da = bins[a].lab.distance(to: centers[c]) / (0.5 + bins[a].weight / weight)
                let db = bins[b].lab.distance(to: centers[c]) / (0.5 + bins[b].weight / weight)
                return da < db
            } ?? members[0]
            clusters.append(Cluster(lab: bins[medoid].lab, weight: weight, x: bins[medoid].x, y: bins[medoid].y))
        }
        return clusters
    }

    static func merge(_ input: [Cluster], distance: Double) -> [Cluster] {
        var clusters = input.sorted { $0.weight > $1.weight }
        var merged = true
        while merged {
            merged = false
            outer: for i in clusters.indices {
                for j in clusters.indices where j > i {
                    if clusters[i].lab.distance(to: clusters[j].lab) < distance {
                        // Keep the heavier cluster's representative color.
                        clusters[i].weight += clusters[j].weight
                        clusters.remove(at: j)
                        merged = true
                        break outer
                    }
                }
            }
        }
        return clusters
    }
}
