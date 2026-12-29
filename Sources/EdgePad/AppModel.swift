import AppKit
import EdgePadCore
import os
import ServiceManagement

/// Fingers on the trackpad, 0...1 from the bottom left. Separate from the model because it
/// changes a hundred times per second and only the dots need to redraw.
final class Fingers: ObservableObject {
    @Published var positions: [CGPoint] = []
}

/// Connects touches to actions and holds what the interface shows.
final class AppModel: ObservableObject {
    /// App whose gestures the interface shows; nil for the general ones.
    @Published var editedApp: String?
    @Published var config: Config { didSet { if config != oldValue { apply() } } }
    @Published private(set) var trusted = AXIsProcessTrusted()
    /// Previews are optional: without the permission the switcher shows large icons.
    @Published private(set) var previewsAllowed = WindowPreviews.isAllowed
    @Published private(set) var trackpadFound = true
    @Published private(set) var shortcuts: [String] = []
    let fingers = Fingers()
    let updates: UpdateChecker
    var keepAwake: KeepAwake { performer.keepAwake }
    @Published var selectedZone: Zone = .right
    /// Windows currently drawing the fingers.
    var fingerViewers = Set<ObjectIdentifier>() { didSet { if fingerViewers.isEmpty { fingers.positions = [] } } }

    private let store: ConfigStore
    private let performer = Performer()
    private let dispatcher: ActionDispatcher
    private let touchpad = Touchpad()
    private let pointer = PointerGuard()
    private let haptics = Haptics()
    private let hud = HUD()
    private var recognizers: [UInt64: GestureRecognizer] = [:]
    private var ticker: Timer?
    /// The app in front, other than EdgePad itself, and the configuration it uses.
    private var frontApp = FrontApp()
    private var active: Config
    private let recorder: UsageRecorder
    private var lastLevel: Double?
    private var lastSize = 0.0
    private var fingerDown = false

    init(store: ConfigStore, updates: UpdateChecker = UpdateChecker()) {
        self.store = store
        self.updates = updates
        let config = store.load()
        self.config = config
        active = config
        recorder = UsageRecorder(url: store.url.deletingLastPathComponent().appending(path: "usage.json"))
        dispatcher = ActionDispatcher(config: config, levels: Levels(), performer: performer)
        performer.switcher.usage = { [recorder] in recorder.settled() }
        dispatcher.onFeedback = { [weak self] in self?.show($0) }
    }

