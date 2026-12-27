import AppKit
import EdgePadCore
import QuartzCore

/// `--bench`: drives the real indicator and switcher on screen for a few seconds and prints what each
/// costs the main thread. Levels are only written back to their own value, and no app is switched.
enum InterfaceBenchmark {
    static func run() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let levels = Levels()
        for kind in LevelKind.allCases {
            guard let value = levels.level(kind) else { continue }
            time("read \(kind)") { _ = levels.level(kind) }
            time("write \(kind)") { levels.setLevel(kind, value) }
        }
        time("volume content") { _ = HUDContent.level(.volume, 0.5) }

        let hud = HUD()
        hud.show(.level(.volume, 0.5))
        wait(0.6)
        time("show the same level") { hud.show(.level(.volume, 0.5)) }
        measure("slider") {
            for step in 0..<240 {
                hud.show(.level(.volume, 0.5 + 0.45 * sin(Double(step) / 30)))
                wait(1.0 / 120)
            }
        }
        // Like a finger on the trackpad: frames arrive from another thread whether or not the last one was
        // handled. The volume is written back to its own value, once as it was done before and once as now.
        if let volume = levels.level(.volume) {
            finger("finger, writing while drawing", hud) { Audio.output.volume = volume }
            finger("finger, writing aside", hud) { levels.setLevel(.volume, volume) }
        }
        let switcher = AppSwitcher()
        for _ in 1...2 {
            guard let start = switcher.open() else { return }
            wait(0.5)
            measure("switcher") {
                for index in 0..<start.count { switcher.select(index); wait(0.07) }
            }
            switcher.close(commit: false)
            wait(0.5)
        }
    }

    private static func finger(_ name: String, _ hud: HUD, write: @escaping () -> Void) {
        var drawn = CACurrentMediaTime(), longest = 0.0, late = 0.0, draws = 0, handled = false
        // Drawing happens right before the run loop goes to sleep.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { _, _ in
            guard handled else { return }
            let now = CACurrentMediaTime()
            longest = max(longest, now - drawn)
            drawn = now
            draws += 1
            handled = false
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        DispatchQueue.global(qos: .userInteractive).async {
            for step in 0..<250 {
                let sent = CACurrentMediaTime()
                DispatchQueue.main.async {
                    late = max(late, CACurrentMediaTime() - sent)
                    write()
                    hud.show(.level(.volume, 0.5 + 0.45 * sin(Double(step) / 30)))
                    handled = true
                }
                usleep(8000)
            }
        }
        wait(3.5)
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        print(String(format: "%@: %d draws, longest freeze %.0f ms, finger handled up to %.0f ms late", name, draws, longest * 1000, late * 1000))
    }

    private static func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
    private static func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }

    private static func time(_ name: String, _ work: () -> Void) {
        let all = (0..<40).map { _ in
            let start = CACurrentMediaTime()
            work()
            return (CACurrentMediaTime() - start) * 1000
        }.sorted()
        print(String(format: "%@: median %.2f ms, worst %.2f ms", name, all[20], all[39]))
    }

    private static func measure(_ name: String, _ work: () -> Void) {
        let start = CACurrentMediaTime(), used = cpu()
        work()
        let wall = (CACurrentMediaTime() - start) * 1000
        print(String(format: "%@: %.0f ms of CPU in %.0f ms (%.0f%%)", name, cpu() - used, wall, (cpu() - used) / wall * 100))
    }
}
