import Testing
@testable import EdgePadCore

@Test(arguments: [
    (false, false, PermissionStep?.some(.accessibility)),
    (false, true, .accessibility),
    (true, false, .screenRecording),
    (true, true, nil),
])
func permissionsAreAskedOneAtATimeInOrder(accessibility: Bool, screenRecording: Bool, expected: PermissionStep?) {
    #expect(Permissions(accessibility: accessibility, screenRecording: screenRecording).next == expected)
}

@Test func theGuideOpensOnItsOwnOnlyWhenItIsNeeded() {
    func opens(_ a: Bool, _ s: Bool, switcher: Bool = true, skipped: Bool = false) -> Bool {
        Permissions(accessibility: a, screenRecording: s).needsGuide(usesSwitcher: switcher, skippedRecording: skipped)
    }
    #expect(opens(false, true, switcher: false, skipped: true))
    #expect(opens(true, false))
    #expect(!opens(true, false, switcher: false))
    #expect(!opens(true, false, skipped: true))
    #expect(!opens(true, true))
}
