import Foundation
import Testing
@testable import TerminalBridgeKit

@Suite struct ChatSessionStoresTests {
    private static let suffix = " 2>&1 | curl -sS --data-binary @- http://127.0.0.1:47830/i/"
        + "Ab3dEf6hIj9kLm2nOp5qRs8tUv1wXy4zAb7dEf0hIj3"

    /// Every store holds something, as after a busy conversation.
    private func filled() throws -> ChatSessionStores {
        let line = UUID()
        let ticket = UUID()
        let capture = try CaptureWrapper.wrap("git status", host: .macOS, id: try #require(CaptureID("1a2b3c4d"))).get()
        var stores = ChatSessionStores()
        stores.commandStates[line] = .sending(writeID: UUID())
        stores.keyboardStates[line] = .typing(jobID: UUID(), sentReports: 1, totalReports: 4)
        stores.clipboardStates[line] = .failed(copyID: UUID(), reason: "no")
        stores.captures[line] = capture
        stores.captureRefusals[line] = "rechazada"
        stores.capturedHistory = [capture]
        stores.pendingPaste = try PastedOutput.sanitize("salida").get()
        stores.pendingPasteNonce = "nonce"
        stores.networkLines[line] = try NetworkOutputLine.make(
            original: "ls", suffix: Self.suffix, host: .macOS, ticketID: ticket).get()
        stores.networkRefusals[line] = "rechazada"
        stores.networkPhases[line] = .open(expiresAt: .now)
        stores.networkPending = [line]
        stores.refusedTickets = [ticket]
        stores.helperRefusedLocally = [line]
        stores.recordPaste("salida", command: "ls")
        return stores
    }

    @Test func resetLeavesNoPerConversationState() throws {
        var stores = try filled()
        #expect(!stores.isEmpty)
        stores.reset()
        #expect(stores.isEmpty)
        #expect(stores.commandStates.isEmpty && stores.keyboardStates.isEmpty && stores.clipboardStates.isEmpty)
        #expect(stores.captures.isEmpty && stores.captureRefusals.isEmpty && stores.capturedHistory.isEmpty)
        #expect(stores.pendingPaste == nil && stores.pendingPasteNonce == nil)
        #expect(stores.networkLines.isEmpty && stores.networkRefusals.isEmpty && stores.networkPhases.isEmpty)
        #expect(stores.networkPending.isEmpty && stores.refusedTickets.isEmpty && stores.helperRefusedLocally.isEmpty)
        #expect(stores.pasteRecords.isEmpty)
    }

    @Test func eachStoreAloneMakesTheSessionNonEmpty() throws {
        let full = try filled()
        let clears: [(inout ChatSessionStores) -> Void] = [
            { $0.commandStates = [:] }, { $0.keyboardStates = [:] }, { $0.clipboardStates = [:] },
            { $0.captures = [:] }, { $0.captureRefusals = [:] }, { $0.capturedHistory = [] },
            { $0.pendingPaste = nil }, { $0.pendingPasteNonce = nil }, { $0.networkLines = [:] },
            { $0.networkRefusals = [:] }, { $0.networkPhases = [:] }, { $0.networkPending = [] },
            { $0.refusedTickets = [] }, { $0.helperRefusedLocally = [] },
            { $0.pasteRecords = [] },
        ]
        let keptOne = clears.indices.map { kept in
            clears.indices.filter { $0 != kept }.reduce(into: full) { stores, index in clears[index](&stores) }
        }
        #expect(keptOne.allSatisfy { !$0.isEmpty })
        #expect(clears.reduce(into: full) { stores, clear in clear(&stores) }.isEmpty)
    }

    @Test func onlyTheNewestPastesAreKept() {
        var stores = ChatSessionStores()
        for number in 1...25 { stores.recordPaste("salida \(number)", command: "ls") }
        #expect(stores.pasteRecords.map(\.output) == (6...25).map { "salida \($0)" })
        #expect(stores.pasteRecords.allSatisfy { $0.command == "ls" })
    }

    @Test func ticketIDsComeFromTheNetworkLines() throws {
        let stores = try filled()
        #expect(stores.ticketIDs == Set(stores.networkLines.values.map(\.ticketID)))
        #expect(stores.ticketIDs.count == 1)
        #expect(ChatSessionStores().ticketIDs.isEmpty)
    }
}

@Suite struct TerminalHistoryPersistenceTests {
    @Test func kindFollowsTemporaryThenTestMode() {
        #expect(ChatPersistence(isTemporary: false, hasOnlyTestTurns: false) == .persistent)
        #expect(ChatPersistence(isTemporary: false, hasOnlyTestTurns: true) == .testMode)
        #expect(ChatPersistence(isTemporary: true, hasOnlyTestTurns: true) == .temporary)
        #expect(ChatPersistence(isTemporary: true, hasOnlyTestTurns: false) == .temporary)
    }

