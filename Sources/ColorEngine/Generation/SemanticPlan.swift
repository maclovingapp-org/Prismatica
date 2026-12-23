import Foundation

/// Role-aware generation: a palette is treated as a small constraint graph
/// (text must be readable on backgrounds, brand colors must stay distinct
/// under color-vision simulation, status colors keep conventional hues)
/// instead of a row of unrelated swatches.
public struct SemanticPlan: Sendable {
    public enum HueSource: Sendable, Hashable {
        /// Follow the template anchor at `anchor`, plus a fixed offset.
        case template(anchor: Int, offset: Double)
        /// A conventional hue region (status colors).
        case fixed(center: Double, halfWidth: Double)
    }

    public struct RoleEnvelope: Sendable, Hashable {
        public var lightness: ClosedRange<Double>
        /// Fraction of max in-gamut chroma (for chromatic roles).
        public var chromaFraction: ClosedRange<Double>
        /// Absolute chroma cap (neutral roles are tinted, never colored).
        public var maxChroma: Double?
        public var hue: HueSource
    }

    public enum Constraint: Sendable, Hashable {
        case contrast(foreground: Int, background: Int, minimum: Double)
        /// At least one of `candidates` reaches `minimum` against `surface`
        /// (e.g. a label color exists for a primary button).
        case readableOn(surface: Int, candidates: [Int], minimum: Double)
        case distinct(Int, Int, normal: Double, simulated: Double?)
        case hue(Int, center: Double, halfWidth: Double)
        case lightnessGap(Int, Int, range: ClosedRange<Double>)

        var weight: Double {
            switch self {
            case .contrast(_, _, let m): m >= 4.5 ? 3 : 2
            case .readableOn: 1.5
            case .distinct(_, _, _, let sim): sim == nil ? 1 : 2
            case .hue: 1.5
            case .lightnessGap: 1
            }
        }
    }

    public let roles: [SemanticRole]
    public let isDark: Bool
    public let envelopes: [RoleEnvelope]
    public let constraints: [Constraint]

    /// Positions whose hue should follow the harmony template.
    public var brandPositions: [Int] {
        roles.indices.filter { [.primary, .secondary, .accent].contains(roles[$0]) }
    }

    public func index(of role: SemanticRole) -> Int? { roles.firstIndex(of: role) }

