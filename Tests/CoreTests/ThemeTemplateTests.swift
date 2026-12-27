import Core
import Testing

struct ThemeTemplateTests {
    private let nord = try! #require(ColorTheme.named("nord"))
    private let latte = try! #require(ColorTheme.named("catppuccin-latte"))

    @Test func placeholdersTakeTheColorsOfTheTheme() throws {
        #expect(try nord.fill("a={{accent}} b={{ red.strip }} {{name}} {{mode}}") == "a=#88c0d0 b=bf616a nord dark")
        #expect(try latte.fill("{{mode}}") == "light")
    }

    @Test func otherBracesStay() throws {
        #expect(try nord.fill("${HOME} { x = {} } {{ }}") == "${HOME} { x = {} } {{ }}")
    }

    @Test func anUnknownColorIsAnError() {
        #expect(throws: ThemeTemplateError(description: "unknown color {{pink}}")) { try nord.fill("{{pink}}") }
        #expect(throws: ThemeTemplateError(description: "unknown color {{red.upper}}")) { try nord.fill("{{red.upper}}") }
    }

    @Test func blackIsTheTextOfALightTheme() throws {
        #expect(try nord.fill("{{color0}} {{color1}} {{color7}} {{color8}} {{color15}}") == "#3b4252 #bf616a #eceff4 #7b88a1 #eceff4")
        #expect(try latte.fill("{{color0}} {{color7}}") == "#4c4f69 #ccd0da")
    }

    @Test(arguments: ThemeApp.allCases)
    func theBuiltInTemplatesLeaveNoPlaceholder(app: ThemeApp) throws {
        let text = try nord.fill(app.template)
        #expect(text.contains("#88c0d0"))
        #expect(!text.contains("{{"))
    }
}