    @Test func onlyPersistentChatsSave() {
        #expect(ChatPersistence.persistent.allowsSaving)
        #expect(!ChatPersistence.temporary.allowsSaving)
        #expect(!ChatPersistence.testMode.allowsSaving)
    }

    @Test func temporaryChatsTakeNoImageAndExportNothing() {
        #expect(!ChatPersistence.temporary.allowsImageAttach)
        #expect(!ChatPersistence.temporary.allowsExport)
        #expect(ChatPersistence.persistent.allowsImageAttach && ChatPersistence.persistent.allowsExport)
        #expect(ChatPersistence.testMode.allowsImageAttach && ChatPersistence.testMode.allowsExport)
    }
}

@Suite struct HistoryGroupingTests {
    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
        return calendar
    }

    private static func date(_ text: String) -> Date {
        (try? Date(text, strategy: .iso8601)) ?? .distantPast
    }

    private static func row(_ text: String) -> HistoryRow {
        HistoryRow(id: UUID(), title: text, modelName: nil, updatedAt: date(text))
    }

    private func periods(_ rows: [HistoryRow], now: String, zone: String = "Europe/Madrid") -> [HistoryPeriod: [String]] {
        let sections = HistoryGrouping.sections(rows, now: Self.date(now), calendar: Self.calendar(zone))
        return Dictionary(uniqueKeysWithValues: sections.map { ($0.period, $0.rows.map(\.title)) })
    }

    @Test func midnightSplitsTodayFromYesterday() {
        // Madrid is UTC+1 in winter: local midnight of 3 Dec is 2 Dec 23:00 UTC.
        let rows = ["2026-12-02T22:59:59Z", "2026-12-02T23:00:00Z", "2026-12-01T23:00:00Z", "2026-12-01T22:59:59Z"]
            .map(Self.row)
        let grouped = periods(rows, now: "2026-12-03T10:00:00Z")
        #expect(grouped[.today] == ["2026-12-02T23:00:00Z"])
        #expect(grouped[.yesterday] == ["2026-12-02T22:59:59Z", "2026-12-01T23:00:00Z"])
        #expect(grouped[.older] == ["2026-12-01T22:59:59Z"])
    }

    @Test func justAfterMidnightYesterdayIsTheFullPreviousDay() {
        let rows = ["2026-12-02T23:00:01Z", "2026-12-02T00:00:00Z", "2026-12-01T22:59:59Z"].map(Self.row)
        let grouped = periods(rows, now: "2026-12-02T23:00:01Z")
        #expect(grouped[.today] == ["2026-12-02T23:00:01Z"])
        #expect(grouped[.yesterday] == ["2026-12-02T00:00:00Z"])
        #expect(grouped[.older] == ["2026-12-01T22:59:59Z"])
    }

    @Test func dstChangeDayIsOneCalendarDay() {
        // Madrid moves to UTC+2 at 01:00 UTC on 29 Mar 2026: that day is 23 hours long.
        let rows = ["2026-03-28T23:00:00Z", "2026-03-28T22:59:59Z", "2026-03-27T23:00:00Z", "2026-03-27T22:59:59Z"]
            .map(Self.row)
        let grouped = periods(rows, now: "2026-03-29T21:30:00Z")
        #expect(grouped[.today] == ["2026-03-28T23:00:00Z"])
        #expect(grouped[.yesterday] == ["2026-03-28T22:59:59Z", "2026-03-27T23:00:00Z"])
        #expect(grouped[.older] == ["2026-03-27T22:59:59Z"])
        let dayAfter = periods(rows, now: "2026-03-30T08:00:00Z")
        #expect(dayAfter[.today] == nil)
        #expect(dayAfter[.yesterday] == ["2026-03-28T23:00:00Z"])
    }

