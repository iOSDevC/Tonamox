import Foundation
import Testing
import TerminalBridgeKit

@Suite struct CJKBoldTests {
    private func parsed(_ markdown: String) throws -> AttributedString {
        try AttributedString(markdown: markdown)
    }

    /// The text with `[…]` around what is bold and one line per block.
    private func drawn(_ text: AttributedString) -> String {
        var result = ""
        var block: PresentationIntent?
        for run in text.runs {
            if let previous = block, run.presentationIntent != previous { result += "\n" }
            block = run.presentationIntent
            let piece = String(text[run.range].characters)
            let isBold = run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
            result += isBold ? "[" + piece + "]" : piece
        }
        return result.replacingOccurrences(of: "][", with: "")
    }

    private func repaired(_ markdown: String) throws -> String {
        drawn(CJKBold.repaired(try parsed(markdown)))
    }

    @Test(arguments: [
        ("**중요:**이 명령은", "[중요:]이 명령은"),
        ("이것은 **중요(필수)**합니다", "이것은 [중요(필수)]합니다"),
        ("请先运行**“ls”**命令", "请先运行[“ls”]命令"),
        ("**注意：**不要删除", "[注意：]不要删除"),
        ("**가:**나 그리고 **다:**라", "[가:]나 그리고 [다:]라"),
        ("**注意`rm`：**不要", "[注意rm：]不要"),
        ("이것은 **중요**합니다. **필수:**꼭", "이것은 [중요]합니다. [필수:]꼭"),
        ("请先运行**“ls”**命令，再**重要**的", "请先运行[“ls”]命令，再[重要]的"),
    ])
    func boldThatTouchesKoreanOrChineseIsClosed(_ sample: (markdown: String, expected: String)) throws {
        #expect(try repaired(sample.markdown) == sample.expected)
    }

    @Test func otherStylesInsideTheMarksAreKept() throws {
        let text = CJKBold.repaired(try parsed("**注意`rm`和*这个*：**不要"))
        let code = try #require(text.runs.first { String(text[$0.range].characters) == "rm" })
        #expect(code.inlinePresentationIntent == [.code, .stronglyEmphasized])
        let italic = try #require(text.runs.first { String(text[$0.range].characters) == "这个" })
        #expect(italic.inlinePresentationIntent == [.emphasized, .stronglyEmphasized])
    }

    @Test(arguments: [
        "2 ** 3 ** 4", "`a ** b` 와 `c ** d`", "**one:**two", "**중요", "가 ** 나 ** 다", "***중요:***이",
        "glob src/**/한글/** 입니다", "**Nota:** el **año** fue *así*", "이것은 **중요**합니다", "", "네트워크",
        "`**중요:**이` 는 코드", "한글\n\n**one:**two\n\n中文", "**중요:** 이 명령",
    ])
    func everythingElseIsUntouched(_ markdown: String) throws {
        let text = try parsed(markdown)
        #expect(CJKBold.repaired(text) == text)
    }

    @Test(arguments: [
        "rm -rf build/**를 실행하고 dist/**도", "폴더/**와 src/**를 검색하세요", "删除logs/**和tmp/**下的文件",
        "함수 f(**옵션)과 g(**값)을", "f(**옵션)과 g(a,**값)을", "**주의: build/**를 지우지 마세요", "**옵션 g(**값",
        "删除logs/**和/tmp下的“日志”**文件",
    ])
    func patternsAndOperatorsAreNotBold(_ markdown: String) throws {
        let text = try parsed(markdown)
        #expect(String(text.characters).contains("**"))
        #expect(CJKBold.repaired(text) == text)
    }

    @Test(arguments: [
        ("build/**를 지우고 **중요:**이", "build/**를 지우고 [중요:]이"), ("(**중요:**이 명령)", "([중요:]이 명령)"),
        ("请删除**logs/**目录", "请删除[logs/]目录"), ("**1) 설치:**이", "[1) 설치:]이"),
        ("`src/`**중요:**이", "src/[중요:]이"), ("**명령 `cd src/`**를", "[명령 cd src/]를"),
        ("**/clear：**清空对话", "[/clear：]清空对话"),
    ])
    func boldNextToAPathOrABracketIsStillRepaired(_ sample: (markdown: String, expected: String)) throws {
        #expect(try repaired(sample.markdown) == sample.expected)
    }

    @Test(arguments: [
        "**첫째 문단\n\n둘째** 문단", "- **하나:\n- 둘**이", "| **가: | 나**이 |\n|---|---|\n| 1 | 2 |",
        "**중요:\n**이 명령", "**중요:  \n가**이 명령",
    ])
    func marksInDifferentBlocksOrLinesAreNotAPair(_ markdown: String) throws {
        let text = try parsed(markdown)
        #expect(CJKBold.repaired(text) == text)
    }

    @Test(arguments: ["```\n**중요:**이 명령\n```", "    **중요:**이 명령", "```bash\nls **“가”**나\n```"])
    func codeBlocksAreUntouched(_ markdown: String) throws {
        let text = try parsed(markdown)
        #expect(String(text.characters).contains("**"))
        #expect(CJKBold.repaired(text) == text)
    }

    @Test func aTableCellAHeadingAndAListItemAreRepairedAndKeepTheirBlocks() throws {
        let markdown = """
        ## **중요:**이 제목

        - **注意：**不要删除
        - uno

        | A | B |
        |---|---|
        | **중요:**이 | x |
        """
        let source = try parsed(markdown)
        let text = CJKBold.repaired(source)
        #expect(drawn(text) == "[중요:]이 제목\n[注意：]不要删除\nuno\nA\nB\n[중요:]이\nx")
        var blocks: [PresentationIntent?] = []
        for run in text.runs where blocks.last != run.presentationIntent { blocks.append(run.presentationIntent) }
        var expected: [PresentationIntent?] = []
        for run in source.runs where expected.last != run.presentationIntent { expected.append(run.presentationIntent) }
        #expect(blocks == expected)
    }

    @Test func aLinkInsideTheMarksStaysALink() throws {
        let text = CJKBold.repaired(try parsed("**[문서](https://example.com):**이"))
        #expect(drawn(text) == "[문서:]이")
        #expect(text.runs.first?.link == URL(string: "https://example.com"))
    }

    @Test func everyPrefixOfAStreamedReplyKeepsItsText() throws {
        let markdown = "**중요:**이 명령은 **“ls”**와 같고 `a ** b` 입니다.\n\n```\n**가:**나\n```"
        for count in 0...markdown.count {
            let source = try parsed(String(markdown.prefix(count)))
            let text = CJKBold.repaired(source)
            #expect(String(text.characters).replacingOccurrences(of: "*", with: "")
                == String(source.characters).replacingOccurrences(of: "*", with: ""))
        }
    }

    /// Known limits: the parser removes the escapes, and it may pair all the marks wrongly and leave none.
    @Test func escapedMarksAndMarksTheParserUsedUpAreNotRecovered() throws {
        #expect(try repaired("\\*\\*글자\\*\\*") == "[글자]")
        #expect(try repaired("**注意：**不要删除**重要**文件") == "[注意：不要删除]重要文件")
    }
}
