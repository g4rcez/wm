import Foundation
import Testing
@testable import Platform

struct FrontDocumentTests {
    @Test func anAppThatIsNotThereHasNoTextAndNoFile() async {
        let document = FrontDocument()
        #expect(await document.selection(pid: 99_999_999) == nil)
        #expect(await document.path(pid: 99_999_999) == nil)
    }
}
