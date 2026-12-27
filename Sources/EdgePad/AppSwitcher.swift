import AppKit
import EdgePadCore
import SwiftUI
import UniformTypeIdentifiers

/// Open apps with a preview of the highlighted one, driven by a slide along an edge.
final class AppSwitcher {
    var usage: () -> AppUsage = { AppUsage() }
    private let state = SwitcherState()
    private var apps: [NSRunningApplication] = []
    private let previews = WindowPreviews()
    private var hide: DispatchWorkItem?
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: SwitcherView(state: state))
        return panel
    }()

    func open() -> PickerStart? {
        let open = Self.openApps()
        guard !open.isEmpty else { return nil }
        let front = NSWorkspace.shared.frontmostApplication
        let frontIndex = open.firstIndex { $0 == front } ?? 0
        let order = usage().arrangement(of: open.map(\.bundleIdentifier), front: frontIndex)
        apps = order.map { open[$0] }
        let index = order.firstIndex(of: frontIndex)!
        state.items = apps.map(SwitcherState.Item.init)
        state.current = index
        state.selected = index
        state.committed = false
        state.previews = [:]
        // Nearest apps first: those are the ones the finger reaches first.
        let nearest = apps.indices.sorted { abs($0 - index) < abs($1 - index) }.map { apps[$0].processIdentifier }
        let size = SwitcherView.previewSize
        previews.load(nearest, maxPixels: CGSize(width: size.width * 2, height: size.height * 2)) { [weak self] app, preview in
            self?.state.previews[app] = preview
        }

        hide?.cancel()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let frame = screen?.frame {
            panel.setFrame(NSRect(x: frame.minX, y: frame.midY - SwitcherView.height / 2, width: frame.width, height: SwitcherView.height), display: true)
        }
        panel.orderFrontRegardless()
        state.visible = true
        return PickerStart(count: apps.count, index: index)
    }

    func select(_ index: Int) {
        if state.selected != index { state.selected = index }
    }

    func close(commit: Bool) {
        state.committed = commit
        state.visible = false
        previews.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.panel.orderOut(nil)
            self?.state.previews = [:]
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)

        guard commit, apps.indices.contains(state.selected) else { return }
        let app = apps[state.selected]
        guard !app.isTerminated, app != NSWorkspace.shared.frontmostApplication else { return }
        // Same as clicking it in the Dock: also shows hidden apps and reopens a closed window.
        if let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else {
            app.activate()
        }
    }

    /// Open apps in the order of the Dock: Finder, the pinned ones, then the rest as they were launched.
    static func openApps() -> [NSRunningApplication] {
        let pinned = (CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? [])
            .compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
        let order = Dictionary((["com.apple.finder"] + pinned).enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        func key(_ app: NSRunningApplication) -> (Int, Date) {
            (app.bundleIdentifier.flatMap { order[$0] } ?? .max, app.launchDate ?? .distantPast)
        }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .sorted { key($0) < key($1) }
    }
}

final class SwitcherState: ObservableObject {
    struct Item: Identifiable {
        let id: pid_t
        let name: String
        let icon: NSImage
        let hidden: Bool

        init(_ app: NSRunningApplication) {
            id = app.processIdentifier
            name = app.localizedName ?? "App"
            icon = app.icon ?? NSWorkspace.shared.icon(for: .application)
            hidden = app.isHidden
        }
    }

    @Published var items: [Item] = []
    @Published var selected = 0
    /// App that was in front when the shelf opened.
    @Published var current = 0
    @Published var visible = false
    @Published var committed = false
    @Published var previews: [pid_t: WindowPreviews.Preview] = [:]

    static func sample(preview: NSImage?) -> SwitcherState {
        let state = SwitcherState()
        state.items = AppSwitcher.openApps().map(Item.init)
        state.selected = state.items.count / 2
        state.visible = true
        if let preview { state.previews[state.items[state.selected].id] = .image(preview) }
        return state
    }
}

struct SwitcherView: View {
    static let height = 560.0
    static let previewSize = CGSize(width: 440, height: 275)

