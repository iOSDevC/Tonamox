import Foundation
import Testing
@testable import TerminalBridgeKit

/// A unique directory per test, with a space in its path like the real Application Support container.
private struct ScratchDirectory {
    let root: URL
    let history: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appending(path: "tnx history \(UUID().uuidString)", directoryHint: .isDirectory)
        history = root.appending(path: "TerminalHistory", directoryHint: .isDirectory)
    }

    func file(_ id: UUID) -> URL {
        history.appending(path: id.uuidString + ".json", directoryHint: .notDirectory)
    }

    var index: URL {
        history.appending(path: "index.json", directoryHint: .notDirectory)
    }

    func names() -> Set<String> {
        let urls = (try? FileManager.default.contentsOfDirectory(at: history, includingPropertiesForKeys: nil)) ?? []
        return Set(urls.map(\.lastPathComponent))
    }

    func exists(_ url: URL) -> Bool {
        (try? url.checkResourceIsReachable()) == true
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct WriteRefused: Error {}

private func conversations(_ count: Int) -> [HistoryConversation] {
    (0..<count).map { _ in HistoryFixtures.conversation() }
}

@Suite struct TerminalHistoryStoreTests {
    @Test func savedConversationLoadsAndLists() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let conversation = HistoryFixtures.conversation(prompt: "  espacio libre\nmás")
        let outcome = await store.save(conversation, persistence: .persistent)
        #expect(outcome == .saved(HistoryRow(id: conversation.id, title: "espacio libre", modelName: "Qwen3 1.7B",
                                             updatedAt: conversation.updatedAt)))
        #expect(await store.load(conversation.id) == .loaded(conversation))
        #expect(try await store.listing().rows.map(\.id) == [conversation.id])
        #expect(await store.load(UUID()) == .missing)
        #expect(scratch.names() == [conversation.id.uuidString + ".json", "index.json"])
    }

    @Test func aChatSavedWithOnlyItsPromptIsReplacedByTheOneWithTheReply() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let whole = HistoryFixtures.conversation()
        var started = whole
        started.entries = Array(whole.entries.prefix(1))
        #expect(started.entries.map(\.author) == [.user])
        #expect(await store.save(started, persistence: .persistent) == .saved(started.row))
        #expect(await TerminalHistoryStore(directory: scratch.history).load(started.id) == .loaded(started))
        #expect(await store.save(whole, persistence: .persistent) == .saved(whole.row))
        #expect(await store.load(whole.id) == .loaded(whole))
        #expect(try await store.listing().rows.map(\.id) == [whole.id])
    }

    @Test func temporaryAndTestModeChatsNeverReachTheDisk() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let fresh = TerminalHistoryStore(directory: scratch.history)
        let temporary = HistoryFixtures.conversation(prompt: "tnx-canary-temporal")
        #expect(await fresh.save(temporary, persistence: .temporary) == .skipped(.notPersistent))
        #expect(!scratch.exists(scratch.history))

        let saved = HistoryFixtures.conversation()
        #expect(await fresh.save(saved, persistence: .persistent) == .saved(saved.row))
        let index = try Data(contentsOf: scratch.index)
        let listing = try await fresh.listing()
        var growing = temporary
        for turn in HistoryFixtures.conversation(prompt: "otra").entries {
            growing.entries.append(turn)
            #expect(await fresh.save(growing, persistence: .temporary) == .skipped(.notPersistent))
            #expect(await fresh.save(growing, persistence: .testMode) == .skipped(.notPersistent))
        }
        #expect(try Data(contentsOf: scratch.index) == index)
        #expect(try await fresh.listing() == listing)
        #expect(!scratch.exists(scratch.file(temporary.id)))
        #expect(scratch.names() == [saved.id.uuidString + ".json", "index.json"])
    }

    @Test func chatWithoutAPromptIsNeverSaved() async {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let empty = HistoryConversation(id: UUID(), createdAt: .now, updatedAt: .now, modelName: nil, entries: [])
        var noticeOnly = empty
        noticeOnly.entries = [HistoryTurn(author: .notice, text: "Detenido.", createdAt: .now)]
        #expect(await store.save(empty, persistence: .persistent) == .skipped(.noPrompt))
        #expect(await store.save(noticeOnly, persistence: .persistent) == .skipped(.noPrompt))
        #expect(!scratch.exists(scratch.history))
    }

    @Test func newerFileIsListedAndNeverOverwritten() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        try TerminalHistoryStore.prepareDirectory(scratch.history)
        let conversation = HistoryFixtures.conversation()
        let newer = Data("{\"schemaVersion\": 2, \"id\": \"\(conversation.id.uuidString)\", \"x\": 1}".utf8)
        try newer.write(to: scratch.file(conversation.id))
        let store = TerminalHistoryStore(directory: scratch.history)
        let listing = try await store.listing()
        #expect(listing.rows.isEmpty)
        #expect(listing.unreadable == [HistoryUnreadableFile(id: conversation.id, reason: .newer(version: 2))])
        #expect(await store.save(conversation, persistence: .persistent)
            == .blocked(.unreadableFile(.newer(version: 2))))
        #expect(try Data(contentsOf: scratch.file(conversation.id)) == newer)
        #expect(await store.load(conversation.id) == .unreadable(.newer(version: 2)))
    }

    @Test func damagedFileIsNeverOverwrittenEvenWithARow() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let conversation = HistoryFixtures.conversation()
        #expect(await store.save(conversation, persistence: .persistent) == .saved(conversation.row))
        let damaged = Data("{\"schemaVersion\": 1, \"id\": tr".utf8)
        try damaged.write(to: scratch.file(conversation.id))
        #expect(await store.save(conversation, persistence: .persistent) == .blocked(.unreadableFile(.damaged)))
        #expect(try Data(contentsOf: scratch.file(conversation.id)) == damaged)
        let listing = try await store.listing()
        #expect(listing.rows.isEmpty)
        #expect(listing.unreadable.map(\.id) == [conversation.id])
    }

    @Test func conversationCapRefusesOnlyANewConversation() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let saved = conversations(HistoryLimits.standard.maxConversations)
        for conversation in saved {
            #expect(await store.save(conversation, persistence: .persistent) == .saved(conversation.row))
        }
        let extra = HistoryFixtures.conversation()
        #expect(await store.save(extra, persistence: .persistent) == .blocked(.conversationLimit(200)))
        #expect(!scratch.exists(scratch.file(extra.id)))
        var updated = saved[0]
        updated.entries.append(HistoryTurn(author: .user, text: "otra", createdAt: .now))
        #expect(await store.save(updated, persistence: .persistent) == .saved(updated.row))
        #expect(scratch.names().count == 201)
        #expect(try await store.listing().rows.count == 200)
    }

    @Test func textCapCountsBytesAndKeepsThePreviousCopy() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let limit = HistoryLimits.standard.maxTextBytes
        let prompt = "p"
        var conversation = HistoryFixtures.conversation(prompt: prompt, reply: "")
        conversation.entries[1] = HistoryTurn(
            author: .assistant, text: String(repeating: "a", count: limit - 1), createdAt: .now)
        #expect(conversation.textBytes == limit)
        #expect(await store.save(conversation, persistence: .persistent) == .saved(conversation.row))
        let kept = try Data(contentsOf: scratch.file(conversation.id))
        conversation.entries.append(HistoryTurn(author: .notice, text: "ñ", createdAt: .now))
        #expect(await store.save(conversation, persistence: .persistent) == .blocked(.textLimit(limit)))
        #expect(try Data(contentsOf: scratch.file(conversation.id)) == kept)
    }

    @Test func indexIsRebuiltFromTheFiles() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let first = HistoryFixtures.conversation(prompt: "uno")
        let second = HistoryFixtures.conversation(prompt: "dos")
        let writer = TerminalHistoryStore(directory: scratch.history)
        _ = await writer.save(first, persistence: .persistent)
        _ = await writer.save(second, persistence: .persistent)

        try FileManager.default.removeItem(at: scratch.index)
        #expect(Set(try await TerminalHistoryStore(directory: scratch.history).listing().rows.map(\.title))
            == ["uno", "dos"])
        #expect(scratch.exists(scratch.index))

        try FileManager.default.removeItem(at: scratch.file(first.id))
        let orphan = HistoryFixtures.conversation(prompt: "sin fila")
        try HistoryFileFormat.encode(orphan).write(to: scratch.file(orphan.id))
        try Data("ajeno".utf8).write(to: scratch.history.appending(path: "notas.json"))
        let rebuilt = try await TerminalHistoryStore(directory: scratch.history).listing()
        #expect(Set(rebuilt.rows.map(\.title)) == ["dos", "sin fila"])
        #expect(rebuilt.unreadable.isEmpty)
        #expect(scratch.names().contains("notas.json"))
        let index = try #require(HistoryFileFormat.decodeIndex(Data(contentsOf: scratch.index)))
        #expect(Set(index.map(\.id)) == [second.id, orphan.id])
    }

    @Test func staleRowFromAFailedIndexWriteIsRebuiltFromItsFile() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let first = HistoryFixtures.conversation(prompt: "uno")
        #expect(await TerminalHistoryStore(directory: scratch.history).save(first, persistence: .persistent)
            == .saved(first.row))
        let indexRefused = TerminalHistoryStore(
            directory: scratch.history, limits: .standard,
            persist: { data, url in
                guard url.lastPathComponent != "index.json" else { throw WriteRefused() }
                try TerminalHistoryStore.atomicWrite(data, url)
            },
            migrations: [:])
        let renamed = HistoryFixtures.conversation(
            id: first.id, prompt: "dos", updatedAt: first.updatedAt.addingTimeInterval(86_400))
        #expect(await indexRefused.save(renamed, persistence: .persistent) == .saved(renamed.row))
        let stale = try #require(HistoryFileFormat.decodeIndex(Data(contentsOf: scratch.index)))
        #expect(stale == [first.row])

        let reopened = try await TerminalHistoryStore(directory: scratch.history).listing()
        #expect(reopened.rows == [renamed.row])
        #expect(try HistoryFileFormat.decodeIndex(Data(contentsOf: scratch.index)) == [renamed.row])
    }

    @Test(arguments: [
        (Data("{\"schemaVersion\": 1, \"id\": tr".utf8), HistoryUnreadableReason.damaged),
        (Data("{\"schemaVersion\": 3, \"x\": 1}".utf8), HistoryUnreadableReason.newer(version: 3)),
    ])
    func cachedRowWhoseFileCannotBeReadIsListedAsUnreadable(
        contents: Data, reason: HistoryUnreadableReason
    ) async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let conversation = HistoryFixtures.conversation()
        _ = await TerminalHistoryStore(directory: scratch.history).save(conversation, persistence: .persistent)
        try contents.write(to: scratch.file(conversation.id))
        #expect(try HistoryFileFormat.decodeIndex(Data(contentsOf: scratch.index)) == [conversation.row])

        let listing = try await TerminalHistoryStore(directory: scratch.history).listing()
        #expect(listing.rows.isEmpty)
        #expect(listing.unreadable == [HistoryUnreadableFile(id: conversation.id, reason: reason)])
        #expect(try Data(contentsOf: scratch.file(conversation.id)) == contents)
    }

    @Test func concurrentSavesKeepBothFilesAndRows() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let first = HistoryFixtures.conversation(prompt: "uno")
        let second = HistoryFixtures.conversation(prompt: "dos")
        async let savedFirst = store.save(first, persistence: .persistent)
        async let savedSecond = store.save(second, persistence: .persistent)
        #expect(await [savedFirst, savedSecond] == [.saved(first.row), .saved(second.row)])
        let index = try #require(HistoryFileFormat.decodeIndex(Data(contentsOf: scratch.index)))
        #expect(Set(index.map(\.id)) == [first.id, second.id])
        #expect(scratch.exists(scratch.file(first.id)) && scratch.exists(scratch.file(second.id)))
    }

    @Test func deleteOneRemovesFileAndRow() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        let gone = HistoryFixtures.conversation(prompt: "borrar")
        let kept = HistoryFixtures.conversation(prompt: "queda")
        _ = await store.save(gone, persistence: .persistent)
        _ = await store.save(kept, persistence: .persistent)
        try await store.delete(gone.id)
        #expect(!scratch.exists(scratch.file(gone.id)))
        #expect(try await store.listing().rows.map(\.id) == [kept.id])
        let index = try #require(HistoryFileFormat.decodeIndex(Data(contentsOf: scratch.index)))
        #expect(index.map(\.id) == [kept.id])
    }

    @Test func deleteAllRemovesUnreadableFilesAndLeavesAUsableDirectory() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let store = TerminalHistoryStore(directory: scratch.history)
        _ = await store.save(HistoryFixtures.conversation(), persistence: .persistent)
        let newerID = UUID()
        try Data("{\"schemaVersion\": 9}".utf8).write(to: scratch.file(newerID))
        try await store.deleteAll()
        #expect(scratch.exists(scratch.history))
        #expect(scratch.names().isEmpty)
        #expect(try scratch.history.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let next = HistoryFixtures.conversation()
        #expect(await store.save(next, persistence: .persistent) == .saved(next.row))
        #expect(try await store.listing().rows.map(\.id) == [next.id])
    }

    @Test func migratedFileKeepsTheOriginalUntilTheRewriteSucceeds() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        try TerminalHistoryStore.prepareDirectory(scratch.history)
        let migrated = HistoryFixtures.conversation()
        let original = Data("{\"schemaVersion\": 0, \"legacy\": true}".utf8)
        try original.write(to: scratch.file(migrated.id))
        let migrations: [Int: HistoryFileFormat.Migration] = [0: { _ in migrated }]

        let failing = TerminalHistoryStore(directory: scratch.history, limits: .standard,
                                           persist: { _, _ in throw WriteRefused() }, migrations: migrations)
        #expect(await failing.load(migrated.id) == .loaded(migrated))
        #expect(try Data(contentsOf: scratch.file(migrated.id)) == original)

        let working = TerminalHistoryStore(directory: scratch.history, limits: .standard,
                                           persist: TerminalHistoryStore.atomicWrite, migrations: migrations)
        #expect(await working.load(migrated.id) == .loaded(migrated))
        let rewritten = try Data(contentsOf: scratch.file(migrated.id))
        #expect(HistoryFileFormat.decode(rewritten) == .current(migrated))
    }

    @Test func failedWriteIsReportedAndRetried() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        let failing = TerminalHistoryStore(directory: scratch.history, limits: .standard,
                                           persist: { _, _ in throw WriteRefused() }, migrations: [:])
        let conversation = HistoryFixtures.conversation()
        #expect(await failing.save(conversation, persistence: .persistent) == .blocked(.writeFailed))
        #expect(!scratch.exists(scratch.file(conversation.id)))
        let working = TerminalHistoryStore(directory: scratch.history)
        #expect(await working.save(conversation, persistence: .persistent) == .saved(conversation.row))
    }

    @Test func directoryIsExcludedFromBackup() async throws {
        let scratch = ScratchDirectory()
        defer { scratch.remove() }
        _ = try await TerminalHistoryStore(directory: scratch.history).listing()
        #expect(try scratch.history.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func defaultDirectoryIsTheAppsOwnApplicationSupport() throws {
        let url = try TerminalHistoryStore.defaultDirectory()
        #expect(url.lastPathComponent == "TerminalHistory")
        #expect(url.deletingLastPathComponent().lastPathComponent == "Application Support")
    }
}
