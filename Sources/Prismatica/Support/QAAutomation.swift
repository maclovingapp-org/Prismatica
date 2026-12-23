#if DEBUG
import SwiftUI
import AppKit
import ColorEngine
import PrismaticaCore

/// Development-only automation used for local QA of debug builds. It listens
/// for `com.macloving.prismatica.qa` distributed notifications and drives the frontmost
/// workspace window: posting real key events through the app's own event
/// queue, switching sections, and dumping state as JSON. Compiled out of
/// release builds.
@MainActor
final class QAAutomation {
    static let notification = Notification.Name("com.macloving.prismatica.qa")
    private static var registry: [ObjectIdentifier: (WorkspaceModel, () -> NSWindow?)] = [:]
    private static var observer: (any NSObjectProtocol)?
    static var services: AppServices?

    static func register(model: WorkspaceModel, window: @escaping () -> NSWindow?) {
        registry[ObjectIdentifier(model)] = (model, window)
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(forName: notification, object: nil, queue: .main) { note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { handle(command) }
        }
    }

    static func unregister(model: WorkspaceModel) {
        registry[ObjectIdentifier(model)] = nil
    }

    private static func target() -> (WorkspaceModel, NSWindow)? {
        let windows = NSApp.orderedWindows.filter { $0.isVisible && $0.canBecomeMain }
        for window in windows {
            if let entry = registry.values.first(where: { $0.1() === window }) { return (entry.0, window) }
        }
        return nil
    }

    private static func handle(_ command: String) {
        let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
        let verb = parts.first ?? ""
        let arg = parts.count > 1 ? parts[1] : ""
        switch verb {
        case "activate":
            NSApp.activate()
            target()?.1.makeKeyAndOrderFront(nil)
            return
        case "appearance":
            NSApp.appearance = arg == "dark" ? NSAppearance(named: .darkAqua) : arg == "light" ? NSAppearance(named: .aqua) : nil
            return
        case "settings":
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            return
        case "newWindow":
            NSApp.sendAction(#selector(NSResponder.newWindowForTab(_:)), to: nil, from: nil)
            return
        default:
            break
        }
        guard let (model, window) = target() else { return }
        switch verb {
        case "generate": model.generate()
        case "section": if let s = SidebarSection(rawValue: arg) { model.section = s }
        case "select": if let i = Int(arg), model.swatches.indices.contains(i) { model.select(model.swatches[i].id) }
        case "lock": if let i = Int(arg), model.swatches.indices.contains(i) { model.toggleLock(model.swatches[i].id) }
        case "size": if let n = Int(arg) { model.setPaletteSize(n) }
        case "add": model.addSwatch()
        case "remove": model.removeSwatch()
        case "move": if let to = Int(arg), let id = model.selectedSwatchID { model.moveSwatch(id, to: to) }
        case "undo": window.undoManager?.undo()
        case "redo": window.undoManager?.redo()
        case "zen": model.isZenMode = arg == "on"
        case "inspector": model.isInspectorPresented = arg != "off"
        case "inspectorTab": model.inspectorTab = arg == "palette" ? .palette : .color
        case "export": model.isExportPresented = arg != "off"
        case "history": model.isHistoryPresented = arg != "off"
        case "shortcuts": model.isShortcutsPresented = arg != "off"
        case "onboarding": if arg != "off" { PrismaticaOnboarding.show() }
        case "semantic": model.setSemanticMode(arg == "on")
        case "style": if let s = StyleProfile(rawValue: arg) { model.settings.style = s }
        case "harmony": if let h = HarmonyMethod(rawValue: arg) { model.settings.harmony = h }
        case "visualizer": if let t = VisualizerTemplate(rawValue: arg) { model.visualizer.template = t }
        case "visualizerDark": model.visualizer.isDark = arg == "on"
        case "libraryMode": model.library.viewMode = arg == "list" ? .list : .grid
        case "search": model.library.searchText = arg
        case "describe":
            Task {
                let interpretation = await DescribeService.interpret(arg, allowModel: true)
                model.applyInterpretation(interpretation, text: arg)
                appLog.info("QA describe: \(interpretation.intent.matchedConcepts.joined(separator: ","), privacy: .public) model=\(interpretation.usedOnDeviceModel)")
            }
        case "importFile":
            if let services = QAAutomation.services {
                PaletteImportCoordinator.importFiles([URL(fileURLWithPath: arg)], into: services.library, model: model)
            }
        case "openLibrary":
            // Opens the Nth most recently updated library palette in the generator.
            if let services = QAAutomation.services, let i = Int(arg),
               let records = try? services.library.allRecords(), records.indices.contains(i),
               let doc = try? records[i].document() {
                model.replacePalette(with: doc, linkTo: doc.id, actionName: "Open “\(doc.name)”")
            }
        case "pinChip", "removeChip":
            if let i = Int(arg), let colors = model.images.result?.colors, colors.indices.contains(i) {
                if verb == "pinChip" { model.images.togglePin(colors[i]) } else { model.images.remove(colors[i]) }
            }
        case "loadImage": model.images.load(url: URL(fileURLWithPath: arg))
        case "resize":
            let dims = arg.split(separator: "x").compactMap { Double($0) }
            if dims.count == 2 {
                var frame = window.frame
                frame.size = CGSize(width: dims[0], height: dims[1])
                window.setFrame(frame, display: true, animate: false)
            }
        case "key":
            // "key <keyCode> [cmd|opt|shift ...] [chars]"
            let tokens = arg.split(separator: " ").map(String.init)
            guard let code = tokens.first.flatMap(UInt16.init) else { return }
            var flags: NSEvent.ModifierFlags = []
            if tokens.contains("cmd") { flags.insert(.command) }
            if tokens.contains("opt") { flags.insert(.option) }
            if tokens.contains("shift") { flags.insert(.shift) }
            let chars = code == 49 ? " " : (tokens.last?.count == 1 ? tokens.last ?? "" : "")
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: chars,
                                                charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        case "focusText":
            // Focus the first editable text field in the window (e.g. the inspector's HEX field).
            if let field = firstTextField(in: window.contentView) { window.makeFirstResponder(field) }
        case "clearFocus":
            window.makeFirstResponder(nil)
        case "dump":
            dump(model: model, window: window, to: arg)
        default:
            appLog.debug("QA: unknown command \(command, privacy: .public)")
        }
    }

    private static func firstTextField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable, !field.isHidden { return field }
        for sub in view.subviews { if let f = firstTextField(in: sub) { return f } }
        return nil
    }

