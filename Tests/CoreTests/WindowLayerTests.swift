import Core
import Testing

@Suite struct WindowLayerTests {
    @Test func layerZeroIsInFrontAndTheLargestLayerIsStillAboveNormalWindows() {
        #expect(WindowLayer.levels(of: [0, 5, 2_147_483_647]) == [2_147_483_647: 1, 5: 2, 0: 3])
    }

    @Test func noLayersNeedNoLevels() {
        #expect(WindowLayer.levels(of: []) == [:])
    }

    @Test func manyLayersStayBelowThePanelsOfWm() {
        let levels = WindowLayer.levels(of: Set(0..<150))
        #expect(levels[0] == 98)
        #expect(levels[149] == 1)
    }
}
