import Foundation
import IOKit.pwr_mgt
import SwiftUI

/// Prevents the display and the Mac from sleeping, optionally for a limited time.
final class KeepAwake: ObservableObject {
    /// Minutes offered in the menus; nil has no limit.
    static let options: [Int?] = [nil, 15, 30, 60, 120, 240, 480]

    /// The options with the default one first, in the order a drag walks them.
    static func choices(startingAt minutes: Int?) -> [Int?] { [minutes] + options.filter { $0 != minutes } }

    @Published private(set) var isActive = false
    @Published private(set) var until: Date?
    private var assertion: IOPMAssertionID = 0
    private var ticker: Timer?

    func start(minutes: Int?) {
        stop()
        guard IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "EdgePad" as CFString, &assertion
        ) == kIOReturnSuccess else { return }
        isActive = true
        guard let minutes else { return }
        until = .now + Double(minutes) * 60
        // Also refreshes the time left. In common modes, so it runs while a menu is open.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        until = nil
        if isActive { IOPMAssertionRelease(assertion) }
        isActive = false
    }

    private func tick() {
        guard let until, until > .now else { return stop() }
        objectWillChange.send()
    }

    /// Time left, like "45 min" or "1:20 h"; nil without a limit.
    var remaining: String? {
        guard let until else { return nil }
        let minutes = max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))
        return minutes < 60 ? "\(minutes) min" : String(format: "%d:%02d h", minutes / 60, minutes % 60)
    }

    var summary: String { remaining ?? "siempre" }

    static func shortLabel(_ minutes: Int?) -> String {
        guard let minutes else { return "∞" }
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
    }

    static func label(_ minutes: Int?) -> String {
        guard let minutes else { return "siempre" }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h"
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Shows whether the Mac is kept awake, and starts or stops it.
struct KeepAwakeCard: View {
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(keepAwake.isActive ? AnyShapeStyle(Color.accentColor.opacity(0.35)) : AnyShapeStyle(.primary.opacity(0.08)), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text("Mantener la Mac activa").font(.callout.weight(.medium))
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if keepAwake.isActive {
                Button("Detener") { keepAwake.stop() }
            } else {
                Menu("Activar") {
                    ForEach(KeepAwake.options, id: \.self) { minutes in
                        Button(KeepAwake.label(minutes).capitalizedFirst) { keepAwake.start(minutes: minutes) }
                    }
                }
                .fixedSize()
            }
        }
        .padding(8)
        .modifier(CardStyle())
    }

    private var status: String {
        guard keepAwake.isActive else { return "Reposo normal" }
        return keepAwake.remaining.map { "Quedan \($0)" } ?? "Siempre, hasta que la detengas"
    }
}
