import Foundation
import JavaScriptCore
import Testing
@testable import TonamoxServer

/// The page's `SendKey` block, evaluated alone in JavaScriptCore with plain objects as events.
@MainActor
@Suite("Browser page send key")
struct PageSendKeyTests {
    private static let block: String? = {
        let script = PageSource.script
        guard let start = script.range(of: "  // BEGIN SendKey."),
              let stop = script.range(of: "  // END SendKey", range: start.upperBound..<script.endIndex)
        else { return nil }
        return String(script[start.lowerBound..<stop.upperBound])
    }()

    struct KeyPress: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var key = "Enter"
        var isShifted = false
        var isComposing = false
        var code = 13
        let sends: Bool
    }

    @Test(arguments: [
        KeyPress(testDescription: "Enter", sends: true),
        KeyPress(testDescription: "Shift and Enter", isShifted: true, sends: false),
        KeyPress(testDescription: "Another key", key: "a", code: 65, sends: false),
        KeyPress(testDescription: "Enter that ends a composition", isComposing: true, code: 229, sends: false),
        KeyPress(testDescription: "The same Enter in Safari, after compositionend", code: 229, sends: false)
    ])
    func onlyAnEnterOutsideACompositionSends(_ press: KeyPress) throws {
        let block = try #require(Self.block)
        let context = try #require(JSContext())
        context.evaluateScript("'use strict';\n" + block)
        #expect(context.exception == nil)
        let event: [String: Any] = [
            "key": press.key, "shiftKey": press.isShifted, "isComposing": press.isComposing, "keyCode": press.code
        ]
        let answer = context.objectForKeyedSubscript("sendsOnEnter")?.call(withArguments: [event])
        #expect(answer?.isBoolean == true)
        #expect(answer?.toBool() == press.sends)
    }

    @Test func thePromptAsksTheTestedFunction() {
        #expect(PageSource.script.contains("if (sendsOnEnter(event)) {"))
        #expect(PageSource.script.components(separatedBy: "isComposing").count == 2)
    }
}
