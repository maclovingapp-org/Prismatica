import Foundation
import Testing
import ColorEngine

/// Rebuilds the plan the generator used for `request` so outcomes can be
/// verified independently of the generator's own bookkeeping.
func semanticPlan(for request: GenerationRequest) -> SemanticPlan? {
    guard let roles = request.roles else { return nil }
    let anchors = request.harmony.templates(custom: request.customHarmony).first?.anchors.count ?? 1
    return SemanticPlan(roles: roles, theme: request.semanticTheme, style: request.style,
                        textThreshold: request.textContrast, locked: request.locked, anchorCount: anchors)
}

/// Independently re-measures one constraint with public APIs only.
func independentlySatisfied(_ constraint: SemanticPlan.Constraint, colors: [ColorValue]) -> Bool {
    switch constraint {
    case let .contrast(fg, bg, minimum):
        return Contrast.ratio(colors[fg], colors[bg]) >= minimum
    case let .readableOn(surface, candidates, minimum):
        return candidates.contains { Contrast.ratio(colors[$0], colors[surface]) >= minimum }
    case let .distinct(a, b, normal, simulated):
        guard colors[a].distance(to: colors[b]) >= normal else { return false }
        guard let simulated else { return true }
        return [ColorVisionDeficiency.protanopia, .deuteranopia, .tritanopia].allSatisfy {
            $0.simulate(colors[a]).distance(to: $0.simulate(colors[b])) >= simulated
        }
    case let .hue(i, center, halfWidth):
        let lch = colors[i].oklch
        return !lch.isNearNeutral && ColorMath.hueDistance(lch.h, center) <= halfWidth
    case let .lightnessGap(a, b, range):
        return range.contains(abs(colors[a].oklch.l - colors[b].oklch.l))
    }
}

@Suite("Semantic generation")
struct SemanticGenerationTests {
    let generator = PaletteGenerator()

    @Test("Default roles are prioritized and presented in a stable order")
    func defaultRoles() {
        #expect(SemanticRole.defaultRoles(forSize: 2) == [.background, .text])
        #expect(SemanticRole.defaultRoles(forSize: 3) == [.background, .text, .primary])
        #expect(SemanticRole.defaultRoles(forSize: 5) == [.background, .surface, .text, .primary, .accent])
        #expect(SemanticRole.defaultRoles(forSize: 12).count == 12)
        #expect(Set(SemanticRole.defaultRoles(forSize: 12)) == Set(SemanticRole.allCases))
        // Beyond the twelve distinct roles, extra positions reuse roles as variants.
        let twenty = SemanticRole.defaultRoles(forSize: 20)
        #expect(twenty.count == 20 && Array(twenty.prefix(12)) == SemanticRole.defaultRoles(forSize: 12))
        #expect(SemanticRole.defaultRoles(forSize: 0).isEmpty)
        for size in 1...12 {
            let roles = SemanticRole.defaultRoles(forSize: size)
            #expect(roles.count == size && Set(roles).count == size)
        }
    }

    @Test("Diagnostics outcomes match independent measurement, and text is readable", arguments: Array(3...12))
    func outcomesAreHonest(size: Int) throws {
        var textFailures: [String] = []
        for seedIndex in 0..<4 {
            let seed = UInt64(size * 100 + seedIndex)
            let theme = SemanticTheme.allCases[seedIndex % SemanticTheme.allCases.count]
            let threshold: Contrast.Threshold = [.aaNormal, .aaa, .aaLarge, .aaNormal][seedIndex]
            let style = StyleProfile.allCases[(size + seedIndex) % StyleProfile.allCases.count]
            let request = GenerationRequest(size: size, style: style, roles: SemanticRole.defaultRoles(forSize: size),
                                            semanticTheme: theme, textContrast: threshold, seed: seed)
            let result = try generator.generate(request)
            expectWellFormed(result, for: request)
            let plan = try #require(semanticPlan(for: request))
            let outcomes = result.diagnostics.constraints
            try #require(outcomes.count == plan.constraints.count)
            for (constraint, outcome) in zip(plan.constraints, outcomes) {
                let measured = independentlySatisfied(constraint, colors: result.colors)
                // Never claim satisfied when the measurement fails, and vice versa.
                #expect(outcome.satisfied == measured, "\(outcome.summary): claimed \(outcome.satisfied), measured \(measured) (\(outcome.measured))")
            }
            #expect(result.diagnostics.unsatisfiedConstraints == outcomes.filter { !$0.satisfied })
            // Text on background: the key readability guarantee.
            if let bg = plan.index(of: .background), let text = plan.index(of: .text) {
                let ratio = Contrast.ratio(result.colors[text], result.colors[bg])
                let outcome = outcomes.first { $0.summary.hasPrefix("Text on Background") }
                #expect(outcome != nil)
                if outcome?.satisfied == true {
                    #expect(ratio >= threshold.ratio)
                }
                if ratio < threshold.ratio { textFailures.append("seed \(seed): \(ratio)") }
                // Background and text sit on opposite ends of the lightness scale.
                #expect(abs(result.colors[text].oklch.l - result.colors[bg].oklch.l) > 0.4)
            }
        }
        // Text and background are both free, so readability must always be reached.
        #expect(textFailures.isEmpty, "text/background below threshold: \(textFailures)")
    }

