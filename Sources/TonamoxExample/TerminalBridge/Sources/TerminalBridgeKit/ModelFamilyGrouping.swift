import Foundation

/// Downloaded versions (quantizations) of one model in one format, shown as one card.
public struct ModelFamily<Item: Identifiable>: Identifiable where Item.ID == String {
    /// Normalised base name plus format; stable across launches, so it can name accessibility identifiers.
    public let id: String
    public let name: String
    public let format: LocalWeightsFormat
    /// In input order; never empty.
    public let members: [Item]

    /// The member the card shows: the version picked on the card, else the model in use, else the first.
    public func memberID(chosen: String?, selectedID: String?) -> String {
        let ids = members.map(\.id)
        if let chosen, ids.contains(chosen) { return chosen }
        if let selectedID, ids.contains(selectedID) { return selectedID }
        return ids[0]
    }

    public func member(chosen: String?, selectedID: String?) -> Item {
        let id = memberID(chosen: chosen, selectedID: selectedID)
        return members.first { $0.id == id } ?? members[0]
    }
}

extension ModelFamily: Sendable where Item: Sendable {}
extension ModelFamily: Equatable where Item: Equatable {}

public enum ModelFamilyGrouping {
    /// "gemma-4-E2B-it-Q4_K_M.gguf" and "gemma-4-E2B-it-Q8_0.gguf" share a key; a GGUF and an MLX of one model do not.
    public static func key(title: String, format: LocalWeightsFormat) -> String {
        let base = ModelSearchFilter.compacted(ModelSearchFilter.folded(ModelCardText.familyName(title)))
        return base + "-" + format.rawValue.lowercased()
    }

    /// Families in the order of their first member; members keep input order.
    public static func families<Item: Identifiable>(
        _ items: [Item], title: (Item) -> String, format: (Item) -> LocalWeightsFormat
    ) -> [ModelFamily<Item>] where Item.ID == String {
        let grouped = Dictionary(grouping: items.indices) { key(title: title(items[$0]), format: format(items[$0])) }
        return grouped
            .sorted { $0.value[0] < $1.value[0] }
            .map { entry in
                let members = entry.value.map { items[$0] }
                return ModelFamily(id: entry.key, name: ModelCardText.familyName(title(members[0])),
                                   format: format(members[0]), members: members)
            }
    }
}
