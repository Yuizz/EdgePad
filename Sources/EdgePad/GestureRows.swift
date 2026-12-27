import EdgePadCore
import SwiftUI

/// What each gesture of the selected zone does, with a menu to change it.
struct GestureRows: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let zone = model.selectedZone
        VStack(spacing: 0) {
            ForEach(zone.gestures, id: \.self) { gesture in
                HStack(spacing: 10) {
                    Image(systemName: gesture.symbol).foregroundStyle(.secondary).frame(width: 20)
                    Text(gesture.title).fixedSize().layoutPriority(1)
                    Spacer(minLength: 8)
                    ActionMenu(model: model, zone: zone, gesture: gesture)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                if gesture != zone.gestures.last { Divider().padding(.leading, 42) }
            }
        }
        .modifier(CardStyle())
    }
}

/// Rounded group used by the panel and the settings window.
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.07)))
    }
}

private struct ActionMenu: View {
    @ObservedObject var model: AppModel
    let zone: Zone
    let gesture: EdgePadCore.Gesture

    var body: some View {
        let slide = model.slideAction(on: zone), tap = model.tapAction(gesture, on: zone)
        let isSlide = gesture == .slide
        let isEmpty = isSlide ? slide == .none : tap == .none
        let inherited = model.inherits(gesture, on: zone)
        Menu {
            if model.editedApp != nil { item("Igual que en General", "arrow.uturn.backward", inherited) { model.useGeneral(gesture, on: zone) } }
            if isSlide { slideItems(slide) } else { tapItems(tap) }
        } label: {
            HStack(spacing: 6) {
                if !isEmpty { Image(systemName: isSlide ? slide.symbol : tap.symbol) }
                Text(isEmpty ? (model.editedApp == nil || inherited ? "Elegir…" : "Apagado") : isSlide ? slide.title : tap.title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .foregroundStyle(isEmpty || inherited ? .secondary : .primary)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(.primary.opacity(inherited ? 0 : 0.07), in: Capsule())
            .overlay { if inherited { Capsule().strokeBorder(.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .help(isSlide ? slide.title : tap.title)
        .accessibilityLabel("\(gesture.title): \(isSlide ? slide.title : tap.title)")
    }

    private func slideItems(_ current: SlideAction) -> some View {
        ForEach(SlideAction.allCases, id: \.self) { action in
            item(action.title, action.symbol, action == current && !model.inherits(gesture, on: zone)) { model.set(action, on: zone) }
        }
    }

    @ViewBuilder private func tapItems(_ shown: TapAction) -> some View {
        // Nothing but "like General" is checked while the gesture is inherited.
        let current: TapAction? = model.inherits(gesture, on: zone) ? nil : shown
        item(TapAction.none.title, TapAction.none.symbol, current == TapAction.none) { set(TapAction.none) }
        ForEach(TapAction.groups, id: \.title) { group in
            Section(group.title) {
                ForEach(group.actions, id: \.self) { action in
                    item(action.title, action.symbol, action == current) { set(action) }
                }
            }
        }
        // A long press chooses the time by dragging; taps need it set here.
        if gesture == .longPress {
            item("Mantener la Mac activa", "cup.and.saucer.fill", current?.isKeepAwake == true) { set(.keepAwake(minutes: nil)) }
        } else { Menu {
            ForEach(KeepAwake.options, id: \.self) { minutes in
                let action = TapAction.keepAwake(minutes: minutes)
                item(KeepAwake.label(minutes).capitalizedFirst, minutes == nil ? "infinity" : "timer", action == current) { set(action) }
            }
        } label: { Label("Mantener la Mac activa", systemImage: "cup.and.saucer.fill") } }
        Section("Personalizadas") {
            if let current, !TapAction.simple.contains(current), !current.isKeepAwake { item(current.title, current.symbol, true) {} }
            item("Abrir una app…", "app.fill", false) { set(Prompts.app()) }
            item("Abrir una página web…", "globe", false) { set(Prompts.url()) }
            item("Combinación de teclas…", "command", false) { set(Prompts.keystroke()) }
            Menu {
                ForEach(model.shortcuts, id: \.self) { name in Button(name) { set(.runShortcut(name: name)) } }
            } label: { Label("Atajos de macOS", systemImage: "square.stack.3d.up.fill") }
            .disabled(model.shortcuts.isEmpty)
        }
    }

    private func item(_ title: String, _ symbol: String, _ selected: Bool, run: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { selected }, set: { _ in run() })) { Label(title, systemImage: symbol) }
    }

    private func set(_ action: TapAction?) {
        if let action { model.set(action, for: gesture, on: zone) }
    }
}

private extension TapAction {
    static let groups: [(title: String, actions: [TapAction])] = [
        ("Multimedia", [.playPause, .previousTrack, .nextTrack, .mute, .micMute]),
        ("Ventanas", [.missionControl, .appWindows, .showDesktop]),
        ("Capturas", [.screenshotArea, .screenshotTools]),
        ("Mac", [.lockScreen, .displaySleep]),
    ]

    var isKeepAwake: Bool { if case .keepAwake = self { true } else { false } }
}
