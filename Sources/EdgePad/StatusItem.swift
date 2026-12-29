import AppKit
import Combine
import EdgePadCore
import SwiftUI

/// Menu bar icon: a click opens the panel, a right click a short menu.
final class StatusItem: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: AppModel
    private let openSettings: () -> Void
    private let popover = NSPopover()
    private var updates: AnyCancellable?

    init(model: AppModel, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        super.init()
        let host = NSHostingController(rootView: QuickPanel(model: model) { [weak self] in self?.showSettings() })
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.delegate = self
        item.button?.imagePosition = .imageLeading
        // Fires before the change is stored, so read it on the next turn of the run loop.
        updates = model.keepAwake.objectWillChange.map { _ in }
            .merge(with: model.updates.$available.map { _ in }, model.$config.map(\.checksForUpdates).removeDuplicates().map { _ in })
            .receive(on: DispatchQueue.main).sink { [weak self] in self?.updateIcon() }
        updateIcon()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// The app icon in one color: ridges coming out of the right edge, the inner ones thicker.
    static let ridges = NSImage(size: NSSize(width: 12, height: 18), flipped: false) { _ in
        NSColor.black.set()
        let ridges: [(rx: Double, ry: Double, width: Double, reach: Double)] = [(2.1, 2.5, 2.4, 90), (5.5, 5.9, 2.4, 90), (9.2, 8.3, 1, 62)]
        for ridge in ridges {
            // Half an ellipse open to the right; `reach` is how far it goes from its leftmost point, in degrees.
            let path = NSBezierPath()
            path.appendArc(withCenter: .zero, radius: 1, startAngle: 180 - ridge.reach, endAngle: 180 + ridge.reach)
            var transform = AffineTransform(translationByX: 10.6, byY: 9)
            transform.scale(x: ridge.rx, y: ridge.ry)
            path.transform(using: transform)
            path.lineWidth = ridge.width
            path.lineCapStyle = .round
            path.stroke()
        }
        return true
    }

    private var newVersion: String? { model.config.checksForUpdates ? model.updates.available?.description : nil }

    /// Next to the icon: a cup, and the time left if there is a limit, while the Mac is kept awake, and an
    /// arrow while there is a newer release.
    private func updateIcon() {
        let awake = model.keepAwake
        let cup = awake.isActive ? NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil) : nil
        let arrow = newVersion == nil ? nil : NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        let images = [Self.ridges] + [arrow, cup].compactMap { $0 }
        let gap = 5.0
        let size = NSSize(width: images.map(\.size.width).reduce(gap * Double(images.count - 1), +), height: images.map(\.size.height).max() ?? 0)
        let icon = NSImage(size: size, flipped: false) { _ in
            var x = 0.0
            for image in images {
                image.draw(in: NSRect(x: x, y: (size.height - image.size.height) / 2, width: image.size.width, height: image.size.height))
                x += image.size.width + gap
            }
            return true
        }
        icon.isTemplate = true
        item.button?.image = icon
        item.button?.title = awake.remaining.map { " " + $0 } ?? ""
        let state = (awake.isActive ? "EdgePad, Mac activa: \(awake.summary)" : "EdgePad")
            + (newVersion.map { ", versión \($0) disponible" } ?? "")
        item.button?.toolTip = state
        item.button?.setAccessibilityLabel(state)
    }

    func popoverWillShow(_ notification: Notification) { model.fingerViewers.insert(ObjectIdentifier(self)) }
    func popoverDidClose(_ notification: Notification) { model.fingerViewers.remove(ObjectIdentifier(self)) }

    @objc private func clicked() {
        guard let button = item.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            if let newVersion {
                menu.addItem(withTitle: "Ver EdgePad \(newVersion)…", action: #selector(openUpdate), keyEquivalent: "").target = self
            }
            if model.keepAwake.isActive {
                menu.addItem(withTitle: "Permitir el reposo", action: #selector(allowSleep), keyEquivalent: "").target = self
            }
            menu.addItem(withTitle: "Ajustes…", action: #selector(showSettings), keyEquivalent: ",").target = self
            menu.addItem(withTitle: "Salir de EdgePad", action: #selector(NSApplication.terminate), keyEquivalent: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func openUpdate() { model.updates.openPage() }

    @objc private func allowSleep() { model.keepAwake.stop() }

    @objc private func showSettings() {
        popover.performClose(nil)
        openSettings()
    }
}

extension AppModel {
    /// Main thing a zone does, for compact places.
    func summary(of zone: Zone) -> String {
        if zone.gestures.contains(.slide), slideAction(on: zone) != .none { return slideAction(on: zone).title }
        return firstTap(on: zone)?.title ?? "Sin asignar"
    }

    func summarySymbol(of zone: Zone) -> String? {
        if zone.gestures.contains(.slide), slideAction(on: zone) != .none { return slideAction(on: zone).symbol }
        return firstTap(on: zone)?.symbol
    }

    private func firstTap(on zone: Zone) -> TapAction? {
        zone.gestures.filter { $0 != .slide }.map { tapAction($0, on: zone) }.first { $0 != .none }
    }
}