    @Test func newYearCountsDecemberAsYesterday() {
        let rows = ["2027-01-01T00:30:00Z", "2026-12-31T05:00:00Z", "2026-12-30T12:00:00Z"].map(Self.row)
        let grouped = periods(rows, now: "2027-01-01T09:00:00Z", zone: "UTC")
        #expect(grouped[.today] == ["2027-01-01T00:30:00Z"])
        #expect(grouped[.yesterday] == ["2026-12-31T05:00:00Z"])
        #expect(grouped[.older] == ["2026-12-30T12:00:00Z"])
    }

    @Test func futureRowsCountAsTodayAndEmptySectionsAreLeftOut() {
        let sections = HistoryGrouping.sections([Self.row("2026-12-05T10:00:00Z")],
                                                now: Self.date("2026-12-03T10:00:00Z"), calendar: Self.calendar("UTC"))
        #expect(sections.map(\.period) == [.today])
        #expect(HistoryGrouping.sections([], now: .now, calendar: Self.calendar("UTC")).isEmpty)
    }

    @Test func sectionsAreInDrawerOrderNewestFirst() {
        let rows = ["2026-11-01T10:00:00Z", "2026-12-03T08:00:00Z", "2026-12-03T09:00:00Z"].map(Self.row)
        let sections = HistoryGrouping.sections(rows, now: Self.date("2026-12-03T10:00:00Z"),
                                                calendar: Self.calendar("UTC"))
        #expect(sections.map(\.period) == [.today, .older])
        #expect(sections[0].rows.map(\.title) == ["2026-12-03T09:00:00Z", "2026-12-03T08:00:00Z"])
        #expect(HistoryPeriod.allCases.map(\.title) == ["Hoy", "Ayer", "Anteriores"])
    }
}

@Suite struct TerminalHistoryTextTests {
    @Test func drawerCopyIsSingleLineSpanish() {
        let texts = [
            TerminalHistoryText.drawerTitle, TerminalHistoryText.openDrawer, TerminalHistoryText.closeDrawer,
            TerminalHistoryText.newConversation, TerminalHistoryText.temporaryConversation,
            TerminalHistoryText.untitled, TerminalHistoryText.empty, TerminalHistoryText.temporaryBanner,
            TerminalHistoryText.singleTurnNote, TerminalHistoryText.imageNotSaved, TerminalHistoryText.switchBlocked,
            TerminalHistoryText.deleteOne, TerminalHistoryText.deleteOneMessage, TerminalHistoryText.deleteAll,
            TerminalHistoryText.deleteAllTitle, TerminalHistoryText.cancel, TerminalHistoryText.delete,
        ]
        #expect(texts.allSatisfy { !$0.isEmpty && !$0.contains("\n") })
        #expect(TerminalHistoryText.newConversation == "Nueva conversación")
        #expect(TerminalHistoryText.temporaryConversation == "Conversación temporal")
        #expect(TerminalHistoryText.temporarySymbol == "eye.slash")
        #expect(TerminalHistoryText.singleTurnNote == "Cada mensaje se envía solo")
        #expect(TerminalHistoryText.imageNotSaved == "[imagen no guardada]")
        #expect(TerminalHistoryText.deleteAll == "Historial: borrar todo")
    }

    @Test func temporaryImageRefusalAndOpenFailuresAreSpanishAndDistinct() {
        #expect(TerminalHistoryText.imageInTemporary == "Las conversaciones temporales no admiten imágenes.")
        let newer = TerminalHistoryText.openFailed(.newer(version: 2))
        let damaged = TerminalHistoryText.openFailed(.damaged)
        #expect(newer.hasPrefix("No se pudo abrir") && newer.contains("otra versión"))
        #expect(damaged.hasPrefix("No se pudo abrir") && damaged.contains("dañada") && !damaged.contains("versión"))
    }

    @Test func bannerDisclosesWhatStillLeavesTheDevice() {
        let banner = TerminalHistoryText.temporaryBanner
        #expect(banner.hasPrefix("Temporal: no se guarda en este dispositivo."))
        #expect(banner.contains("también las copiadas"))
        #expect(banner.contains("proveedores remotos"))
    }

