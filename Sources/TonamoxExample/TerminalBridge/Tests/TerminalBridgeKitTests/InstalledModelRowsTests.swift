import Testing
@testable import TerminalBridgeKit

@Suite struct InstalledModelRowsTests {
    private struct Row: Equatable {
        let id: String?
        var entry: String?
    }

    private func rows(catalogue: [Row] = [], modified: [Row] = [], files: [Row]) -> InstalledModelRows<Row> {
        InstalledModelRows(catalogue: catalogue, modified: modified, files: files, id: \.id)
    }

    @Test func aModifiedCatalogueFileIsListedOnceWithItsEntryAndKeepsItsPlace() {
        let merged = rows(modified: [Row(id: "huihui", entry: "abliterated")],
                          files: [Row(id: "aaa"), Row(id: "huihui"), Row(id: "zzz")])
        #expect(merged.files == [Row(id: "aaa"), Row(id: "huihui", entry: "abliterated"), Row(id: "zzz")])
        #expect(merged.catalogue.isEmpty)
    }

    @Test func aModifiedSnapshotWithoutAFileGoesLast() {
        let merged = rows(modified: [Row(id: "mlx", entry: "heretic")], files: [Row(id: "aaa")])
        #expect(merged.files == [Row(id: "aaa"), Row(id: "mlx", entry: "heretic")])
    }

    @Test func aFileOfAListedCatalogueModelOrWithoutAnIDIsLeftOut() {
        let listed = Row(id: "gemma", entry: "gemma4")
        let merged = rows(catalogue: [listed], files: [Row(id: "gemma"), Row(id: nil), Row(id: "b"), Row(id: "b")])
        #expect(merged.catalogue == [listed])
        #expect(merged.files == [Row(id: "b")])
    }
}
