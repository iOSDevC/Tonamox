import Foundation

/// The on-disk rows of the model picker, one per weights id.
public struct InstalledModelRows<Row> {
    /// Catalogue models.
    public let catalogue: [Row]
    /// Everything else on disk, plus the catalogue models without safety filters.
    public let files: [Row]

    /// A `modified` row takes its file's place, or goes last without one (MLX): the first row is the default model at
    /// launch, so moving one without safety filters up could make it the default.
    public init(catalogue: [Row], modified: [Row], files: [Row], id: (Row) -> String?) {
        var seen = Set(catalogue.compactMap(id))
        var modifiedByID: [String: Row] = [:]
        for row in modified {
            if let key = id(row), modifiedByID[key] == nil { modifiedByID[key] = row }
        }
        self.catalogue = catalogue
        self.files = (files + modified).compactMap { row in
            guard let key = id(row), seen.insert(key).inserted else { return nil }
            return modifiedByID[key] ?? row
        }
    }
}
