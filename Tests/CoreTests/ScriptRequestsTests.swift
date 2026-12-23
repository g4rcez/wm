import CoreGraphics
import Foundation
import Testing
@testable import Core

/// The requests as a reference: `#expect` and `#require` cannot call a mutating method.
private final class Desk {
    private var requests = ScriptRequests()
    func ask(_ request: ScriptRequest, answered: ScriptRequest?, in workspace: String) -> Int? {
        requests.ask(request, answered: answered, in: workspace)
    }
    func receive(_ answer: ScriptAnswer, id: Int, in workspace: String) -> ScriptRequests.Result? {
        requests.receive(answer, id: id, in: workspace)
    }
    func wait(in workspace: String, hasCells: Bool, now: TimeInterval) -> TimeInterval? {
        requests.wait(in: workspace, hasCells: hasCells, now: now)
    }
    func reset() { requests.reset() }
}

// The workspace "1" has the layout "columns". `ask` gives an id when Lua must be asked, and `receive` says what the answer means.
struct ScriptRequestsTests {
    private let half = CGRect(x: 0, y: 0, width: 0.5, height: 1)

    private func request(count: Int, focused: Int? = 1) -> ScriptRequest {
        ScriptRequest(name: "columns", count: count, width: 1600, height: 1000, focused: focused, mainCount: 1, mainRatio: 0.55)
    }

    @Test func aRequestIsAskedOnceAndNotAgainWhenTheCellsAnswerIt() throws {
        let requests = Desk()
        let id = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        let whileItRuns = requests.ask(request(count: 2), answered: nil, in: "1")
        #expect(whileItRuns == nil)
        let result = requests.receive(.cells([half, half]), id: id, in: "1")
        #expect(result == ScriptRequests.Result(request: request(count: 2), cells: [half, half]))
        let afterTheAnswer = requests.ask(request(count: 2), answered: request(count: 2), in: "1")
        #expect(afterTheAnswer == nil)
    }

    @Test func anEmptyWorkspaceAsksNothing() {
        let requests = Desk()
        let id = requests.ask(request(count: 0, focused: nil), answered: nil, in: "1")
        #expect(id == nil)
    }

    @Test func aFocusChangeIsANewRequest() {
        let requests = Desk()
        let id = requests.ask(request(count: 2, focused: 2), answered: request(count: 2, focused: 1), in: "1")
        #expect(id != nil)
    }

    @Test func aWorkspaceHasOneRequestAtATimeAndAsksTheNewestAfterTheAnswer() throws {
        let requests = Desk()
        let first = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        let second = requests.ask(request(count: 3), answered: nil, in: "1")
        let otherWorkspace = requests.ask(request(count: 3), answered: nil, in: "2")
        #expect(second == nil)
        #expect(otherWorkspace != nil)
        _ = requests.receive(.cells([half, half]), id: first, in: "1")
        let newest = requests.ask(request(count: 3), answered: request(count: 2), in: "1")
        #expect(newest != nil)
    }

    @Test func aFailedRequestIsNotAskedAgainUntilItChanges() throws {
        let requests = Desk()
        let id = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        let result = requests.receive(.failed("no"), id: id, in: "1")
        #expect(result == ScriptRequests.Result(request: request(count: 2), problem: "no"))
        let same = requests.ask(request(count: 2), answered: nil, in: "1")
        #expect(same == nil)
        let changed = requests.ask(request(count: 3), answered: nil, in: "1")
        #expect(changed != nil)
    }

    @Test func aFailureIsToldOnceUntilTheLayoutWorksAgain() throws {
        let requests = Desk()
        let a = try #require(requests.ask(request(count: 1), answered: nil, in: "1"))
        #expect(requests.receive(.failed("no"), id: a, in: "1")?.problem == "no")
        let b = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        #expect(requests.receive(.failed("no"), id: b, in: "1")?.problem == nil)
        let c = try #require(requests.ask(request(count: 2), answered: nil, in: "2"))
        #expect(requests.receive(.failed("no"), id: c, in: "2")?.problem == nil)
        let d = try #require(requests.ask(request(count: 3), answered: nil, in: "1"))
        #expect(requests.receive(.cells([half, half, half]), id: d, in: "1")?.problem == nil)
        let e = try #require(requests.ask(request(count: 4), answered: nil, in: "1"))
        #expect(requests.receive(.failed("again"), id: e, in: "1")?.problem == "again")
    }

    @Test func aReloadForgetsTheRequestsAndTheFailures() throws {
        let requests = Desk()
        let failed = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        _ = requests.receive(.failed("no"), id: failed, in: "1")
        let running = try #require(requests.ask(request(count: 3), answered: nil, in: "1"))
        requests.reset()
        let again = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        // The answer to the request of the old config comes late: it does not take the place of the new one.
        #expect(requests.receive(.failed("late"), id: running, in: "1") == nil)
        #expect(requests.receive(.failed("no"), id: again, in: "1")?.problem == "no")
    }

    @Test func anAnswerFromAReplacedConfigSaysNothingAndFreesTheWorkspace() throws {
        let requests = Desk()
        let id = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        #expect(requests.receive(.replaced, id: id, in: "1") == nil)
        let again = requests.ask(request(count: 2), answered: nil, in: "1")
        #expect(again != nil)
    }

    // MARK: The wait for the first cells

    @Test func theWindowsWaitForTheFirstCellsForAShortTime() throws {
        let requests = Desk()
        _ = requests.ask(request(count: 2), answered: nil, in: "1")
        let start = try #require(requests.wait(in: "1", hasCells: false, now: 100))
        #expect(abs(start - 0.2) < 1e-9)
        let later = try #require(requests.wait(in: "1", hasCells: false, now: 100.15))
        #expect(abs(later - 0.05) < 1e-9)
        let tooLate = requests.wait(in: "1", hasCells: false, now: 100.25)
        #expect(tooLate == nil)
        let muchLater = requests.wait(in: "1", hasCells: false, now: 101)
        #expect(muchLater == nil)
    }

    @Test func thereIsNoWaitWithCellsOrWithoutARequest() {
        let requests = Desk()
        let nothingAsked = requests.wait(in: "1", hasCells: false, now: 100)
        #expect(nothingAsked == nil)
        _ = requests.ask(request(count: 2), answered: nil, in: "1")
        let withCells = requests.wait(in: "1", hasCells: true, now: 100)
        #expect(withCells == nil)
    }

    @Test func aFailureEndsTheWaitAndTheNextRequestWaitsFromItsOwnStart() throws {
        let requests = Desk()
        let id = try #require(requests.ask(request(count: 2), answered: nil, in: "1"))
        _ = requests.wait(in: "1", hasCells: false, now: 100)
        _ = requests.receive(.failed("no"), id: id, in: "1")
        let afterTheFailure = requests.wait(in: "1", hasCells: false, now: 100.01)
        #expect(afterTheFailure == nil)
        _ = requests.ask(request(count: 3), answered: nil, in: "1")
        let next = try #require(requests.wait(in: "1", hasCells: false, now: 200))
        #expect(abs(next - 0.2) < 1e-9)
    }
}
