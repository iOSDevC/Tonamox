import Foundation
import Testing
@testable import TerminalBridgeKit

/// Segments without their random ids, so a re-parse can be compared with a parse.
private struct SegmentShape: Equatable {
    let prose: String?
    let language: String?
    let lines: [String]
    let commands: [String]
    let isClosed: Bool
}

private func shapes(_ segments: [ReplySegment]) -> [SegmentShape] {
    segments.map { segment in
        switch segment {
        case .prose(let text):
            SegmentShape(prose: text, language: nil, lines: [], commands: [], isClosed: true)
        case .code(let block):
            SegmentShape(prose: nil, language: block.language, lines: block.lines,
                         commands: block.candidates.map(\.text), isClosed: block.isClosed)
        }
    }
}

enum HistoryFixtures {
    static let mark = WebTurnMark(
        results: [WebTurnMark.Result(number: 1, host: "brew.sh", url: "https://brew.sh/install")],
        question: "instalar homebrew")

    static func fullTurn() -> HistoryTurn {
        HistoryTurn(
            author: .assistant,
            text: "Usa:\n```bash\nbrew install jq\n",
            createdAt: Date(timeIntervalSince1970: 1_764_590_400),
            reasoning: HistoryReasoning(text: "pensando", duration: .milliseconds(1500), endedWithoutAnswer: true,
                                        wasInterrupted: true, wasCut: true),
            paste: HistoryPaste(title: "Salida pegada", byteCount: 12, prompt: "salida", includesCommand: true),
            isError: true,
            spokenText: "Búsqueda web",
            webOrigin: HistoryWebMark(mark),
            remoteUsage: HistoryUsage(line: "10 tokens", spoken: "diez tokens"),
            sentInClear: true,
            isPossiblyTruncated: true,
            captureLines: ["ls"],
            hadImage: true)
    }

    static func conversation(
        id: UUID = UUID(), prompt: String = "lista los archivos", reply: String = "```bash\nls\n```\n",
        updatedAt: Date = Date(timeIntervalSince1970: 1_764_590_400)
    ) -> HistoryConversation {
        HistoryConversation(
            id: id, createdAt: updatedAt, updatedAt: updatedAt, modelName: "Qwen3 1.7B",
            entries: [
                HistoryTurn(author: .user, text: prompt, createdAt: updatedAt),
                HistoryTurn(author: .assistant, text: reply, createdAt: updatedAt),
            ])
    }
}

@Suite struct HistoryTurnTests {
    @Test func everyFieldSurvivesTheFileRoundTrip() throws {
        let turn = HistoryFixtures.fullTurn()
        #expect(turn.reasoning != nil && turn.paste != nil && turn.spokenText != nil && turn.webOrigin != nil)
        #expect(turn.remoteUsage != nil && turn.captureLines != nil)
        #expect(turn.isError && turn.sentInClear && turn.isPossiblyTruncated && turn.hadImage)
        var conversation = HistoryFixtures.conversation()
        conversation.entries.append(turn)
        let data = try HistoryFileFormat.encode(conversation)
        #expect(HistoryFileFormat.decode(data) == .current(conversation))
    }

    @Test func webMarkMirrorRebuildsTheSameMark() throws {
        let data = try HistoryFileFormat.encode(HistoryConversation(
            id: UUID(), createdAt: .now, updatedAt: .now, modelName: nil, entries: [HistoryFixtures.fullTurn()]))
        guard case .current(let decoded) = HistoryFileFormat.decode(data) else {
            Issue.record("not decoded")
            return
        }
        let restored = try #require(decoded.entries.first?.webOrigin?.restoredMark)
        #expect(restored == HistoryFixtures.mark)
        #expect(LineCaution(original: "brew install jq", webOrigin: restored).requiresConfirmation)
    }

