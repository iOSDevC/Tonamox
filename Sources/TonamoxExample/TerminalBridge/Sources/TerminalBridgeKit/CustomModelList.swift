import Foundation

/// Model ids the owner saved for one provider in «Modelo de …», beyond the preset's default and suggestions. Stored
/// as JSON under ``defaultsKey(for:)``; trimmed, without duplicates, at most ``limit``, oldest first. Only ids that
/// pass ``isSavable(_:)`` are kept.
public struct CustomModelList: Hashable, Sendable {
    public static let limit = 20
    public static var saveTitle: String {
        AppLanguage.current.pick(es: "Guardar este identificador", en: "Save This Identifier",
                                 ko: "이 식별자 저장", zh: "保存此标识符")
    }
    public static var savedHeader: String { ProvidersFormText.savedHeader }
    public static var deleteTitle: String {
        AppLanguage.current.pick(es: "Borrar", en: "Delete", ko: "삭제", zh: "删除")
    }
    public static let maximumLength = 128
    /// Prefixes of API keys: a key pasted into the model field by mistake must not land in plaintext UserDefaults.
    static let keyPrefixes = ["sk-", "xai-", "AIza", "gsk_"]
    private static let disallowed = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)

    public private(set) var ids: [String]

    public init(_ ids: [String] = []) {
        var kept: [String] = []
        for id in ids {
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.isSavable(trimmed) && !kept.contains(trimmed) { kept.append(trimmed) }
        }
        self.ids = Array(kept.prefix(Self.limit))
    }

    public static func defaultsKey(for preset: ProviderPreset) -> String {
        "remote." + preset.id.rawValue + ".customModels"
    }

    /// Non-empty once trimmed, at most ``maximumLength`` characters, no inner whitespace or control characters, and
    /// not shaped like an API key.
    public static func isSavable(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumLength,
              trimmed.rangeOfCharacter(from: disallowed) == nil else { return false }
        return !keyPrefixes.contains { trimmed.hasPrefix($0) }
    }

    /// Adds `id` unless it is not ``isSavable(_:)``, already saved, or one of `builtIn` (the default and the
    /// suggestions). At the limit the oldest saved id makes room.
    public func adding(_ id: String, builtIn: [String]) -> CustomModelList {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSavable(trimmed), !ids.contains(trimmed), !builtIn.contains(trimmed) else { return self }
        return CustomModelList(Array((ids + [trimmed]).suffix(Self.limit)))
    }

    public func removing(_ id: String) -> CustomModelList {
        CustomModelList(ids.filter { $0 != id })
    }

    /// What the stored model becomes after deleting `id`: "" (the default) when `id` was in use.
    public static func selection(afterDeleting id: String, selected: String) -> String {
        selected.trimmingCharacters(in: .whitespacesAndNewlines) == id ? "" : selected
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(ids) }

    /// Corrupt or missing data reads as an empty list.
    public static func decoded(_ data: Data?) -> CustomModelList {
        guard let data, let ids = try? JSONDecoder().decode([String].self, from: data) else { return CustomModelList() }
        return CustomModelList(ids)
    }
}

/// Per-model prices the owner picked from a provider's full list (Venice), kept so the cost cap and the consent
/// sheet can price that model before sending. JSON under ``defaultsKey(for:)``.
public struct StoredModelPrice: Codable, Hashable, Sendable {
    public let inputUSDPerMillion: Decimal
    public let outputUSDPerMillion: Decimal

    public init(inputUSDPerMillion: Decimal, outputUSDPerMillion: Decimal) {
        self.inputUSDPerMillion = inputUSDPerMillion
        self.outputUSDPerMillion = outputUSDPerMillion
    }

    /// From the list's numbers via their decimal text, so 0.7 stays 0.7; nil when the list gives no price.
    public init?(_ entry: ProviderModelEntry) {
        guard let input = entry.inputUSDPerMillion, let output = entry.outputUSDPerMillion,
              input >= 0, output >= 0,
              let inputPrice = Decimal(string: String(input), locale: Self.posix),
              let outputPrice = Decimal(string: String(output), locale: Self.posix) else { return nil }
        self.init(inputUSDPerMillion: inputPrice, outputUSDPerMillion: outputPrice)
    }

    public static func defaultsKey(for preset: ProviderPreset) -> String {
        "remote." + preset.id.rawValue + ".prices"
    }

    public static func decoded(_ data: Data?) -> [String: StoredModelPrice] {
        guard let data, let prices = try? JSONDecoder().decode([String: StoredModelPrice].self, from: data) else {
            return [:]
        }
        return prices
    }

    public static func encoded(_ prices: [String: StoredModelPrice]) -> Data? { try? JSONEncoder().encode(prices) }

    private static let posix = Locale(identifier: "en_US_POSIX")
}
