import Testing
import SwiftUI
import AppKit
import ColorEngine
import PrismaticaCore
@testable import Prismatica

/// Rules for the shared motion tokens (see `DesignSystem/Motion.swift`).
@MainActor
struct MotionTokenTests {
    @Test func everyTokenIsCriticallyDampedExceptDragFollowingReorder() {
        for token in Motion.Token.allCases {
            let animation = Motion.animation(token, reduceMotion: false)
            if token == .reorder {
                #expect(animation == .snappy(duration: token.duration))
            } else {
                #expect(animation == .smooth(duration: token.duration), "\(token) must not overshoot: it is tap or hover driven")
            }
        }
    }

    @Test func durationsStayInTheResponsiveRange() {
        for token in Motion.Token.allCases {
            #expect(token.duration >= 0.15 && token.duration <= 0.4, "\(token) at \(token.duration)s")
        }
        // Hover must answer faster than anything it reveals.
        #expect(Motion.Token.hover.duration < Motion.Token.selection.duration)
        #expect(Motion.Token.selection.duration <= Motion.Token.panel.duration)
    }

    @Test func reduceMotionSubstitutesAShortEaseRatherThanRemoving() {
        for token in Motion.Token.allCases {
            #expect(Motion.animation(token, reduceMotion: true) == .easeOut(duration: Motion.reducedDuration))
        }
        #expect(Motion.reducedDuration <= 0.2)
    }

    @Test func pressNudgeIsSmallAndDroppedUnderReduceMotion() {
        let scale = Motion.pressedScale(reduceMotion: false)
        #expect(scale < 1 && scale >= 0.9)
        #expect(Motion.pressedScale(reduceMotion: true) == 1)
    }
}

/// Rapid and interrupted interactions must leave the model consistent:
/// springs retarget, so the only thing that can go wrong is state.
@MainActor
struct InterruptedInteractionTests {
    private func model(colors: Int = 5) -> WorkspaceModel {
        let swatches = (0..<colors).map { i in
            Swatch(color: ColorValue(r8: 30 * i % 256, g8: 100, b8: 150))
        }
        return WorkspaceModel(palette: PaletteDocument(name: "Test", swatches: swatches))
    }

    @Test func dragReorderAcrossEveryColumnKeepsAllSwatches() {
        let m = model(colors: 8)
        let ids = Set(m.swatches.map(\.id))
        let dragged = m.swatches[0].id
        // A drag sweeping right then back left fires dropEntered per column.
        for target in Array(1..<8) + Array((0..<7).reversed()) {
            m.moveSwatch(dragged, to: target, animation: Motion.reorder)
        }
        #expect(Set(m.swatches.map(\.id)) == ids)
        #expect(m.swatches.first?.id == dragged)
    }

    @Test func rapidLockTogglingEndsInTheRightState() {
        let m = model()
        let id = m.swatches[2].id
        for _ in 0..<11 { m.toggleLock(id) }
        #expect(m.swatches[2].isLocked)
    }

    @Test func toastRetargetsToTheLatestMessage() {
        let m = model()
        m.showToast("Copied #111111")
        m.showToast("Copied #222222")
        #expect(m.toast == "Copied #222222")
    }

    @Test func oneShotColorEditsAreAppliedImmediatelyInTheModel() {
        let m = model()
        let id = m.swatches[1].id
        let red = ColorValue(r8: 255, g8: 0, b8: 0)
        m.setColor(red, for: id, actionName: "Apply Suggestion", coalesce: false)
        #expect(m.swatches[1].color.hex == red.hex)
        // Continuous edits (slider) coalesce and stay unanimated.
        for v in stride(from: 0, through: 250, by: 25) {
            m.setColor(ColorValue(r8: 0, g8: v, b8: 0), for: id)
        }
        #expect(m.swatches[1].color.hex == ColorValue(r8: 0, g8: 250, b8: 0).hex)
    }

    @Test func rapidGenerateKeepsOnlyTheLastResult() async throws {
        let m = model(colors: 5)
        for _ in 0..<15 { m.generate() }
        let deadline = Date().addingTimeInterval(20)
        while m.isGenerating, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!m.isGenerating)
        #expect(m.count == 5)
    }

    @Test func rapidPanelAndZenTogglingSettles() {
        let m = model()
        for i in 0..<9 {
            withAnimation(Motion.panel) { m.isInspectorPresented.toggle() }
            if i.isMultiple(of: 3) { withAnimation(Motion.panel) { m.isZenMode.toggle() } }
        }
        #expect(!m.isInspectorPresented)
        #expect(m.isZenMode)
    }
}
