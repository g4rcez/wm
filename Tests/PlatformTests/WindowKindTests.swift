import CoreGraphics
import Testing
@testable import Platform

@Suite struct WindowKindTests {
    private func kind(_ subrole: String, title: String) -> WindowInfo.Kind {
        WindowInfo(
            id: 1, pid: 1, bundleID: "a", appName: "A", title: title, role: "AXWindow", subrole: subrole, identifier: "",
            frame: CGRect(x: 0, y: 0, width: 100, height: 100), isMinimized: false, isFullscreen: false
        ).kind
    }

    @Test func aSystemDialogWithoutATitleIsAHelper() {
        #expect(kind("AXSystemDialog", title: "") == .ignored)
        #expect(kind("AXSystemDialog", title: "Force Quit Applications") == .floating)
        #expect(kind("AXDialog", title: "") == .floating)
        #expect(kind("AXStandardWindow", title: "") == .standard)
    }
}
