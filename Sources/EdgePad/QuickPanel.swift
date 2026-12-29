import EdgePadCore
import SwiftUI

/// Panel that opens from the menu bar.
struct QuickPanel: View {
    @ObservedObject var model: AppModel
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("EdgePad").font(.headline)
                    Text(model.config.enabled ? "Activado" : "En pausa").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Activado", isOn: $model.config.enabled).toggleStyle(.switch).labelsHidden()
            }
            if !model.trusted { PermissionCard(model: model) }
            if model.config.checksForUpdates { UpdateCard(updates: model.updates) }
            ProfileChips(model: model)
            TrackpadMap(model: model, scale: 2.78)
            GestureRows(model: model)
            if model.slideAction(on: model.selectedZone) == .switchApp, !model.previewsAllowed { PreviewPermissionCard(model: model) }
            KeepAwakeCard(keepAwake: model.keepAwake)
            HStack(spacing: 8) {
                QuickToggle(title: "Vibración", symbol: "waveform", isOn: $model.config.haptics)
                QuickToggle(title: "Indicador", symbol: "slider.horizontal.below.rectangle", isOn: $model.config.showHUD)
            }
            HStack {
                Button(action: openSettings) { Label("Ajustes…", systemImage: "gearshape") }.keyboardShortcut(",")
                Spacer()
                Button("Salir") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .font(.callout)
        }
        .padding(16)
        .frame(width: 372)
        .onAppear {
            model.loadShortcuts()
            model.refreshPermissions()
        }
    }
}

struct PreviewPermissionCard: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "macwindow").font(.title3).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Ver las ventanas al cambiar de app").font(.callout.weight(.medium))
                Text("Requiere Grabación de pantalla. No se guarda ninguna imagen.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Permitir") { model.openPermissionGuide() }
        }
        .padding(12)
        .modifier(CardStyle())
    }
}

/// Shows only when there is a newer release.
struct UpdateCard: View {
    @ObservedObject var updates: UpdateChecker

    var body: some View {
        if let version = updates.available {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill").font(.title3).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("EdgePad \(version.description) disponible").font(.callout.weight(.medium))
                    Text("Descárgalo y reemplaza la app en Aplicaciones.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button("Ver") { updates.openPage() }
            }
            .padding(12)
            .modifier(CardStyle())
        }
    }
}

struct PermissionCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange).font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text("Falta un permiso").font(.callout.weight(.semibold))
                Text("Accesibilidad permite controlar videos y dejar quieto el cursor.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Activar") { model.openPermissionGuide() }
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct QuickToggle: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(isOn ? AnyShapeStyle(Color.accentColor.opacity(0.35)) : AnyShapeStyle(.primary.opacity(0.08)), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.callout.weight(.medium))
                    Text(isOn ? "Sí" : "No").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(CardStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
