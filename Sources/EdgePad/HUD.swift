import AppKit
import EdgePadCore
import SwiftUI

struct HUDContent: Equatable {
    var symbol: String
    var text: String
    var level: Double?
    var options: Options?

    /// Values to choose from while the finger is down.
    struct Options: Equatable {
        var labels: [String]
        var chosen: Int
    }

    static func keepAwake(from minutes: Int?, chosen: Int) -> HUDContent {
        let choices = KeepAwake.choices(startingAt: minutes)
        return HUDContent(symbol: "cup.and.saucer.fill", text: "Mac activa: " + KeepAwake.label(choices[chosen]),
                          options: Options(labels: choices.map(KeepAwake.shortLabel), chosen: chosen))
    }

    static func level(_ kind: LevelKind, _ value: Double) -> HUDContent {
        HUDContent(symbol: kind.symbol(at: value), text: kind.deviceName ?? kind.action.title, level: value)
    }

    static let missingPermission = HUDContent(symbol: "hand.raised.fill", text: "Falta el permiso de Accesibilidad")
}

/// Overlay centered under the menu bar with the current level or action.
final class HUD {
    private let state = HUDState()
    private var hide: DispatchWorkItem?
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 130), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The card draws its own shadow; the window's would lag behind the animation.
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: HUDView(state: state))
        return panel
    }()

    /// `staying` keeps the card until `release`.
    func show(_ content: HUDContent, staying: Bool = false) {
        hide?.cancel()
        hide = nil
        // The screen with the pointer, which is where the user is looking.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let screen, !state.visible || panel.screen != screen {
            // Centered on the whole screen, under the notch: a Dock on the side shifts `visibleFrame`.
            panel.setFrameOrigin(NSPoint(x: screen.frame.midX - panel.frame.width / 2, y: screen.visibleFrame.maxY - panel.frame.height))
        }
        if !state.visible { panel.orderFrontRegardless() }
        let hitLimit = (content.level == 0 || content.level == 1) && state.content.level != content.level
        if hitLimit { state.bumps += 1 }
        if content.level == nil, content.options == nil || !state.visible { state.pulses += 1 }
        state.content = content
        state.visible = true
        if !staying { hideSoon() }
    }

    func release() {
        if state.visible, hide == nil { hideSoon() }
    }

    private func hideSoon() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            state.visible = false
            let close = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
            hide = close
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: close)
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }
}

final class HUDState: ObservableObject {
    @Published var content = HUDContent(symbol: "circle", text: "")
    @Published var visible = false
    /// Times a level reached one of its ends.
    @Published var bumps = 0
    /// Times an action without a level ran.
    @Published var pulses = 0
}

struct HUDView: View {
    @ObservedObject var state: HUDState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = state.visible || reduceMotion
        HUDCard(content: state.content, pulses: state.pulses)
            // Stretches like a rubber band on reaching an end.
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : state.bumps) { card, stretch in
                card.scaleEffect(x: stretch, y: 2 - stretch)
            } keyframes: { _ in
                CubicKeyframe(1.045, duration: 0.09)
                SpringKeyframe(1, duration: 0.4, spring: .bouncy)
            }
            // Grows out of the notch.
            .scaleEffect(x: shown ? 1 : 0.55, y: shown ? 1 : 0.35, anchor: .top)
            .offset(y: shown ? 0 : -18)
            .blur(radius: shown ? 0 : 10)
            .opacity(state.visible ? 1 : 0)
            .animation(state.visible ? .spring(duration: 0.38, bounce: 0.3) : .easeIn(duration: 0.22), value: state.visible)
            .padding(.top, 10)
            .frame(width: 400, height: 130, alignment: .top)
    }
}

struct HUDCard: View {
    let content: HUDContent
    var pulses = 0
    @Namespace private var highlight
    private static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: content.symbol, variableValue: content.level ?? 1)
                .font(.system(size: 21, weight: .medium))
                .contentTransition(.symbolEffect(.replace.downUp))
                .symbolEffect(.bounce, value: pulses)
                .frame(width: 32)
            if let level = content.level {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(content.text).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(Int((level * 100).rounded()))")
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.secondary)
                            // Changes many times a second: rolling digits would never settle.
                            .contentTransition(.identity)
                    }
                    track(level)
                }
                .frame(width: 238)
            } else if let options = content.options {
                VStack(alignment: .leading, spacing: 7) {
                    Text(content.text).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    choices(options)
                }
                .frame(width: 270)
            } else {
                Text(content.text).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .contentTransition(.opacity)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 22)
        .frame(height: 64)
        .modifier(CardBackground(shape: Self.shape))
        .animation(.snappy(duration: 0.16), value: content)
    }

    private func choices(_ options: HUDContent.Options) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(options.labels.enumerated()), id: \.offset) { index, label in
                let chosen = index == options.chosen
                Text(label)
                    .font(.system(size: 12, weight: chosen ? .bold : .medium, design: .rounded))
                    .foregroundStyle(chosen ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 20)
                    .background { if chosen { Capsule().fill(.primary.opacity(0.16)).matchedGeometryEffect(id: "choice", in: highlight) } }
            }
        }
    }

    private func track(_ value: Double) -> some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.14))
                Capsule()
                    .fill(LinearGradient(colors: [.primary.opacity(0.6), .primary], startPoint: .leading, endPoint: .trailing))
                    // Never narrower than its height, so it stays a capsule.
                    .frame(width: value == 0 ? 0 : max(box.size.height, box.size.width * value))
            }
        }
        .frame(height: 9)
    }
}

/// Liquid Glass where the system has it. It sits behind the content so it does not recolor it.
struct CardBackground: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.background { Color.clear.glassEffect(.regular, in: shape) }
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.18)))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
        }
    }
}
