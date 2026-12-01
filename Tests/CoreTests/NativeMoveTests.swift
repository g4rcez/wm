import CoreGraphics
import Testing

@testable import Core

struct NativeMoveTests {
    private let base = CGRect(x: 100, y: 100, width: 800, height: 600)

    @Test func oneChangeIsDrawnByTheApp() {
        let moved = FrameWrite.glide(from: base, to: base.offsetBy(dx: 50, dy: 0))
        #expect(moved?.jump == [] && moved?.glide == .position)
        let resized = FrameWrite.glide(from: base, to: CGRect(x: 100, y: 100, width: 400, height: 600))
        #expect(resized?.jump == [] && resized?.glide == .size)
        #expect(FrameWrite.glide(from: base, to: base) == nil)
    }

    @Test func aWindowThatShrinksTakesItsSizeAndThenSlides() {
        let plan = FrameWrite.glide(from: base, to: CGRect(x: 500, y: 100, width: 400, height: 600))
        #expect(plan?.jump == [.size] && plan?.glide == .position)
    }

    @Test func aWindowThatGrowsInAnyDirectionMovesAndThenGrows() {
        for size in [CGSize(width: 1000, height: 700), CGSize(width: 400, height: 700), CGSize(width: 1000, height: 300)] {
            let plan = FrameWrite.glide(from: base, to: CGRect(origin: .zero, size: size))
            #expect(plan?.jump == [.position] && plan?.glide == .size)
        }
    }

    @Test func handingOverPutsEveryWindowAtItsTargetAndSaysWhereItWas() {
        var animator = Animator()
        let goal = base.offsetBy(dx: 300, dy: 0)
        animator.setTargets([1: base, 2: base])
        animator.setTargets([1: goal, 2: base])
        #expect(animator.handOver() == [1: base])
        #expect(animator.isSettled && animator.frames == [1: goal, 2: base])
        #expect(animator.handOver().isEmpty)
    }

    @Test func theStatusSaysWhoDrawsTheMoves() {
        var settings = Settings()
        settings.animations.windows.native = true
        #expect(settings.animationStatus().first?.detail == "native (each app draws its moves)")
    }
}
