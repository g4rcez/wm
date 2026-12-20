import CoreGraphics
import Testing
@testable import Core

@Suite("Workspace HUD content")
struct WorkspaceHUDTests {
    private let area = CGRect(x: 0, y: 30, width: 1600, height: 900)

    @Test func eachAppShowsOnceInTheOrderOfItsFirstWindow() {
        let content = HUDModel.content(workspace: "2", windows: [
            HUDWindow(bundleID: "com.apple.Safari", appName: "Safari", frame: CGRect(x: 0, y: 30, width: 800, height: 900)),
            HUDWindow(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", frame: CGRect(x: 800, y: 30, width: 800, height: 450)),
            HUDWindow(bundleID: "com.apple.Safari", appName: "Safari", frame: CGRect(x: 800, y: 480, width: 800, height: 450)),
        ], area: area)
        #expect(content.icons.map(\.name) == ["Safari", "Slack"])
        #expect(content.tiles.count == 3)
    }

    @Test func aWindowIsARectangleOfTheUnitSquare() {
        let content = HUDModel.content(workspace: "1", windows: [
            HUDWindow(bundleID: "a", appName: "A", frame: CGRect(x: 800, y: 480, width: 800, height: 450)),
        ], area: area)
        #expect(content.tiles[0].rect == CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
        #expect(abs(content.aspect - 16.0 / 9.0) < 0.001)
    }

    @Test func aWindowOutsideTheAreaHasNoSize() {
        let parked = HUDWindow(bundleID: "a", appName: "A", frame: CGRect(x: 5000, y: 5000, width: 800, height: 600))
        let content = HUDModel.content(workspace: "1", windows: [parked], area: area)
        #expect(content.tiles[0].rect == .zero)
        #expect(content.icons.count == 1)
    }

    @Test func aFrameThatPassesTheEdgeIsCut() {
        let wide = HUDWindow(bundleID: "a", appName: "A", frame: CGRect(x: 1200, y: 30, width: 800, height: 900))
        let content = HUDModel.content(workspace: "1", windows: [wide], area: area)
        #expect(content.tiles[0].rect == CGRect(x: 0.75, y: 0, width: 0.25, height: 1))
    }

    @Test func anEmptyWorkspaceHasNoIcons() {
        let content = HUDModel.content(workspace: "9", windows: [], area: area)
        #expect(content.icons.isEmpty)
        #expect(content.tiles.isEmpty)
    }

    @Test func theNameOfAnAppWithoutOneIsItsBundleId() {
        let content = HUDModel.content(workspace: "1", windows: [HUDWindow(bundleID: "org.x.Tool", appName: "", frame: area)], area: area)
        #expect(content.icons.map(\.name) == ["org.x.Tool"])
    }

    @Test func theIconKnowsWhenItsFirstWindowFloats() {
        let content = HUDModel.content(workspace: "1", windows: [
            HUDWindow(bundleID: "a", appName: "A", frame: area, floating: true),
            HUDWindow(bundleID: "a", appName: "A", frame: area, floating: false),
        ], area: area)
        #expect(content.icons.map(\.floating) == [true])
    }

    @Test func rectsAreFlippedForDrawingFromTheBottom() {
        let content = HUDModel.content(workspace: "1", windows: [
            HUDWindow(bundleID: "a", appName: "A", frame: CGRect(x: 0, y: 30, width: 800, height: 450)),
        ], area: area)
        // The top half of the screen is the top half of the picture, which is the upper half in a view with y up.
        #expect(content.rects(in: CGSize(width: 160, height: 90)) == [CGRect(x: 0, y: 45, width: 80, height: 45)])
    }

    @Test func settingsHaveTheirDefaults() {
        let settings = HUDSettings()
        #expect(!settings.enabled)
        #expect(settings.style == .icons)
        #expect(settings.position == .bottom)
        #expect(settings.duration == 1.2)
    }
}