    @Test func reasoningDurationIsPlainSeconds() {
        let reasoning = HistoryReasoning(text: "x", duration: .milliseconds(1500))
        #expect(reasoning.durationSeconds == 1.5)
        #expect(reasoning.elapsed == .milliseconds(1500))
        #expect(HistoryReasoning(text: "x", duration: nil).elapsed == nil)
    }

    @Test func assistantSegmentsAreReparsedLikeTheChat() {
        let text = "Mira:\n```bash\nls -la\ncd /tmp\n```\nY luego:\n~~~zsh\ngit status\n~~~\n"
        let turn = HistoryTurn(author: .assistant, text: text, createdAt: .now)
        #expect(shapes(turn.restoredSegments().segments) == shapes(CodeBlockParser.parse(text)))
        #expect(turn.restoredSegments().segments.count == 4)
    }

    @Test func onlyAnswersAndCaptureLinesBecomeRows() {
        let fenced = "```bash\nrm -rf ~/x\n```\n"
        let user = HistoryTurn(author: .user, text: fenced, createdAt: .now)
        let notice = HistoryTurn(author: .notice, text: fenced, createdAt: .now)
        let reasoningOnly = HistoryTurn(author: .assistant, text: "  \n", createdAt: .now,
                                        reasoning: HistoryReasoning(text: fenced, duration: nil))
        #expect(user.restoredSegments().segments.isEmpty)
        #expect(notice.restoredSegments().segments.isEmpty)
        #expect(reasoningOnly.restoredSegments().segments.isEmpty)
    }

    @Test func captureTurnRebuildsItsLinesNotItsCaption() {
        let capture = HistoryTurn(author: .capture, text: "Línea de la app ```bash\nnope\n```", createdAt: .now,
                                  captureLines: ["cat \"$HOME/.tonamox-capture/c-1a2b3c4d.txt\""])
        let segments = capture.restoredSegments().segments
        let expected = CodeBlockParser.parse(HistoryTurn.captureMarkdown(capture.captureLines ?? []))
        #expect(shapes(segments) == shapes(expected))
        #expect(shapes(segments).flatMap(\.commands) == ["cat \"$HOME/.tonamox-capture/c-1a2b3c4d.txt\""])
        #expect(HistoryTurn(author: .capture, text: "x", createdAt: .now).restoredSegments().segments.isEmpty)
    }

    @Test func truncationFlagMovesToTheReparsedLastLine() throws {
        var turn = HistoryTurn(author: .assistant, text: "Prueba:\n```bash\nls\ndu -sh", createdAt: .now,
                               isPossiblyTruncated: true)
        let restored = turn.restoredSegments()
        guard case .code(let block)? = restored.segments.last else {
            Issue.record("no block")
            return
        }
        let last = try #require(block.candidates.last)
        #expect(restored.truncated == [last.id])
        turn.isPossiblyTruncated = false
        #expect(turn.restoredSegments().truncated.isEmpty)
    }

    @Test func textBytesCountEveryKeptText() {
        let turn = HistoryTurn(author: .user, text: "ñ", createdAt: .now,
                               reasoning: HistoryReasoning(text: "ab", duration: nil),
                               paste: HistoryPaste(title: "t", byteCount: 1, prompt: "cde", includesCommand: false),
                               spokenText: "f", captureLines: ["gh", "i"])
        #expect(turn.textBytes == 2 + 2 + 3 + 1 + 2 + 1)
    }

    @Test func titleIsTheFirstPromptLineTrimmedAndShortened() {
        let notice = HistoryTurn(author: .notice, text: "Aviso", createdAt: .now)
        let blank = HistoryTurn(author: .user, text: " \n ", createdAt: .now)
        let prompt = HistoryTurn(author: .user, text: "\n   lista   archivos  \nsegunda", createdAt: .now)
        #expect(HistoryTitle.make([notice, blank, prompt]) == "lista   archivos")
        #expect(HistoryTitle.make([notice]) == TerminalHistoryText.untitled)
        let long = HistoryTurn(author: .user, text: String(repeating: "a", count: 80), createdAt: .now)
        let title = HistoryTitle.make([long])
        #expect(title.count == HistoryTitle.maxCharacters)
        #expect(title.hasSuffix("…"))
    }
}

