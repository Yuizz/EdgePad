import AppKit
import EdgePadCore
import SwiftUI

/// Window that walks through the permissions one by one and notices by itself when each is granted.
final class PermissionGuide: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?
    private var timer: Timer?

    init(model: AppModel) { self.model = model }

    func openIfNeeded() {
        let usesSwitcher = ([model.config.slides] + model.config.profiles.map(\.slides)).contains { $0.values.contains(.switchApp) }
        if model.permissions.needsGuide(usesSwitcher: usesSwitcher, skippedRecording: UserDefaults.standard.bool(forKey: Self.skippedKey)) { open() }
    }

    func open() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: PermissionGuideView(model: model) { [weak self] in self?.finish() }))
            window.title = "Permisos de EdgePad"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.delegate = self
            self.window = window
        }
        if let window, !window.isVisible, let content = window.contentView {
            // The size is only known after a layout; before it the window would end up off-center.
            content.layoutSubtreeIfNeeded()
            window.setContentSize(content.fittingSize)
            window.center()
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let before = model.permissions
            model.refreshPermissions()
            // Behind System Settings until a permission is granted; then it shows the next step.
            if model.permissions != before { bringToFront() }
        }
        bringToFront()
    }

    private func bringToFront() {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    /// For the diagnostics: where the window ended up.
    var frame: NSRect? { window?.frame }

    private static let skippedKey = "skippedScreenRecording"

    private func finish() {
        if model.permissions.accessibility, !model.permissions.screenRecording { UserDefaults.standard.set(true, forKey: Self.skippedKey) }
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }
}

struct PermissionGuideView: View {
    @ObservedObject var model: AppModel
    /// Steps whose system request was already shown.
    @State var asked: Set<PermissionStep> = []
    let close: () -> Void

    var body: some View {
        let next = model.permissions.next
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(next == nil ? "Todo listo" : "Dos permisos y listo").font(.title2.weight(.bold))
                Text(next == nil ? "EdgePad ya puede hacer todo." : "Uno a la vez. Esta ventana avanza sola.").foregroundStyle(.secondary)
            }
            step(.accessibility, 1, "Accesibilidad", "Deja quieto el cursor durante los gestos y controla los videos.")
            step(.screenRecording, 2, "Grabación de pantalla", "Opcional. Muestra las ventanas al cambiar de app; no se guarda ninguna imagen.")
            HStack {
                Spacer()
                Button(next == nil ? "Listo" : next == .screenRecording ? "Omitir" : "Ahora no", action: close)
                    .keyboardShortcut(next == nil ? .defaultAction : .cancelAction)
            }
        }
        .padding(22)
        .padding(.top, 14)
        .frame(width: 440)
    }

    private func step(_ step: PermissionStep, _ number: Int, _ title: String, _ detail: String) -> some View {
        let done = model.permissions.has(step), current = model.permissions.next == step
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(done ? AnyShapeStyle(.green) : current ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if current {
                    HStack {
                        if asked.contains(step) {
                            Button("Abrir Ajustes") { openSettings(step) }
                            if step == .screenRecording { Button("Reabrir EdgePad") { Self.relaunch() } }
                        } else {
                            Button("Permitir") { ask(step) }.buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(.top, 5)
                    if asked.contains(step) { help(step) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .modifier(CardStyle())
        .opacity(done || current ? 1 : 0.5)
        .animation(.snappy, value: model.permissions)
    }

    private func help(_ step: PermissionStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(step == .accessibility
                ? "En la lista, activa EdgePad."
                : "En la lista, activa EdgePad. Si ya lo activaste y esto no avanza, pulsa Reabrir EdgePad.")
            HStack(spacing: 4) {
                Text("¿No aparece? Arrástralo a la lista.")
                Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }.buttonStyle(.link)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 4)
    }

    /// Only the system's own request, which leads to Settings. Opening Settings as well would cover it,
    /// and the app is not listed there until that request is answered.
    private func ask(_ step: PermissionStep) {
        asked.insert(step)
        switch step {
        case .accessibility: model.requestAccessibility()
        case .screenRecording: _ = CGRequestScreenCaptureAccess()
        }
    }

    private func openSettings(_ step: PermissionStep) {
        let pane = step == .accessibility ? "Privacy_Accessibility" : "Privacy_ScreenCapture"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    private static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if error == nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
    }
}
