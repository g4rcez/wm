import Testing
@testable import Core

@Suite("Move Tab to New Window")
struct MoveTabMenuTests {
    private func menu(_ item: MenuNode) -> MenuNode {
        MenuNode(title: "", children: [
            MenuNode(title: "File", children: [MenuNode(title: "New Tab", token: 1)]),
            MenuNode(title: "Window", children: [
                MenuNode(title: "Minimize", token: 2),
                MenuNode(title: "Merge", children: [item]),
            ]),
        ])
    }

    @Test func findsTheItemInAnyMenu() {
        let found = menu(MenuNode(title: "Move Tab to New Window", token: 9)).firstItem(titled: moveTabMenuTitles)
        #expect(found?.token == 9)
    }

    @Test func theCaseAndTheApostropheDoNotMatter() {
        #expect(menuTitle("move tab to new window", matches: moveTabMenuTitles))
        #expect(menuTitle("Déplacer l\u{2019}onglet vers une nouvelle fenêtre", matches: moveTabMenuTitles))
        #expect(menuTitle("Move Tab to New Window…", matches: moveTabMenuTitles))
        #expect(!menuTitle("Move Tab to Right", matches: moveTabMenuTitles))
    }

    @Test func aDisabledItemMeansThereIsNoTabToMove() {
        let disabled = menu(MenuNode(title: "Move Tab to New Window", enabled: false, token: 9))
        #expect(disabled.firstItem(titled: moveTabMenuTitles) == nil)
    }

    @Test func anItemWithoutATokenCannotBePressed() {
        #expect(menu(MenuNode(title: "Move Tab to New Window")).firstItem(titled: moveTabMenuTitles) == nil)
    }

    @Test func aMenuWithoutTheItemGivesNothing() {
        #expect(menu(MenuNode(title: "Zoom", token: 3)).firstItem(titled: moveTabMenuTitles) == nil)
    }

    @Test func anAppIsNamedByItsNameOrItsBundleId() {
        #expect(appMatches("slack", bundleID: "com.tinyspeck.slackmacgap", appName: "Slack"))
        #expect(appMatches("COM.TINYSPECK.SLACKMACGAP", bundleID: "com.tinyspeck.slackmacgap", appName: "Slack"))
        #expect(!appMatches("Slac", bundleID: "com.tinyspeck.slackmacgap", appName: "Slack"))
    }
}
