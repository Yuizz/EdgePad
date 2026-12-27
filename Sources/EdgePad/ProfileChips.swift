import AppKit
import EdgePadCore
import SwiftUI
import UniformTypeIdentifiers

/// Row to choose whose gestures are shown and edited: the general ones or those of one app.
struct ProfileChips: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("General", nil, selected: model.editedApp == nil) { model.editedApp = nil }
                    ForEach(model.config.profiles) { profile in
                        chip(profile.name, AppIcons.icon(profile.id), selected: model.editedApp == profile.id) { model.editedApp = profile.id }
                            .contextMenu { Button("Quitar \(profile.name)…") { confirmRemoval(profile) } }
                    }
                    addMenu
                }
            }
            if let profile = model.config.profiles.first(where: { $0.id == model.editedApp }) {
                HStack {
                    Text("Lo punteado funciona como en General.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Quitar") { confirmRemoval(profile) }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Quitar \(profile.name)")
                }
                .font(.caption)
            }
        }
    }

    private func chip(_ title: String, _ icon: NSImage?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(selected ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor)) : AnyShapeStyle(.primary))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.primary.opacity(0.07)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var addMenu: some View {
        Menu {
            let known = Set(model.config.profiles.map(\.id))
            Section("Apps abiertas") {
                ForEach(AppSwitcher.openApps().filter { !known.contains($0.bundleIdentifier ?? "") }, id: \.processIdentifier) { app in
                    if let id = app.bundleIdentifier { Button(app.localizedName ?? id) { add(id, app.localizedName ?? id) } }
                }
            }
            Button("Otra app…", action: chooseOther)
        } label: {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(.primary.opacity(0.07), in: Circle())
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .help("Agregar una app")
        .accessibilityLabel("Agregar una app")
    }

    private func add(_ id: String, _ name: String) {
        model.config.addProfile(id: id, name: name)
        model.editedApp = id
    }

    private func chooseOther() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Agregar"
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        add(id, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
    }

    private func confirmRemoval(_ profile: AppProfile) {
        if !profile.slides.isEmpty || !profile.taps.isEmpty {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "¿Quitar los gestos de \(profile.name)?"
            alert.informativeText = "Volverá a usar los de General."
            alert.addButton(withTitle: "Quitar")
            alert.addButton(withTitle: "Cancelar")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        model.editedApp = nil
        model.config.removeProfile(profile.id)
    }
}

private enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(_ id: String) -> NSImage {
        if let icon = cache[id] { return icon }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .application)
        cache[id] = icon
        return icon
    }
}
