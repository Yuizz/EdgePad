import AppKit
import EdgePadCore
import UniformTypeIdentifiers

/// Dialogs for the actions that need a value; nil when cancelled.
enum Prompts {
    static func app() -> TapAction? {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Elegir"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return .openApp(path: url.path)
    }

    static func url() -> TapAction? {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "youtube.com"
        guard ask("¿Qué página quieres abrir?", nil, field) else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : .openURL(text)
    }

    static func keystroke() -> TapAction? {
        let recorder = KeyRecorder(frame: NSRect(x: 0, y: 0, width: 280, height: 44))
        guard ask("Presiona la combinación de teclas", "Después haz clic en Guardar.", recorder) else { return nil }
        return recorder.combo.map(TapAction.keystroke)
    }

    private static func ask(_ title: String, _ detail: String?, _ view: NSView) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail ?? ""
        alert.accessoryView = view
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        alert.window.initialFirstResponder = view
        return alert.runModal() == .alertFirstButtonReturn
    }
}

private final class KeyRecorder: NSView {
    private(set) var combo: KeyCombo?
    private let label = NSTextField(labelWithString: "…")

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 22, weight: .medium)
        label.alignment = .center
        label.frame = bounds
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { record(event) }

    /// Combinations with Command arrive here instead of `keyDown`.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown else { return false }
        record(event)
        return true
    }

    private func record(_ event: NSEvent) {
        let modifiers: [(NSEvent.ModifierFlags, CGEventFlags, String)] = [
            (.control, .maskControl, "⌃"), (.option, .maskAlternate, "⌥"),
            (.shift, .maskShift, "⇧"), (.command, .maskCommand, "⌘"),
        ]
        var flags: CGEventFlags = [], text = ""
        for (modifier, flag, symbol) in modifiers where event.modifierFlags.contains(modifier) {
            flags.insert(flag)
            text += symbol
        }
        // Arrows and function keys carry this flag; shortcuts that use them expect it.
        if event.modifierFlags.contains(.function) { flags.insert(.maskSecondaryFn) }
        text += Self.names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
        combo = KeyCombo(keyCode: event.keyCode, flags: flags.rawValue, label: text)
        label.stringValue = text
    }

    private static let names: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Espacio", 51: "⌫", 53: "⎋", 117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}
