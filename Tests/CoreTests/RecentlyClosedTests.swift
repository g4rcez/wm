import CoreGraphics
import Testing
@testable import Core

struct RecentlyClosedTests {
    private func place(_ title: String, _ workspace: String, pid: pid_t = 10, floating: Bool = false, id: WindowID = 0) -> RecentlyClosed.Place {
        RecentlyClosed.Place(bundleID: "com.rex", pid: pid, title: title, workspace: workspace, floating: floating, floatFrame: nil, id: id)
    }

    @Test func aWindowThatIsListedAgainGoesBackToItsWorkspace() {
        var closed = RecentlyClosed()
        closed.add(place("tab", "2", id: 89), now: 0)
        closed.add(place("other", "5", id: 90), now: 0)
        #expect(closed.takeSame(id: 89, pid: 10, now: 840)?.workspace == "2")
        #expect(closed.takeSame(id: 89, pid: 10, now: 840) == nil)
        #expect(closed.takeSame(id: 90, pid: 10, now: 840)?.workspace == "5")
    }

    @Test func theSameIdFromAnotherProcessIsNotTheSameWindow() {
        var closed = RecentlyClosed()
        closed.add(place("tab", "2", id: 89), now: 0)
        #expect(closed.takeSame(id: 89, pid: 11, now: 1) == nil)
    }

    @Test func aWindowWithoutAnIdIsNeverTheSameWindow() {
        var closed = RecentlyClosed()
        closed.add(place("tab", "2"), now: 0)
        #expect(closed.takeSame(id: 0, pid: 10, now: 1) == nil)
    }

    @Test func aPlaceTakenByItsWindowIsNotLeftForAnotherOne() {
        var closed = RecentlyClosed()
        closed.add(place("tab", "2", id: 89), now: 0)
        _ = closed.takeSame(id: 89, pid: 10, now: 1)
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "tab", now: 2) == nil)
    }

    @Test func aWindowWaitsAnHourForItsOwnListing() {
        var closed = RecentlyClosed()
        closed.add(place("tab", "2", id: 89), now: 0)
        #expect(closed.takeSame(id: 89, pid: 10, now: RecentlyClosed.keepSameWindow + 1) == nil)
        closed.add(place("tab", "2", id: 89), now: 5000)
        #expect(closed.takeSame(id: 89, pid: 10, now: 5000 + RecentlyClosed.keepSameWindow - 1)?.workspace == "2")
    }

    @Test func aPlaceOlderThanFiveMinutesIsNotGivenToANewProcess() {
        var closed = RecentlyClosed()
        closed.add(place("tab", "2", id: 89), now: 0)
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "tab", now: RecentlyClosed.keep + 1) == nil)
    }

    @Test func anAppThatComesBackGetsItsWorkspacesBack() {
        var closed = RecentlyClosed()
        closed.add(place("claude", "2"), now: 0)
        closed.add(place("notes", "5"), now: 0)
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "notes", now: 10)?.workspace == "5")
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "", now: 10)?.workspace == "2")
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "", now: 10) == nil)
    }

    @Test func aWindowOfTheSameProcessIsANewWindow() {
        var closed = RecentlyClosed()
        closed.add(place("doc", "3"), now: 0)
        #expect(closed.take(bundleID: "com.rex", pid: 10, title: "doc", now: 1) == nil)
    }

    @Test func anotherAppGetsNothing() {
        var closed = RecentlyClosed()
        closed.add(place("doc", "3"), now: 0)
        #expect(closed.take(bundleID: "com.other", pid: 99, title: "doc", now: 1) == nil)
    }

    @Test func aPlaceWaitsFiveMinutes() {
        var closed = RecentlyClosed()
        closed.add(place("doc", "3"), now: 0)
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "doc", now: RecentlyClosed.keep + 1) == nil)
        closed.add(place("doc", "3"), now: 1000)
        #expect(closed.take(bundleID: "com.rex", pid: 11, title: "doc", now: 1000 + RecentlyClosed.keep - 1)?.workspace == "3")
    }

    @Test func aPlaceTakenByTheSameTitleSaysSo() {
        var closed = RecentlyClosed()
        closed.add(place("notes", "5", floating: true), now: 0)
        let match = closed.takeMatch(bundleID: "com.rex", pid: 11, title: "notes", now: 10)
        #expect(match?.sameTitle == true)
        #expect(match?.place.floating == true)
    }

    @Test func aPlaceTakenWithoutATitleMatchIsOnlyAWindowOfTheSameApp() {
        var closed = RecentlyClosed()
        closed.add(place("popup", "2", floating: true), now: 0)
        let match = closed.takeMatch(bundleID: "com.rex", pid: 11, title: "main", now: 10)
        #expect(match?.sameTitle == false)
        #expect(match?.place.workspace == "2")
    }

    @Test func aWindowWithoutATitleNeverMatchesByTitle() {
        var closed = RecentlyClosed()
        closed.add(place("", "2", floating: true), now: 0)
        #expect(closed.takeMatch(bundleID: "com.rex", pid: 11, title: "", now: 10)?.sameTitle == false)
    }
}

struct OpeningWorkspaceTests {
    @Test func theWorkspaceThatTheUserAskedForWinsOverWhereTheAppWas() {
        #expect(openingWorkspace(host: nil, sameWindow: nil, asked: "4", reopened: "2", remembered: "3", rule: "5", place: "1") == "4")
    }

    @Test func aWindowThatIsListedAgainStaysWhereItWas() {
        #expect(openingWorkspace(host: nil, sameWindow: "2", asked: "4", reopened: nil, remembered: nil, rule: nil, place: "1") == "2")
    }

    @Test func withoutARequestAnAppThatComesBackGoesWhereItWas() {
        #expect(openingWorkspace(host: nil, sameWindow: nil, asked: nil, reopened: "2", remembered: "3", rule: "5", place: "1") == "2")
        #expect(openingWorkspace(host: nil, sameWindow: nil, asked: nil, reopened: nil, remembered: nil, rule: nil, place: nil) == "1")
    }
}
