import CoreGraphics
import Testing
@testable import Core

@Test func aPictureSlideShowsTheWindowsThatAreInSightAtOneEnd() {
    let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
    func at(_ x: Double) -> CGRect { CGRect(x: x, y: 0, width: 400, height: 800) }
    let shown = PictureSlide.shown(
        from: [1: at(-390), 2: at(10), 3: at(2000), 4: at(100)],
        to: [1: at(0), 2: at(1400), 3: at(1600), 4: at(100), 5: at(0)], in: area)
    // 1 comes in, 2 leaves, 4 stays; 3 is out of sight at both ends and 5 has no start.
    #expect(Set(shown.keys) == [1, 2, 4])
    #expect(shown[1] == PictureSlide.Move(from: at(-390), to: at(0)))
    #expect(PictureSlide.duration(rate: 20) == 0.5)
}

@Test func aPictureSlideCapturesWhatShowsAndReusesWhatDoesNot() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let window = CGSize(width: 800, height: 800), pixels = CGSize(width: 1600, height: 1600)
    func source(_ x: Double, earlier: CGSize?, screens: [CGRect]? = nil) -> PictureSlide.Source {
        PictureSlide.source(of: CGRect(origin: CGPoint(x: x, y: 50), size: window), screens: screens ?? [screen], earlier: earlier)
    }
    #expect(source(0, earlier: nil) == .screen)
    #expect(source(-792, earlier: pixels) == .earlier(visible: CGRect(x: 0, y: 50, width: 8, height: 800)))
    #expect(source(3000, earlier: pixels) == .earlier(visible: nil))
    // No picture yet, or one from before a resize: a full capture.
    #expect(source(-792, earlier: nil) == .capture)
    #expect(source(-792, earlier: CGSize(width: 1000, height: 1600)) == .capture)
    // Parts on two screens: the earlier picture alone.
    let second = CGRect(x: 1440, y: 0, width: 1440, height: 900)
    #expect(source(1000, earlier: pixels, screens: [screen, second]) == .earlier(visible: nil))
}
