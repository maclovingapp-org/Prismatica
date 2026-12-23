import SwiftUI
import AppKit

/// Bare-key shortcuts for the generator (Space, L, Delete, arrows, Escape).
///
/// These keys cannot be menu key equivalents without breaking typing, so a
/// window-scoped local event monitor handles them — but only when the key
/// window is this window, no sheet is attached, and the first responder is
/// not a text field, slider, button or other control. Text editing, sliders,
/// menus (which run their own event loop) and popovers (separate windows)
/// therefore always receive their keys untouched.
struct KeyboardMonitor: NSViewRepresentable {
    let model: WorkspaceModel

    func makeNSView(context: Context) -> KeyMonitorView {
        let view = KeyMonitorView()
        view.model = model
        return view
    }

    func updateNSView(_ nsView: KeyMonitorView, context: Context) {
        nsView.model = model
    }
}

final class KeyMonitorView: NSView {
    weak var model: WorkspaceModel?
    private var monitor: Any?
    private var lastSpace = Date.distantPast

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard let window else { return }
        // Text fields in the inspector must not start focused: Space belongs
        // to the canvas until the user clicks into a field.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if Self.isTextInput(window.firstResponder) { window.makeFirstResponder(nil) }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    override func removeFromSuperview() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        super.removeFromSuperview()
    }

    private enum Key {
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let forwardDelete: UInt16 = 117
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let escape: UInt16 = 53
        static let returnKey: UInt16 = 36
        static let l: UInt16 = 37
        static let c: UInt16 = 8
        static let v: UInt16 = 9
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let model, let window, event.window === window, window.isKeyWindow, window.attachedSheet == nil else {
            return event
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        let responder = window.firstResponder

        if event.keyCode == Key.escape, modifiers.isEmpty, model.isZenMode, !Self.isTextInput(responder) {
            withAnimation(Motion.panel) { model.isZenMode = false }
            return nil
        }

        guard model.section == .generator, Self.allowsBareKeys(responder, keyCode: event.keyCode) else { return event }

        switch (event.keyCode, modifiers) {
        case (Key.space, []):
            // Throttle key-repeat so holding Space previews ~12 palettes per second.
            if event.isARepeat, Date().timeIntervalSince(lastSpace) < 0.08 { return nil }
            lastSpace = Date()
            model.generate()
            return nil
        case (Key.l, []):
            model.toggleLock()
            return nil
        case (Key.delete, []), (Key.forwardDelete, []):
            model.removeSwatch()
            return nil
        case (Key.left, []):
            model.selectAdjacent(-1)
            return nil
        case (Key.right, []):
            model.selectAdjacent(1)
            return nil
        case (Key.left, [.option]):
            model.moveSelected(by: -1)
            return nil
        case (Key.right, [.option]):
            model.moveSelected(by: 1)
            return nil
        case (Key.c, [.command]):
            model.copy()
            return nil
        case (Key.v, [.command]):
            model.pasteColor()
            return nil
        case (Key.returnKey, []):
            model.editingSwatchID = model.selectedSwatchID
            return nil
        default:
            return event
        }
    }

    static func isTextInput(_ responder: NSResponder?) -> Bool {
        responder is NSText || responder is NSTextField || (responder as? NSView)?.isKind(of: NSTextView.self) == true
    }

    /// Bare keys are ours only when focus is on the window or the canvas —
    /// never on text input or an interactive control. The sidebar list may
    /// keep focus for Space/L/Delete, but keeps its own arrow navigation.
    static func allowsBareKeys(_ responder: NSResponder?, keyCode: UInt16) -> Bool {
        guard let responder else { return true }
        if isTextInput(responder) { return false }
        if responder is NSTableView || responder is NSOutlineView || responder is NSCollectionView {
            return ![Key.left, Key.right, Key.returnKey, Key.delete, Key.forwardDelete].contains(keyCode)
        }
        if responder is NSControl { return false }
        if responder is NSWindow { return true }
        // SwiftUI hosts content in NSHostingView subclasses; focusable SwiftUI
        // controls surface as non-NSView responders or private control classes.
        let name = NSStringFromClass(type(of: responder))
        if name.contains("Button") || name.contains("Slider") || name.contains("Picker") || name.contains("TextField")
            || name.contains("Stepper") || name.contains("Toggle") || name.contains("Segment") {
            return false
        }
        return true
    }
}