    func start() {
        touchpad.onFrame = { [weak self] in self?.received($0, $1) }
        touchpad.onDevicesChanged = { [weak self] in self?.devicesChanged() }
        pointer.isGestureActive = { [weak self] in self?.recognizers.values.contains { $0.isActive } ?? false }
        pointer.onPhysicalClick = { [weak self] in self?.cancelGestures() }
        noteFrontApp(NSWorkspace.shared.frontmostApplication)
        touchpad.restart()
        touchpad.watchForDevices()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.noteFrontApp(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.touchpad.restart()
        }
        updates.isEnabled = { [weak self] in self?.config.checksForUpdates ?? false }
        updates.onNew = { [weak self] in self?.present(HUDContent(symbol: "arrow.down.circle.fill", text: "EdgePad \($0) disponible")) }
        updates.start()
        if !pointer.start() {
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                guard let self else { return timer.invalidate() }
                trusted = AXIsProcessTrusted()
                if pointer.start() { timer.invalidate() }
            }
        }
    }

    func stop() {
        cancelGestures()
        keepAwake.stop()
        pointer.release()
        touchpad.stop()
    }

    func requestAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    // MARK: Configuration

    func set(_ action: TapAction, for gesture: Gesture, on zone: Zone) {
        config.set(action, for: gesture, on: zone, app: editedApp)
    }

    func set(_ action: SlideAction, on zone: Zone) { config.set(action, on: zone, app: editedApp) }

    func tapAction(_ gesture: Gesture, on zone: Zone) -> TapAction { shown.taps[zone]?[gesture] ?? .none }
    func slideAction(on zone: Zone) -> SlideAction { shown.slides[zone] ?? .none }
    private var shown: Config { config.resolved(for: editedApp) }

    /// Whether the edited app does the same as in general there. Always false for the general gestures.
    func inherits(_ gesture: Gesture, on zone: Zone) -> Bool {
        editedApp.map { config.inherits(gesture, on: zone, app: $0) } ?? false
    }

    func useGeneral(_ gesture: Gesture, on zone: Zone) {
        if let editedApp { config.useGeneral(gesture, on: zone, app: editedApp) }
    }

    var launchesAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { NSAlert(error: error).runModal() }
        }
    }

    /// Set by the app, which owns the window.
    var openPermissionGuide: () -> Void = {}
    var permissions: Permissions { Permissions(accessibility: trusted, screenRecording: previewsAllowed) }

    func refreshPermissions() {
        let accessibility = AXIsProcessTrusted(), previews = WindowPreviews.isAllowed
        if trusted != accessibility { trusted = accessibility }
        if previewsAllowed != previews { previewsAllowed = previews }
    }

    func loadShortcuts() {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return }
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let names = output.split(separator: "\n").map(String.init).sorted()
            DispatchQueue.main.async { self.shortcuts = names }
        }
    }

    private func apply() {
        cancelGestures()
        if let editedApp, !config.profiles.contains(where: { $0.id == editedApp }) { self.editedApp = nil }
        useActiveConfig()
        do { try store.save(config) } catch { NSLog("EdgePad: could not save the configuration: \(error)") }
    }

    private func useActiveConfig() {
        active = config.resolved(for: frontApp.id)
        dispatcher.config = active
        for id in recognizers.keys { configure(&recognizers[id]!) }
    }

    private func noteFrontApp(_ app: NSRunningApplication?) {
        // Opening the panel must not change what the edges do.
        guard let id = app?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        if app?.activationPolicy == .regular { recorder.visited(id) }
        if frontApp.activated(id, busy: gesturePending) { useActiveConfig() }
    }

    /// Also true between the two taps of a double tap.
    private var gesturePending: Bool { recognizers.values.contains { $0.needsTick } }

    private func configure(_ recognizer: inout GestureRecognizer) {
        recognizer.layout = ZoneLayout(band: config.bandWidth, corner: config.cornerSize)
        recognizer.bindings = active.bindings
        recognizer.pushZones = Set(active.slides.filter { $0.value.isPicker }.keys)
        recognizer.tuning = .init(palmRejection: config.palmRejection)
    }

    // MARK: Gestures

    private func devicesChanged() {
        cancelGestures()
        recognizers = [:]
        for id in touchpad.deviceIDs {
            var recognizer = GestureRecognizer(bindings: [:])
            configure(&recognizer)
            recognizers[id] = recognizer
        }
        trackpadFound = !recognizers.isEmpty
        haptics.use(touchpad.deviceIDs)
    }

    private func received(_ device: UInt64, _ frame: TouchFrame) {
        if !fingerViewers.isEmpty {
            fingers.positions = frame.contacts.map { CGPoint(x: $0.position.x / frame.surface.width, y: $0.position.y / frame.surface.height) }
        }
        let typing = isTyping
        guard let events = recognizers[device]?.process(frame, acceptNew: !typing) else { return }
        logTouch(frame, typing: typing, events)
        handle(events, at: frame.time)
        pointer.hold()
    }

    /// Explains touches near an edge that did or did not start a gesture, to tune the thresholds.
    private func logTouch(_ frame: TouchFrame, typing: Bool, _ events: [GestureEvent]) {
        defer { fingerDown = !frame.contacts.isEmpty }
        guard let contact = frame.contacts.first else { return }
        lastSize = contact.majorAxis
        guard !fingerDown else { return }
        let p = contact.position
        let edge = min(p.x, p.y, frame.surface.width - p.x, frame.surface.height - p.y)
        guard edge < 15 else { return }
        let started = events.contains { if case .began = $0 { true } else { false } }
        log.notice("touch \(edge, format: .fixed(precision: 1), privacy: .public) mm from edge, size \(contact.majorAxis, format: .fixed(precision: 1), privacy: .public), fingers \(frame.contacts.count, privacy: .public), typing \(typing, privacy: .public), started \(started, privacy: .public)")
    }

    private var isTyping: Bool {
        let quiet = [CGEventType.keyDown, .flagsChanged]
            .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? .infinity
        let pressedAt = ProcessInfo.processInfo.systemUptime - quiet
        return quiet < config.palmRejection.typingPause && abs(pressedAt - performer.lastKeySent) > 0.1
    }

    private func cancelGestures() {
        for id in recognizers.keys { handle(recognizers[id]!.cancel()) }
    }

    private func handle(_ events: [GestureEvent], at time: TimeInterval? = nil) {
        for event in events {
            switch event {
            case .began:
                lastLevel = nil
                pointer.freeze()
            case .ended(_, let tapped):
                pointer.release()
                hud.release()
                if tapped { pointer.expectTapClick() }
            case .tapUnused: pointer.replayClick()
            case .holdMoved: break
            case .trigger(let zone, let gesture):
                pointer.discardClick()
                log.notice("\(zone.rawValue, privacy: .public) \(gesture.rawValue, privacy: .public), contact \(self.lastSize, privacy: .public) mm")
            case .slide, .slideAborted: break
            }
            dispatcher.handle(event, at: time)
        }
        if frontApp.settle(busy: gesturePending) { useActiveConfig() }
        updateTicker()
    }

    /// The timer only exists while something is pending, so the app is idle otherwise.
    private func updateTicker() {
        let needed = recognizers.values.contains { $0.needsTick }
        if !needed {
            ticker?.invalidate()
            ticker = nil
        } else if ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                for id in recognizers.keys { handle(recognizers[id]!.tick(now, acceptNew: !self.isTyping)) }
            }
        }
    }

    // MARK: Feedback

    private func show(_ feedback: Feedback) {
        switch feedback {
        case .level(let kind, let value):
            let atLimit = value == 0 || value == 1
            if atLimit, lastLevel != value { feel(.strong) }
            lastLevel = value
            present(.level(kind, value))
        case .unavailable(let kind):
            present(HUDContent(symbol: kind.action.symbol, text: "\(kind.action.title): no disponible aquí"))
        case .step(let action, let direction):
            feel(.light)
            if action.isPicker { return }
            present(trusted ? HUDContent(symbol: action.stepSymbol(direction), text: action.stepTitle(direction)) : .missingPermission)
        case .action(.keepAwake(let minutes)) where keepAwake.isActive:
            feel(.strong)
            present(.keepAwake(from: minutes, chosen: 0))
        case .choice(.keepAwake(let minutes), let index):
            feel(.light)
            present(.keepAwake(from: minutes, chosen: index))
        case .choice: break
        case .action(.mute) where Audio.output.muted != nil:
            feel(.strong)
            present(.level(.volume, Audio.output.muted == true ? 0 : Audio.output.volume ?? 0))
        case .action(let action):
            feel(.strong)
            present(!trusted && Performer.needsAccessibility(action)
                ? .missingPermission
                : HUDContent(symbol: action.symbol, text: performer.status(of: action) ?? action.title))
        }
    }

    private func present(_ content: HUDContent) {
        // While a value can still be chosen, the card waits for the finger to lift.
        let holding = content.options != nil && recognizers.values.contains { $0.isActive }
        if config.showHUD || content == .missingPermission { hud.show(content, staying: holding) }
    }

    private func feel(_ strength: Haptics.Strength) { if config.haptics { haptics.play(strength) } }
}