    private static func dump(model: WorkspaceModel, window: NSWindow, to path: String) {
        let responder = window.firstResponder.map { NSStringFromClass(type(of: $0)) } ?? "nil"
        let state: [String: Any] = [
            "section": model.section.rawValue,
            "hexes": model.swatches.map(\.color.hex),
            "locked": model.swatches.map(\.isLocked),
            "roles": model.swatches.map { $0.role?.rawValue ?? "" },
            "selectedIndex": model.selectedIndex ?? -1,
            "history": model.history.count,
            "canUndo": window.undoManager?.canUndo ?? false,
            "canRedo": window.undoManager?.canRedo ?? false,
            "undoTitle": window.undoManager?.undoActionName ?? "",
            "zen": model.isZenMode,
            "inspector": model.isInspectorPresented,
            "name": model.palette.name,
            "linked": model.linkedLibraryID?.uuidString ?? "",
            "unsaved": model.hasUnsavedChanges,
            "firstResponder": responder,
            "windowNumber": window.windowNumber,
            "windowFrame": NSStringFromRect(window.frame),
            "isKey": window.isKeyWindow,
            "toast": model.toast ?? "",
            "imageColors": model.images.palette.map(\.hex),
            "imagePinned": (model.images.result?.colors ?? []).map { model.images.isPinned($0) },
            "markers": model.images.markers.count,
            "diagnosticsMs": model.lastDiagnostics?.durationMilliseconds ?? -1,
            "seed": model.currentSeed.map(String.init) ?? "",
            "intent": model.intentSummary,
            "onDevice": model.usedOnDeviceModel,
            "style": model.settings.style.rawValue,
            "harmony": model.settings.harmony.rawValue,
            "windows": NSApp.windows.filter { $0.isVisible }.count,
            "library": (try? QAAutomation.services?.library.allRecords().map(\.name)) ?? [],
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path))
        } catch {
            appLog.error("QA dump failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Registers the window's model with the QA hook.
struct QAHook: NSViewRepresentable {
    let model: WorkspaceModel
    let services: AppServices

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        QAAutomation.services = services
        QAAutomation.register(model: model) { [weak view] in view?.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {}
}
#endif
