import AppKit
import Core
import Testing
@testable import Platform

@MainActor
@Suite struct HintViewTests {
    /// The active scroll area, 200 by 200 points, as it is drawn.
    private func draw(_ colors: HintSettings) throws -> NSBitmapImageRep {
        let view = HintView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        view.display = view.frame
        view.content = HintContent(areas: [AreaBadge(frame: view.frame, number: 1, active: true)], colors: colors)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    @Test func theActiveScrollAreaHasABorderAndAClearInside() throws {
        let bitmap = try draw(HintSettings())
        #expect(try #require(bitmap.colorAt(x: 100, y: 100)).alphaComponent == 0)
        #expect(try #require(bitmap.colorAt(x: 2, y: 100)).alphaComponent > 0.9)
        #expect(try #require(bitmap.colorAt(x: 8, y: 100)).alphaComponent == 0)
    }

    @Test func theBorderHasTheColorAndTheWidthOfTheSettings() throws {
        var colors = HintSettings()
        colors.area = Color(red: 1, green: 1, blue: 0)
        colors.scrollBorderWidth = 10
        let bitmap = try draw(colors)
        let border = try #require(bitmap.colorAt(x: 8, y: 100))
        #expect(border.alphaComponent > 0.9)
        #expect(border.redComponent > 0.9)
        #expect(border.blueComponent < 0.4)
        #expect(try #require(bitmap.colorAt(x: 13, y: 100)).alphaComponent == 0)
    }
}