    @ObservedObject var state: SwitcherState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { box in
            let shown = state.visible || reduceMotion
            VStack(spacing: 40) {
                if state.items.indices.contains(state.selected) { preview(of: state.items[state.selected]) }
                shelf(iconSize(in: box.size.width))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(shown ? (state.committed && !reduceMotion ? 1.05 : 1) : 0.94)
            .blur(radius: shown ? 0 : 8)
            .opacity(state.visible ? 1 : 0)
            .animation(state.visible ? .spring(duration: 0.3, bounce: 0.2) : .easeOut(duration: 0.24), value: state.visible)
        }
        .frame(height: Self.height)
    }

    // MARK: Preview

    /// Always the same size and place, so the eyes never have to look for it.
    private func preview(of item: SwitcherState.Item) -> some View {
        VStack(spacing: 12) {
            ZStack {
                switch state.previews[item.id] {
                case .image(let image):
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                case .noWindow: largeIcon(item, note: "Sin ventanas abiertas")
                case .loading, nil: largeIcon(item, note: nil)
                }
            }
            .frame(width: Self.previewSize.width, height: Self.previewSize.height)
            .id(item.id)
            .transition(.opacity)
            Text(item.name).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .modifier(ClearGlass(shape: RoundedRectangle(cornerRadius: 28, style: .continuous)))
        .animation(.easeOut(duration: 0.12), value: state.selected)
    }

    private func largeIcon(_ item: SwitcherState.Item, note: String?) -> some View {
        VStack(spacing: 10) {
            Image(nsImage: item.icon).resizable().interpolation(.high).frame(width: 144, height: 144)
            if let note { Text(note).font(.callout).foregroundStyle(.white.opacity(0.9)).shadow(color: .black.opacity(0.55), radius: 4, y: 1) }
        }
    }

    // MARK: Shelf

    private func shelf(_ size: Double) -> some View {
        // Fixed slots: only the highlighted icon rises, the others never move.
        HStack(spacing: size * 0.34) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in icon(item, index, size) }
        }
        .padding(.horizontal, size * 0.4)
        .frame(height: size * 1.55)
        .modifier(ClearGlass(shape: RoundedRectangle(cornerRadius: size * 0.45, style: .continuous)))
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.3), value: state.selected)
    }

    private func icon(_ item: SwitcherState.Item, _ index: Int, _ size: Double) -> some View {
        let selected = index == state.selected
        return Image(nsImage: item.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .opacity(selected ? 1 : item.hidden ? 0.4 : 0.8)
            .scaleEffect(selected ? 1.42 : 0.92, anchor: .bottom)
            .shadow(color: .black.opacity(selected ? 0.3 : 0), radius: 8, y: 5)
            .offset(y: selected ? -size * 0.16 : 0)
            .overlay(alignment: .bottom) {
                // Marks the app you are coming from.
                if index == state.current { Circle().fill(.white).shadow(color: .black.opacity(0.5), radius: 2).frame(width: 5, height: 5).offset(y: size * 0.18) }
            }
            .accessibilityLabel(item.name)
            .zIndex(selected ? 1 : 0)
    }

    private func iconSize(in width: Double) -> Double {
        // Slots plus the gaps between them and the padding at both sides.
        let count = Double(state.items.count)
        return min(64, max(24, width * 0.92 / (count + 0.34 * max(0, count - 1) + 0.8)))
    }
}

/// Almost transparent glass with a thin line of light. What is behind can have any color, so the text on
/// it is white with a shadow.
private struct ClearGlass: ViewModifier {
    let shape: RoundedRectangle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        // The line goes behind the content, so the raised icon covers it.
        glass(content.background {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        })
    }

    @ViewBuilder private func glass(_ content: some View) -> some View {
        if reduceTransparency {
            content.background(Color(white: 0.16), in: shape)
        } else if #available(macOS 26, *) {
            content.background { Color.clear.glassEffect(.clear, in: shape) }
        } else {
            content.background { shape.fill(.ultraThinMaterial).opacity(0.6) }
        }
    }
}
