import Foundation

/// Color-vision deficiency simulation.
///
/// Protanopia, deuteranopia and tritanopia use the severity-1.0 matrices from
/// Machado, Oliveira & Fernandes, "A Physiologically-based Model for
/// Simulation of Color Vision Deficiency", IEEE TVCG 15(6), 2009
/// (https://www.inf.ufrgs.br/~oliveira/pubs_files/CVD_Simulation/CVD_Simulation.html),
/// applied to linear-light sRGB. Partial severities linearly interpolate from
/// the identity, which approximates the paper's per-severity tables.
/// Achromatopsia (rod monochromacy) is approximated by relative luminance.
///
/// These are approximations of *typical* dichromatic perception, not a
/// prediction of what any individual sees.
public enum ColorVisionDeficiency: String, CaseIterable, Codable, Sendable, Identifiable {
    case protanopia
    case deuteranopia
    case tritanopia
    case achromatopsia

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .protanopia: "Protanopia"
        case .deuteranopia: "Deuteranopia"
        case .tritanopia: "Tritanopia"
        case .achromatopsia: "Achromatopsia"
        }
    }

    public var summary: String {
        switch self {
        case .protanopia: "No functioning long-wavelength (red) cones"
        case .deuteranopia: "No functioning medium-wavelength (green) cones"
        case .tritanopia: "No functioning short-wavelength (blue) cones"
        case .achromatopsia: "Little or no color perception"
        }
    }

    static let protanMatrix = ColorMath.Matrix3([
        [0.152286, 1.052583, -0.204868],
        [0.114503, 0.786281, 0.099216],
        [-0.003882, -0.048116, 1.051998],
    ])

    static let deutanMatrix = ColorMath.Matrix3([
        [0.367322, 0.860646, -0.227968],
        [0.280085, 0.672501, 0.047413],
        [-0.011820, 0.042940, 0.968881],
    ])

    static let tritanMatrix = ColorMath.Matrix3([
        [1.255528, -0.076749, -0.178779],
        [-0.078411, 0.930809, 0.147602],
        [0.004733, 0.691367, 0.303900],
    ])

    static let achromaMatrix = ColorMath.Matrix3([
        [0.2126, 0.7152, 0.0722],
        [0.2126, 0.7152, 0.0722],
        [0.2126, 0.7152, 0.0722],
    ])

    var matrix: ColorMath.Matrix3 {
        switch self {
        case .protanopia: Self.protanMatrix
        case .deuteranopia: Self.deutanMatrix
        case .tritanopia: Self.tritanMatrix
        case .achromatopsia: Self.achromaMatrix
        }
    }

    public func simulate(_ color: ColorValue, severity: Double = 1) -> ColorValue {
        let mapped = color.mapped(to: .sRGB)
        let lin = mapped.linearRGB(in: .sRGB)
        let m = severity >= 1 ? matrix : ColorMath.Matrix3.lerp(.identity, matrix, ColorMath.clamp01(severity))
        let out = m.apply((ColorMath.clamp01(lin.0), ColorMath.clamp01(lin.1), ColorMath.clamp01(lin.2)))
        let clamped = (ColorMath.clamp01(out.0), ColorMath.clamp01(out.1), ColorMath.clamp01(out.2))
        return ColorValue(linearRGB: clamped, space: .sRGB, alpha: color.alpha)
    }
}

/// Scores how well a palette's colors stay distinguishable under simulated
/// color-vision deficiencies.
public enum ColorVisionRobustness {
    /// A pair that is distinct in typical vision but collapses under a simulation.
    public struct ConfusedPair: Hashable, Sendable {
        public let first: Int
        public let second: Int
        public let deficiency: ColorVisionDeficiency
        public let normalDistance: Double
        public let simulatedDistance: Double
        public let importance: Double
    }

    public struct Result: Hashable, Sendable {
        /// 0…100; 100 means no pair loses meaningful separation.
        public let score: Double
        public let confusedPairs: [ConfusedPair]
        /// Worst simulated distance per deficiency.
        public let worstDistance: [ColorVisionDeficiency: Double]
    }

    /// ΔEOK below which two swatches are considered confusable.
    public static let confusionThreshold = 0.06

    /// - Parameter importance: optional weight per pair `(i, j)`; defaults to 1.
    ///   Role-aware callers weight pairs such as primary/destructive higher.
    public static func evaluate(_ colors: [ColorValue],
                                deficiencies: [ColorVisionDeficiency] = [.protanopia, .deuteranopia, .tritanopia],
                                importance: ((Int, Int) -> Double)? = nil) -> Result {
        guard colors.count > 1 else { return Result(score: 100, confusedPairs: [], worstDistance: [:]) }
        var confused: [ConfusedPair] = []
        var worst: [ColorVisionDeficiency: Double] = [:]
        var totalWeight = 0.0
        var penalty = 0.0
        let simulated = deficiencies.map { d in colors.map { d.simulate($0) } }
        for i in 0..<colors.count {
            for j in (i + 1)..<colors.count {
                let normal = colors[i].distance(to: colors[j])
                // Pairs that already look alike in typical vision are not a
                // CVD problem; separation scoring handles them.
                guard normal >= confusionThreshold else { continue }
                let weight = importance?(i, j) ?? 1
                for (k, d) in deficiencies.enumerated() {
                    totalWeight += weight
                    let simDistance = simulated[k][i].distance(to: simulated[k][j])
                    worst[d] = min(worst[d] ?? .infinity, simDistance)
                    if simDistance < confusionThreshold {
                        let severity = 1 - simDistance / confusionThreshold
                        penalty += weight * severity
                        confused.append(ConfusedPair(first: i, second: j, deficiency: d,
                                                     normalDistance: normal, simulatedDistance: simDistance,
                                                     importance: weight))
                    }
                }
            }
        }
        let score = totalWeight > 0 ? 100 * (1 - min(1, penalty / max(1, totalWeight * 0.25))) : 100
        confused.sort { ($0.importance * (1 - $0.simulatedDistance)) > ($1.importance * (1 - $1.simulatedDistance)) }
        return Result(score: max(0, score), confusedPairs: confused, worstDistance: worst)
    }
}
