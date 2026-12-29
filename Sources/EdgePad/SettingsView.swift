import EdgePadCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State var page: Page = .zones

    enum Page: String, CaseIterable {
        case zones, feel, general

        var title: String {
            switch self {
            case .zones: "Zonas y gestos"
            case .feel: "Respuesta"
            case .general: "General"
            }
        }

        var symbol: String {
            switch self {
            case .zones: "rectangle.inset.filled"
            case .feel: "slider.horizontal.3"
            case .general: "gearshape"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                Text(page.title).font(.title2.weight(.semibold))
                if !model.trusted { PermissionCard(model: model) }
                if !model.trackpadFound {
                    Label("No encuentro ningún trackpad compatible.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                switch page {
                case .zones: zones
                case .feel: feel
                case .general: general
                }
                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 800, height: 700)
        .onAppear {
            model.loadShortcuts()
            model.refreshPermissions()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Page.allCases, id: \.self) { item in
                Button { page = item } label: {
                    Label { Text(item.title) } icon: { Image(systemName: item.symbol).frame(width: 20) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(page == item ? AnyShapeStyle(.primary.opacity(0.1)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer()
            Toggle("Activado", isOn: $model.config.enabled).toggleStyle(.switch).padding(10)
        }
        .padding(12)
        // Room for the window buttons.
        .padding(.top, 36)
        .frame(width: 190)
        .background(.primary.opacity(0.035))
    }

    private var zones: some View {
        VStack(spacing: 16) {
            ProfileChips(model: model)
            TrackpadMap(model: model, scale: 4.2, showsTitles: true)
            GestureRows(model: model)
        }
    }

    private var feel: some View {
        VStack(spacing: 14) {
            SliderRow(title: "Sensibilidad", detail: "Cuánto cambia el control por cada movimiento del dedo.",
                      low: "Lenta", high: "Rápida", value: $model.config.sensitivity, range: 0.4...2.5)
            ToggleRow(title: "Ajuste fino", detail: "Si deslizas despacio, el volumen y el brillo cambian poco a poco.",
                      isOn: $model.config.fineControl)
                .modifier(CardStyle())
            SliderRow(title: "Ancho del borde", detail: "Qué tan cerca de la orilla debe empezar el dedo.",
                      low: "4 mm", high: "14 mm", value: $model.config.bandWidth, range: 4...14)
            SliderRow(title: "Tamaño de las esquinas", detail: "El espacio que ocupa cada esquina.",
                      low: "8 mm", high: "22 mm", value: $model.config.cornerSize, range: 8...22)
            VStack(alignment: .leading, spacing: 10) {
                RowTitle(title: "Ignorar la palma", detail: "Más alto evita activaciones al escribir, pero espera más tras cada tecla y pide un toque más fino.")
                Picker("Ignorar la palma", selection: $model.config.palmRejection) {
                    ForEach(PalmRejection.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .modifier(CardStyle())
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 0) {
                ToggleRow(title: "Abrir al iniciar sesión", detail: "EdgePad estará listo al encender la Mac.",
                          isOn: Binding(get: { model.launchesAtLogin }, set: { model.launchesAtLogin = $0 }))
                Divider().padding(.leading, 14)
                ToggleRow(title: "Vibración", detail: "El trackpad responde al dedo en cada paso y al llegar al límite.", isOn: $model.config.haptics)
                Divider().padding(.leading, 14)
                ToggleRow(title: "Mostrar indicador", detail: "Aparece bajo la barra de menús al usar un borde.", isOn: $model.config.showHUD)
                Divider().padding(.leading, 14)
                ToggleRow(title: "Avisar de versiones nuevas", detail: "Consulta GitHub una vez al día. No descarga ni instala nada.",
                          isOn: Binding(get: { model.config.checksForUpdates }, set: { model.config.checksForUpdates = $0; model.updates.checkIfDue() }))
            }
            .modifier(CardStyle())
            if !model.previewsAllowed { PreviewPermissionCard(model: model) }
            Button("Restaurar valores iniciales…", role: .destructive) { confirmReset() }
        }
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "¿Restaurar los valores iniciales?"
        alert.informativeText = "Perderás las acciones que asignaste a cada borde y esquina, también las de cada app."
        alert.addButton(withTitle: "Restaurar")
        alert.addButton(withTitle: "Cancelar")
        if alert.runModal() == .alertFirstButtonReturn { model.config = .defaults }
    }
}

private struct RowTitle: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.medium)
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ToggleRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            RowTitle(title: title, detail: detail)
            Spacer()
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
        }
        .padding(14)
    }
}

private struct SliderRow: View {
    let title: String
    let detail: String
    let low: String
    let high: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowTitle(title: title, detail: detail)
            Slider(value: $value, in: range) { Text(title) } minimumValueLabel: { Text(low) } maximumValueLabel: { Text(high) }
                .labelsHidden()
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .modifier(CardStyle())
    }
}
