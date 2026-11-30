import CoreGraphics
import Testing
@testable import Core

@Test func frameWritesUseAsFewCallsAsTheSizeChangeAllows() {
    let old = CGSize(width: 500, height: 400)
    func order(_ width: Double, _ height: Double) -> [FrameWrite] {
        FrameWrite.order(from: old, to: CGSize(width: width, height: height))
    }
    #expect(FrameWrite.order(from: nil, to: old) == [.size, .position, .size])
    #expect(order(500, 400) == [.position])
    #expect(order(600, 400) == [.position, .size])
    #expect(order(400, 400) == [.size, .position])
    #expect(order(600, 300) == [.size, .position, .size])
}