    public init(roles: [SemanticRole], theme: SemanticTheme, style: StyleProfile,
                textThreshold: Contrast.Threshold, locked: [Int: ColorValue], anchorCount: Int) {
        self.roles = roles
        let resolvedDark: Bool
        switch theme {
        case .light: resolvedDark = false
        case .dark: resolvedDark = true
        case .automatic:
            if let bg = roles.firstIndex(of: .background), let lockedBG = locked[bg] {
                resolvedDark = lockedBG.oklch.l < 0.5
            } else {
                resolvedDark = style == .dark || style == .neon
            }
        }
        isDark = resolvedDark

        let chromaScale: Double = switch style {
        case .muted, .earthy: 0.6
        case .pastel, .light: 0.75
        case .vivid, .neon: 1.15
        default: 1.0
        }
        func frac(_ r: ClosedRange<Double>) -> ClosedRange<Double> {
            let lo = min(1, r.lowerBound * chromaScale), hi = min(1, r.upperBound * chromaScale)
            return lo...max(lo, hi)
        }
        let secondaryHue: HueSource = anchorCount >= 3 ? .template(anchor: 1, offset: 0)
            : anchorCount == 2 ? .template(anchor: 0, offset: 32) : .template(anchor: 0, offset: 0)
        let accentHue: HueSource = anchorCount >= 3 ? .template(anchor: 2, offset: 0)
            : anchorCount == 2 ? .template(anchor: 1, offset: 0) : .template(anchor: 0, offset: 0)

        envelopes = roles.map { role in
            let d = resolvedDark
            switch role {
            case .background:
                return RoleEnvelope(lightness: d ? 0.14...0.2 : 0.955...0.99, chromaFraction: 0...0.3, maxChroma: 0.018, hue: .template(anchor: 0, offset: 0))
            case .surface:
                return RoleEnvelope(lightness: d ? 0.2...0.27 : 0.91...0.965, chromaFraction: 0...0.3, maxChroma: 0.022, hue: .template(anchor: 0, offset: 0))
            case .border:
                return RoleEnvelope(lightness: d ? 0.32...0.4 : 0.8...0.88, chromaFraction: 0...0.3, maxChroma: 0.025, hue: .template(anchor: 0, offset: 0))
            case .mutedText:
                return RoleEnvelope(lightness: d ? 0.68...0.76 : 0.42...0.52, chromaFraction: 0...0.3, maxChroma: 0.04, hue: .template(anchor: 0, offset: 0))
            case .text:
                return RoleEnvelope(lightness: d ? 0.92...0.97 : 0.14...0.3, chromaFraction: 0...0.3, maxChroma: 0.035, hue: .template(anchor: 0, offset: 0))
            case .primary:
                return RoleEnvelope(lightness: d ? 0.62...0.76 : 0.42...0.6, chromaFraction: frac(0.6...0.95), maxChroma: nil, hue: .template(anchor: 0, offset: 0))
            case .secondary:
                return RoleEnvelope(lightness: d ? 0.55...0.75 : 0.35...0.65, chromaFraction: frac(0.3...0.75), maxChroma: nil, hue: secondaryHue)
            case .accent:
                return RoleEnvelope(lightness: d ? 0.7...0.85 : 0.55...0.72, chromaFraction: frac(0.7...1.0), maxChroma: nil, hue: accentHue)
            case .success:
                return RoleEnvelope(lightness: d ? 0.68...0.78 : 0.48...0.6, chromaFraction: frac(0.6...0.9), maxChroma: nil, hue: .fixed(center: 148, halfWidth: 14))
            case .warning:
                return RoleEnvelope(lightness: d ? 0.78...0.86 : 0.62...0.72, chromaFraction: frac(0.75...1.0), maxChroma: nil, hue: .fixed(center: 70, halfWidth: 10))
            case .destructive:
                return RoleEnvelope(lightness: d ? 0.62...0.72 : 0.5...0.6, chromaFraction: frac(0.7...0.95), maxChroma: nil, hue: .fixed(center: 27, halfWidth: 8))
            case .info:
                return RoleEnvelope(lightness: d ? 0.66...0.76 : 0.5...0.6, chromaFraction: frac(0.55...0.85), maxChroma: nil, hue: .fixed(center: 245, halfWidth: 14))
            }
        }

        var cs: [Constraint] = []
        let idx: (SemanticRole) -> Int? = { roles.firstIndex(of: $0) }
        let text = textThreshold.ratio
        if let bg = idx(.background) {
            if let t = idx(.text) { cs.append(.contrast(foreground: t, background: bg, minimum: text)) }
            if let m = idx(.mutedText) { cs.append(.contrast(foreground: m, background: bg, minimum: 4.5)) }
            for role in [SemanticRole.primary, .secondary, .accent, .success, .warning, .destructive, .info] {
                if let i = idx(role) { cs.append(.contrast(foreground: i, background: bg, minimum: 3)) }
            }
            if let b = idx(.border) { cs.append(.contrast(foreground: b, background: bg, minimum: 1.3)) }
            if let s = idx(.surface) { cs.append(.lightnessGap(bg, s, range: 0.015...0.09)) }
            if let p = idx(.primary) {
                let labels = [idx(.background), idx(.text)].compactMap { $0 }
                cs.append(.readableOn(surface: p, candidates: labels, minimum: 4.5))
            }
        }
        if let s = idx(.surface), let t = idx(.text) {
            cs.append(.contrast(foreground: t, background: s, minimum: text))
        }
        let brand = [idx(.primary), idx(.secondary), idx(.accent)].compactMap { $0 }
        for i in 0..<brand.count {
            for j in (i + 1)..<brand.count {
                cs.append(.distinct(brand[i], brand[j], normal: 0.1, simulated: ColorVisionRobustness.confusionThreshold))
            }
        }
        if let s = idx(.success), let d = idx(.destructive) {
            cs.append(.distinct(s, d, normal: 0.1, simulated: nil))
        }
        for (role, center, width) in [(SemanticRole.success, 148.0, 32.0), (.warning, 72, 26), (.destructive, 27, 20), (.info, 245, 32)] {
            if let i = idx(role) { cs.append(.hue(i, center: center, halfWidth: width)) }
        }
        constraints = cs
    }

