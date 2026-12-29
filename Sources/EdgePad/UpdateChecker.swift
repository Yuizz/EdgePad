import AppKit
import EdgePadCore
import os

/// Asks GitHub once a day for the latest release. It only tells the user: nothing is downloaded or installed.
final class UpdateChecker: ObservableObject {
    static let page = URL(string: "https://github.com/Yuizz/EdgePad/releases/latest")!
    private static let latest = URL(string: "https://api.github.com/repos/Yuizz/EdgePad/releases/latest")!
    private static let announcedKey = "announcedUpdate"

    @Published private(set) var available: Version?
    var isEnabled: () -> Bool = { true }
    /// Called once per version, also across launches.
    var onNew: (Version) -> Void = { _ in }

    private let current: Version?
    private let session = URLSession(configuration: .ephemeral)
    private var lastAnswer: Date?
    private var timer: Timer?

    /// Without a version, as when run outside the app bundle, there is nothing to compare.
    init(current: Version? = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(Version.init)) {
        self.current = current
    }

    func start() {
        // Hourly, so a day without network or asleep is made up for soon.
        timer = Timer.scheduledTimer(withTimeInterval: 3_600, repeats: true) { [weak self] _ in self?.checkIfDue() }
        timer?.tolerance = 300
        checkIfDue()
    }

    func checkIfDue() {
        guard isEnabled(), Updates.isDue(lastAnswer: lastAnswer, now: .now) else { return }
        check()
    }

    func check(done: @escaping (String) -> Void = { _ in }) {
        guard let current else { return done("no version to compare") }
        var request = URLRequest(url: Self.latest, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("EdgePad", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard status == 200, let data else {
                    return done("no answer: \(status.map(String.init) ?? error?.localizedDescription ?? "unknown")")
                }
                lastAnswer = .now
                available = Updates.newer(than: current, in: data)
                if let available, isEnabled(), UserDefaults.standard.string(forKey: Self.announcedKey) != available.description {
                    UserDefaults.standard.set(available.description, forKey: Self.announcedKey)
                    onNew(available)
                }
                done("current \(current), newer: \(available?.description ?? "none")")
            }
        }.resume()
    }

    func openPage() { NSWorkspace.shared.open(Self.page) }

    /// For drawing the interface without the network.
    static func sample(_ version: String) -> UpdateChecker {
        let checker = UpdateChecker(current: nil)
        checker.available = Version(version)
        return checker
    }
}