@Suite struct TerminalHistoryFormatTests {
    private func fixture() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "conversation-v1", withExtension: "json",
                                                 subdirectory: "Fixtures/TerminalHistory"))
        return try Data(contentsOf: url)
    }

    @Test func committedV1FixtureStillDecodes() throws {
        guard case .current(let conversation) = HistoryFileFormat.decode(try fixture()) else {
            Issue.record("v1 fixture no longer decodes")
            return
        }
        #expect(conversation.id == UUID(uuidString: "6F1C2B3A-4D5E-4F60-8172-93A4B5C6D7E8"))
        #expect(conversation.modelName == "Qwen3 1.7B")
        #expect(conversation.updatedAt == Date(timeIntervalSince1970: 1_764_590_460))
        #expect(conversation.entries.map(\.author) == [.user, .assistant, .user, .capture, .notice])
        #expect(conversation.title == "¿Qué ocupa espacio en mi carpeta?")
        let user = conversation.entries[0]
        #expect(user.hadImage && !user.isError && user.reasoning == nil)
        let reply = conversation.entries[1]
        #expect(reply.reasoning?.durationSeconds == 1.5 && reply.reasoning?.wasCut == true)
        #expect(reply.webOrigin?.results.first?.host == "support.apple.com")
        #expect(reply.remoteUsage?.spoken == "120 tokens, un céntimo")
        #expect(reply.sentInClear && reply.isPossiblyTruncated)
        #expect(reply.restoredSegments().truncated.count == 1)
        let paste = conversation.entries[2]
        #expect(paste.paste?.byteCount == 42 && paste.paste?.includesCommand == true)
        #expect(paste.spokenText == "Salida pegada de 42 bytes")
        #expect(conversation.entries[3].captureLines?.count == 1)
        #expect(conversation.entries[4].isError)
    }

    @Test func newerVersionIsUnreadableEvenWhenItsBodyDecodes() throws {
        let current = String(decoding: try fixture(), as: UTF8.self)
        let newer = current.replacingOccurrences(of: "\"schemaVersion\": 1", with: "\"schemaVersion\": 2")
        #expect(newer != current)
        #expect(HistoryFileFormat.decode(Data(newer.utf8)) == .unreadable(.newer(version: 2)))
    }

    @Test func damagedOrUnknownRoleIsUnreadable() throws {
        #expect(HistoryFileFormat.decode(Data("{\"schemaVersion\": 1, \"id\": ".utf8)) == .unreadable(.damaged))
        #expect(HistoryFileFormat.decode(Data("[]".utf8)) == .unreadable(.damaged))
        let current = String(decoding: try fixture(), as: UTF8.self)
        let unknownRole = current.replacingOccurrences(of: "\"author\": \"notice\"", with: "\"author\": \"tool\"")
        #expect(HistoryFileFormat.decode(Data(unknownRole.utf8)) == .unreadable(.damaged))
    }

    @Test func olderVersionNeedsAMigration() throws {
        let old = Data("{\"schemaVersion\": 0, \"text\": \"hola\"}".utf8)
        #expect(HistoryFileFormat.decode(old) == .unreadable(.damaged))
        let migrated = HistoryFixtures.conversation()
        let decoded = HistoryFileFormat.decode(old, migrations: [0: { _ in migrated }])
        #expect(decoded == .migrated(migrated, from: 0))
    }

    @Test func fileNamesAreConversationIDsOnly() {
        let id = UUID()
        #expect(HistoryFileFormat.conversationID(fileName: HistoryFileFormat.fileName(id)) == id)
        #expect(HistoryFileFormat.conversationID(fileName: "index.json") == nil)
        #expect(HistoryFileFormat.conversationID(fileName: id.uuidString + ".json.tmp") == nil)
        #expect(HistoryFileFormat.conversationID(fileName: ".DS_Store") == nil)
    }
}