    // MARK: Evaluation

    public func evaluate(_ colors: [ColorValue]) -> (score: Double, outcomes: [ConstraintOutcome]) {
        var weighted = 0.0, total = 0.0
        var outcomes: [ConstraintOutcome] = []
        for c in constraints {
            let (partial, ok, summary, measured) = check(c, colors)
            weighted += c.weight * partial
            total += c.weight
            outcomes.append(ConstraintOutcome(summary: summary, satisfied: ok, measured: measured))
        }
        return (total > 0 ? weighted / total : 1, outcomes)
    }

    /// Fast score-only evaluation used inside the optimizer.
    func score(_ colors: [ColorValue]) -> Double {
        var weighted = 0.0, total = 0.0
        for c in constraints {
            weighted += c.weight * check(c, colors).partial
            total += c.weight
        }
        return total > 0 ? weighted / total : 1
    }

    private func name(_ i: Int) -> String { roles[i].displayName }

    private func check(_ c: Constraint, _ colors: [ColorValue]) -> (partial: Double, ok: Bool, summary: String, measured: String) {
        switch c {
        case let .contrast(fg, bg, minimum):
            let r = Contrast.ratio(colors[fg], colors[bg])
            let ok = r >= minimum
            return (ok ? 1 : 0.8 * (r - 1) / (minimum - 1), ok,
                    "\(name(fg)) on \(name(bg)) ≥ \(format(minimum)):1", "\(format(r)):1")
        case let .readableOn(surface, candidates, minimum):
            let best = candidates.map { Contrast.ratio(colors[$0], colors[surface]) }.max() ?? 1
            let ok = best >= minimum
            return (ok ? 1 : 0.8 * (best - 1) / (minimum - 1), ok,
                    "A label color reaches \(format(minimum)):1 on \(name(surface))", "best \(format(best)):1")
        case let .distinct(a, b, normal, simulated):
            let d = colors[a].distance(to: colors[b])
            var worst = d
            if let simulated {
                for cvd in [ColorVisionDeficiency.protanopia, .deuteranopia, .tritanopia] {
                    worst = min(worst, cvd.simulate(colors[a]).distance(to: cvd.simulate(colors[b])))
                }
                let ok = d >= normal && worst >= simulated
                let partial = ok ? 1 : 0.8 * min(d / normal, worst / simulated)
                return (partial, ok, "\(name(a)) and \(name(b)) stay distinct (incl. CVD)",
                        String(format: "ΔE %.3f, worst simulated %.3f", d, worst))
            }
            let ok = d >= normal
            return (ok ? 1 : 0.8 * d / normal, ok, "\(name(a)) and \(name(b)) are distinct", String(format: "ΔE %.3f", d))
        case let .hue(i, center, halfWidth):
            let lch = colors[i].oklch
            let dist = ColorMath.hueDistance(lch.h, center)
            let ok = !lch.isNearNeutral && dist <= halfWidth
            let partial = ok ? 1 : 0.8 * max(0, 1 - (dist - halfWidth) / 60)
            return (partial, ok, "\(name(i)) keeps a conventional hue", String(format: "%.0f° (target %.0f°±%.0f°)", lch.h, center, halfWidth))
        case let .lightnessGap(a, b, range):
            let gap = abs(colors[a].oklch.l - colors[b].oklch.l)
            let ok = range.contains(gap)
            let miss = gap < range.lowerBound ? range.lowerBound - gap : gap - range.upperBound
            return (ok ? 1 : 0.8 * max(0, 1 - miss / 0.1), ok,
                    "\(name(b)) sits just off \(name(a))", String(format: "ΔL %.3f (want %.3f–%.3f)", gap, range.lowerBound, range.upperBound))
        }
    }

    private func format(_ v: Double) -> String { String(format: "%.2f", v) }
}