    @Test func deleteAllNamesUnreadableFilesOnlyWhenThereAreAny() {
        let plain = TerminalHistoryText.deleteAllMessage(saved: 3, unreadable: 0)
        #expect(plain == "Se borran 3 conversaciones de este iPhone. No se puede deshacer.")
        let withUnreadable = TerminalHistoryText.deleteAllMessage(saved: 1, unreadable: 2)
        #expect(withUnreadable.contains("1 conversación de este iPhone"))
        #expect(withUnreadable.contains("2 archivos que esta versión de la app no puede abrir"))
        #expect(TerminalHistoryText.deleteAllMessage(saved: 0, unreadable: 1).contains("1 archivo que"))
    }

    @Test func deleteAllAgreesInNumberAndSkipsAnEmptyCount() {
        #expect(TerminalHistoryText.deleteAllMessage(saved: 1, unreadable: 0)
            == "Se borra 1 conversación de este iPhone. No se puede deshacer.")
        #expect(TerminalHistoryText.deleteAllMessage(saved: 0, unreadable: 1)
            == "Se borra 1 archivo que esta versión de la app no puede abrir. No se puede deshacer.")
        #expect(TerminalHistoryText.deleteAllMessage(saved: 0, unreadable: 2)
            == "Se borran 2 archivos que esta versión de la app no puede abrir. No se puede deshacer.")
    }

    @Test func deleteAllSaysThatAnUnsavedOpenChatIsLostToo() {
        let messages = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) {
                TerminalHistoryText.deleteAllMessage(saved: 200, unreadable: 0, losesOpenChat: true)
            }
        }
        #expect(messages == [
            "Se borran 200 conversaciones de este iPhone. También se pierde la conversación abierta, que no está "
                + "guardada. No se puede deshacer.",
            "200 conversations are deleted from this iPhone. The open conversation, which is not saved, is lost too. "
                + "This cannot be undone.",
            "이 iPhone에서 대화 200개가 삭제됩니다. 저장되지 않은 현재 열린 대화도 사라집니다. 이 동작은 취소할 수 없습니다.",
            "将从此iPhone上删除200个对话。当前打开的对话尚未保存，也会丢失。此操作不能撤销。",
        ])
    }

    @Test func deleteAllLosesOnlyAnOpenChatWithoutASavedCopy() {
        let saved = HistoryRow(id: UUID(), title: "t", modelName: nil, updatedAt: .distantPast)
        let listing = HistoryListing(rows: [saved], unreadable: [])
        func loses(_ id: UUID, _ persistence: ChatPersistence = .persistent, hasPrompt: Bool = true) -> Bool {
            ConversationDrawerRules.deletingAllLosesOpenChat(listing: listing, openID: id, persistence: persistence,
                                                             hasPrompt: hasPrompt)
        }
        #expect(loses(UUID()))
        #expect(!loses(saved.id) && !loses(UUID(), hasPrompt: false))
        #expect(!loses(UUID(), .temporary) && !loses(UUID(), .testMode))
    }

    @Test func capMessagesSayHowToFreeSpaceAndKeepTheChat() {
        let count = TerminalHistoryText.blocked(.conversationLimit(200))
        #expect(count.contains("200 conversaciones") && count.contains("Borra alguna"))
        #expect(count.contains("sigue abierta"))
        let size = TerminalHistoryText.blocked(.textLimit(HistoryLimits.standard.maxTextBytes))
        #expect(size.contains("2 MB") && size.contains("nueva conversación"))
        #expect(TerminalHistoryText.blocked(.unreadableFile(.newer(version: 2))).contains("otra versión"))
        #expect(TerminalHistoryText.blocked(.writeFailed).contains("reintenta"))
    }

    @Test func damagedFileMessageDoesNotBlameAnotherVersion() {
        let damaged = TerminalHistoryText.blocked(.unreadableFile(.damaged))
        #expect(damaged.contains("dañada") && damaged.contains("no se sobrescribe"))
        #expect(!damaged.contains("otra versión"))
    }

    @Test func deleteOneTitleQuotesTheConversation() {
        #expect(TerminalHistoryText.deleteOneTitle("lista archivos") == "¿Borrar «lista archivos»?")
        #expect(TerminalHistoryText.unreadableNote(1).hasPrefix("1 conversación no se puede abrir"))
        #expect(TerminalHistoryText.unreadableNote(3).hasPrefix("3 conversaciones no se pueden abrir"))
    }
}
