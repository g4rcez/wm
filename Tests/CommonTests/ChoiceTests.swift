import Common
import Foundation
import Testing

struct ChoiceTests {
    @Test func theLinesKeepTheirSpacesAndBlankOnesGo() {
        #expect(choiceLines(Data("* main\n  dev\r\n\n \nlast".utf8)) == ["* main", "  dev", "last"])
        #expect(choiceLines(Data()) == [])
    }

    @Test func aRequestCarriesTheLinesAndAnOldOneHasNone() throws {
        let request = ClientRequest(args: ["choose"], lines: ["a", "b"])
        #expect(try JSONDecoder().decode(ClientRequest.self, from: JSONEncoder().encode(request)) == request)
        #expect(try JSONDecoder().decode(ClientRequest.self, from: Data(#"{"args":["list"]}"#.utf8)).lines == nil)
    }
}