    @Test("Semantic palettes mostly satisfy their plan")
    func satisfactionRate() throws {
        var satisfied = 0, total = 0
        var failures: [String: Int] = [:]
        for seed in UInt64(0)..<16 {
            let size = 5 + Int(seed % 8)
            let request = GenerationRequest(size: size, roles: SemanticRole.defaultRoles(forSize: size), seed: seed)
            let result = try generator.generate(request)
            for outcome in result.diagnostics.constraints {
                total += 1
                if outcome.satisfied { satisfied += 1 } else {
                    let key = outcome.summary
                    failures[key, default: 0] += 1
                }
            }
        }
        let rate = Double(satisfied) / Double(total)
        print(String(format: "SEMANTIC satisfaction %.1f%% (%d/%d); failures: %@", rate * 100, satisfied, total,
                     failures.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) ×\($0.value)" }.joined(separator: "; ")))
        #expect(rate > 0.9)
    }

    @Test("Dark theme puts light text on a dark background")
    func darkTheme() throws {
        let roles: [SemanticRole] = [.background, .surface, .text, .mutedText, .primary]
        let result = try generator.generate(GenerationRequest(size: 5, roles: roles, semanticTheme: .dark, seed: 31))
        #expect(result.colors[0].oklch.l < 0.3)
        #expect(result.colors[2].oklch.l > 0.85)
        #expect(Contrast.ratio(result.colors[2], result.colors[0]) >= 4.5)
        // A locked dark background resolves the automatic theme to dark.
        let locked = GenerationRequest(size: 5, locked: [0: hex("#101418")], roles: roles, seed: 31)
        let auto = try generator.generate(locked)
        #expect(auto.colors[0] == hex("#101418"))
        #expect(auto.colors[2].oklch.l > 0.85)
        #expect(semanticPlan(for: locked)?.isDark == true)
        #expect(semanticPlan(for: GenerationRequest(size: 5, roles: roles, seed: 1))?.isDark == false)
        #expect(semanticPlan(for: GenerationRequest(size: 5, style: .neon, roles: roles, seed: 1))?.isDark == true)
    }

    @Test("A locked background with an unlocked text color gets repaired text")
    func repairAgainstLockedBackground() throws {
        let roles: [SemanticRole] = [.background, .text, .primary]
        for bg in ["#F2E8CF", "#3A3A3A", "#8C8C8C", "#1E88E5"] {
            let request = GenerationRequest(size: 3, locked: [0: hex(bg)], roles: roles, textContrast: .aaNormal, seed: 8)
            let result = try generator.generate(request)
            let ratio = Contrast.ratio(result.colors[1], result.colors[0])
            let outcome = try #require(result.diagnostics.constraints.first { $0.summary.hasPrefix("Text on Background") })
            let feasible = max(Contrast.ratio(.white, hex(bg)), Contrast.ratio(.black, hex(bg))) >= 4.5
            #expect(outcome.satisfied == (ratio >= 4.5))
            if feasible { #expect(ratio >= 4.5, "\(bg): \(ratio)") }
        }
    }

    @Test("Unsatisfiable constraints are reported, not hidden")
    func unsatisfiableReported() throws {
        let roles: [SemanticRole] = [.background, .text, .primary, .accent]
        let request = GenerationRequest(size: 4, locked: [0: hex("#777777"), 1: hex("#888888")], roles: roles, seed: 1)
        let result = try generator.generate(request)
        #expect(result.colors[0] == hex("#777777") && result.colors[1] == hex("#888888"))
        let unsatisfied = result.diagnostics.unsatisfiedConstraints
        let textOutcome = try #require(unsatisfied.first { $0.summary.hasPrefix("Text on Background") })
        #expect(!textOutcome.satisfied)
        #expect(textOutcome.measured.hasPrefix("1."))
        #expect(result.diagnostics.debugDescription.contains("[FAIL] Text on Background"))

        // Locked brand colors that collapse under deuteranopia are reported too.
        let brandRoles: [SemanticRole] = [.background, .text, .primary, .secondary]
        let brand = GenerationRequest(size: 4, locked: [2: hex("#D62728"), 3: hex("#2CA02C")], roles: brandRoles, seed: 2)
        let brandResult = try generator.generate(brand)
        #expect(brandResult.diagnostics.unsatisfiedConstraints.contains { $0.summary.contains("Primary and Secondary stay distinct") })
    }

    @Test("Status roles keep conventional hues")
    func statusHues() throws {
        let roles: [SemanticRole] = [.background, .text, .primary, .success, .warning, .destructive, .info]
        var hits = 0, total = 0
        for seed in UInt64(0)..<6 {
            let result = try generator.generate(GenerationRequest(size: roles.count, roles: roles, seed: seed))
            for (role, center, width) in [(3, 148.0, 32.0), (4, 72.0, 26.0), (5, 27.0, 20.0), (6, 245.0, 32.0)] {
                total += 1
                if ColorMath.hueDistance(result.colors[role].oklch.h, center) <= width { hits += 1 }
            }
            #expect(result.colors[5].distance(to: result.colors[3]) >= 0.1)
        }
        #expect(hits == total)
    }

    @Test("SemanticPlan evaluation on hand-built colors")
    func planEvaluation() {
        let roles: [SemanticRole] = [.background, .text, .primary]
        let plan = SemanticPlan(roles: roles, theme: .light, style: .balanced, textThreshold: .aaNormal, locked: [:], anchorCount: 3)
        #expect(!plan.isDark)
        #expect(plan.brandPositions == [2])
        let good = plan.evaluate([.white, hex("#1A1A1A"), hex("#1E63C4")])
        #expect(good.score == 1)
        #expect(good.outcomes.allSatisfy { $0.satisfied })
        let bad = plan.evaluate([.white, hex("#EEEEEE"), hex("#FAFAFA")])
        #expect(bad.score < 0.5)
        #expect(bad.outcomes.contains { !$0.satisfied && $0.summary.hasPrefix("Text on Background") })
    }
}
