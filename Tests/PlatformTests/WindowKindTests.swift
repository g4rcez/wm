import CoreGraphics
import Testing
@testable import Platform

@Suite struct WindowKindTests {
    private func kind(
        _ subrole: String, title: String, buttons: Bool = true, resizable: Bool = true, menuOnly: Bool = false
    ) -> WindowInfo.Kind {
        var info = WindowInfo(
            id: 1, pid: 1, bundleID: "a", appName: "A", title: title, role: "AXWindow", subrole: subrole, identifier: "",
            frame: CGRect(x: 0, y: 0, width: 100, height: 100), isMinimized: false, isFullscreen: false
        )
        info.hasTitleButtons = buttons
        info.isResizable = resizable
        info.holdsOnlyMenu = menuOnly
        return info.kind
    }

    @Test func aSystemDialogWithoutATitleIsAHelper() {
        #expect(kind("AXSystemDialog", title: "") == .ignored)
        #expect(kind("AXSystemDialog", title: "Force Quit Applications") == .floating)
        #expect(kind("AXDialog", title: "") == .floating)
        #expect(kind("AXStandardWindow", title: "") == .standard)
    }

    @Test func aStandardWindowThatIsNeitherTitledNorResizableIsAPopup() {
        // Some apps draw a context menu in a window like this.
        #expect(kind("AXStandardWindow", title: "", buttons: false, resizable: false) == .ignored)
    }

    @Test func aWindowWithoutButtonsThatHoldsOnlyAMenuIsAPopupEvenWhenResizable() {
        #expect(kind("AXStandardWindow", title: "", buttons: false, resizable: true, menuOnly: true) == .ignored)
    }

    @Test func aWindowWithButtonsIsNeverAPopup() {
        #expect(kind("AXStandardWindow", title: "", buttons: true, resizable: false, menuOnly: true) == .standard)
    }

    @Test func aBorderlessButResizableWindowStaysTiled() {
        #expect(kind("AXStandardWindow", title: "", buttons: false, resizable: true) == .standard)
    }

    @Test func aFixedSizeWindowWithButtonsStaysTiled() {
        #expect(kind("AXStandardWindow", title: "Settings", buttons: true, resizable: false) == .standard)
    }

    @Test func theButtonRuleIsOnlyForStandardWindows() {
        #expect(kind("AXDialog", title: "", buttons: false, resizable: false) == .floating)
        #expect(kind("AXFloatingWindow", title: "", buttons: false, resizable: false) == .floating)
    }
}
