import CoreGraphics
import Foundation
import Testing
@testable import Core

struct WorkspaceSlideTests {
    private let viewport = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let target = CGRect(x: 100, y: 50, width: 400, height: 300)
    private let all: Set<Direction> = [.left, .right, .down]

    @Test func numbersAreComparedByValueAndNamesInFinderOrder() {
        #expect(WorkspaceSlide.isForward(from: "2", to: "10"))
        #expect(!WorkspaceSlide.isForward(from: "10", to: "2"))
        #expect(WorkspaceSlide.isForward(from: "web", to: "work"))
        #expect(!WorkspaceSlide.isForward(from: "work", to: "web"))
        #expect(WorkspaceSlide.isForward(from: "1", to: "a"))
    }

    @Test func aLaterWorkspaceSlidesInFromTheRight() {
        let start = WorkspaceSlide.start(of: target, viewport: viewport, style: .slide, forward: true, freeEdges: all)
        #expect(start == CGRect(x: 999, y: 50, width: 400, height: 300))
    }

    @Test func anEarlierWorkspaceSlidesInFromTheLeft() {
        let start = WorkspaceSlide.start(of: target, viewport: viewport, style: .slide, forward: false, freeEdges: all)
        #expect(start == CGRect(x: -399, y: 50, width: 400, height: 300))
    }

    @Test func aSideWithANeighbourMonitorIsNotUsed() {
        let noRight = WorkspaceSlide.start(of: target, viewport: viewport, style: .slide, forward: true, freeEdges: [.left, .down])
        #expect(noRight == CGRect(x: -399, y: 50, width: 400, height: 300))
        let neither = WorkspaceSlide.start(of: target, viewport: viewport, style: .slide, forward: true, freeEdges: [.down])
        #expect(neither == nil)
    }

    @Test func slidevertComesFromTheBottomWhenItIsFree() {
        let start = WorkspaceSlide.start(of: target, viewport: viewport, style: .slidevert, forward: false, freeEdges: all)
        #expect(start == CGRect(x: 100, y: 799, width: 400, height: 300))
        let blocked = WorkspaceSlide.start(of: target, viewport: viewport, style: .slidevert, forward: true, freeEdges: [.left, .right])
        #expect(blocked == nil)
    }

    @Test func noneNeverSlides() {
        #expect(WorkspaceSlide.start(of: target, viewport: viewport, style: .none, forward: true, freeEdges: all) == nil)
    }

    @Test func aWindowAlreadyAtTheStartJumps() {
        let atEdge = CGRect(x: 999, y: 0, width: 100, height: 100)
        #expect(WorkspaceSlide.start(of: atEdge, viewport: viewport, style: .slide, forward: true, freeEdges: all) == nil)
    }

    @Test func aSwitchMovesTheWholeScreenOneViewportToTheLeft() {
        let leaving = CGRect(x: 0, y: 0, width: 500, height: 800)
        let moves = WorkspaceSlide.transition(outgoing: [1: leaving], incoming: [2: target], viewport: viewport, style: .slide, forward: true)
        #expect(moves[1] == PictureSlide.Move(from: leaving, to: CGRect(x: -1000, y: 0, width: 500, height: 800)))
        #expect(moves[2] == PictureSlide.Move(from: CGRect(x: 1100, y: 50, width: 400, height: 300), to: target))
    }

    @Test func anEarlierWorkspaceMovesTheScreenToTheRight() {
        let moves = WorkspaceSlide.transition(outgoing: [1: target], incoming: [:], viewport: viewport, style: .slide, forward: false)
        #expect(moves[1]?.to == CGRect(x: 1100, y: 50, width: 400, height: 300))
    }

    @Test func slidevertMovesTheScreenUpAndTheNewOnesComeFromTheBottom() {
        let moves = WorkspaceSlide.transition(outgoing: [1: target], incoming: [2: target], viewport: viewport, style: .slidevert, forward: true)
        #expect(moves[1]?.to == CGRect(x: 100, y: -750, width: 400, height: 300))
        #expect(moves[2]?.from == CGRect(x: 100, y: 850, width: 400, height: 300))
    }

    @Test func noStyleGivesNoTransition() {
        #expect(WorkspaceSlide.transition(outgoing: [1: target], incoming: [2: target], viewport: viewport, style: .none, forward: true).isEmpty)
    }
}
