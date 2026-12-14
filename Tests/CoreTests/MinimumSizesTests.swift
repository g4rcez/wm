import CoreGraphics
import Testing
@testable import Core

struct MinimumSizesTests {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let rightQuarter = CGRect(x: 750, y: 0, width: 250, height: 600)

    private func sizes(width: CGFloat) -> MinimumSizes {
        var sizes = MinimumSizes()
        _ = sizes.record(1, actual: CGSize(width: width, height: 600), sent: rightQuarter.size)
        return sizes
    }

    @Test func aWindowThatKeptItsWidthIsAskedForItsTileWhereItFits() {
        #expect(sizes(width: 400).fitted(1, target: rightQuarter, area: area) == CGRect(x: 600, y: 0, width: 250, height: 600))
    }

    @Test func aWindowWiderThanTheScreenStartsAtItsLeftEdge() {
        #expect(sizes(width: 1400).fitted(1, target: rightQuarter, area: area) == CGRect(x: 0, y: 0, width: 250, height: 600))
    }

    @Test func aWindowThatIsSeenSmallerIsNotHeldToTheSize() {
        var sizes = sizes(width: 400)
        sizes.observe(1, actual: CGSize(width: 398, height: 600))
        #expect(sizes.fitted(1, target: rightQuarter, area: area).minX == 600)
        sizes.observe(1, actual: CGSize(width: 250, height: 600))
        #expect(sizes.fitted(1, target: rightQuarter, area: area) == rightQuarter)
    }

    @Test func aTileThatIsOffTheScreenStaysWhereItIs() {
        let parked = CGRect(x: -242, y: 0, width: 250, height: 600)
        #expect(sizes(width: 400).fitted(1, target: parked, area: area) == parked)
    }

    @Test func aTileThatIsBigEnoughIsNotChanged() {
        let whole = CGRect(x: 0, y: 0, width: 500, height: 600)
        #expect(sizes(width: 400).fitted(1, target: whole, area: area) == whole)
    }

    @Test func anotherWindowOrAForgottenOneKeepsItsTile() {
        var sizes = sizes(width: 400)
        #expect(sizes.fitted(2, target: rightQuarter, area: area) == rightQuarter)
        sizes.forget(1)
        #expect(sizes.fitted(1, target: rightQuarter, area: area) == rightQuarter)
    }

    @Test func onlyASideThatIsLargerThanWhatWasSentIsAMinimum() {
        var sizes = MinimumSizes()
        let sent = CGSize(width: 250, height: 600)
        let close = sizes.record(1, actual: CGSize(width: 248, height: 603), sent: sent)
        #expect(!close)
        let first = sizes.record(1, actual: CGSize(width: 400, height: 600), sent: sent)
        #expect(first)
        let again = sizes.record(1, actual: CGSize(width: 400, height: 600), sent: sent)
        #expect(!again)
    }
}
