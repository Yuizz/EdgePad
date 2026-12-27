public enum PermissionStep: CaseIterable, Sendable { case accessibility, screenRecording }

/// Which permissions are granted, and which one to ask for: never two at once.
public struct Permissions: Equatable, Sendable {
    public var accessibility: Bool
    public var screenRecording: Bool

    public init(accessibility: Bool, screenRecording: Bool) {
        self.accessibility = accessibility
        self.screenRecording = screenRecording
    }

    public var next: PermissionStep? { PermissionStep.allCases.first { !has($0) } }
    public func has(_ step: PermissionStep) -> Bool { step == .accessibility ? accessibility : screenRecording }

    /// Screen recording is optional: it only matters to the app switcher and can be skipped.
    public func needsGuide(usesSwitcher: Bool, skippedRecording: Bool) -> Bool {
        !accessibility || (!screenRecording && usesSwitcher && !skippedRecording)
    }
}
