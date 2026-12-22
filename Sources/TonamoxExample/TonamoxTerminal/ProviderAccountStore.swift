import Foundation
import TerminalBridgeKit
import TonamoxCore

/// What the remote engine knew about its last reply: the ledger record, the allow-listed response info and a named
/// limit error. Never holds the prompt, the key or a raw header outside TonamoxCore's allow-list.
struct RemoteReplyAccounting: Sendable {
    let presetID: ProviderPresetID?
    let costRecord: CostLedger.Record?
    let responseInfo: RemoteResponseInfo?
    let fromCache: Bool
    let limit: RemoteLimitKind?
    /// The provider answered 2xx and the stream completed.
    var succeeded = false
}

/// The usage caption of one reply bubble.
struct RemoteUsageCaption: Hashable {
    let line: String
    let spoken: String
}

/// The last balance and rate limits seen per provider (Claude and Venice), kept in this app's UserDefaults only:
/// not the App Group, not iCloud. Also the low-balance threshold and the once-per-session notice.
@MainActor
final class ProviderAccountStore {
    static let shared = ProviderAccountStore()
    /// A snapshot from an earlier launch is shown as history, never as the current balance.
    static let launchID = UUID().uuidString
    /// Claude and Venice only; the other presets keep their existing chat (owner scope, 2026-12-01).
    static let accountPresets: Set<ProviderPresetID> = [.anthropic, .venice]

    private let defaults: UserDefaults
    private var warnedSession: UUID?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func accountKey(_ preset: ProviderPreset) -> String { "remote." + preset.id.rawValue + ".account" }

    static func thresholdKey(_ preset: ProviderPreset) -> String {
        "remote." + preset.id.rawValue + LowBalanceRule.thresholdDefaultsKeySuffix
    }

    func snapshot(for preset: ProviderPreset) -> ProviderAccountSnapshot? {
        ProviderAccountSnapshot.decoded(defaults.data(forKey: Self.accountKey(preset)))
    }

    func threshold(for preset: ProviderPreset) -> Decimal {
        LowBalanceRule.threshold(stored: defaults.object(forKey: Self.thresholdKey(preset)) as? Double)
    }

    /// The caption, the store update and the low-balance notice for one finished remote turn.
    func settle(_ accounting: RemoteReplyAccounting, ledger: CostLedger? = nil, now: Date = .now)
        -> (caption: RemoteUsageCaption?, isBilled: Bool, lowBalanceNotice: String?)? {
        // Optional instead of `= .shared`: a default argument is evaluated outside the main actor in Swift 5 mode.
        let ledger = ledger ?? .shared
        guard let presetID = accounting.presetID, Self.accountPresets.contains(presetID) else { return nil }
        let preset = ProviderPreset.preset(presetID)
        let headers = accounting.responseInfo?.headers ?? [:]
        let record = accounting.costRecord
        var balanceAfter: ProviderBalance?
        var warnBalance: ProviderBalance?
        var limits: [ProviderRateLimit] = []

        switch presetID {
        case .venice:
            let before = VeniceHeaderParser.balanceBefore(headers)
            // `costUSD` is the reported cost when Venice sent one, else the price table's.
            if !before.isEmpty {
                let after = ProviderBalance.after(before: before, costUSD: record?.costUSD,
                                                  costDiem: record?.reportedCostDiem)
                balanceAfter = after
                warnBalance = .remembered(before: before, after: after)
            }
            limits = VeniceHeaderParser.rateLimits(headers, now: now)
            let previous = snapshot(for: preset)
            if accounting.limit == .insufficientBalance {
                store(.exhausted(previous: previous, now: now, launchID: Self.launchID), for: preset)
            } else if let updated = ProviderAccountSnapshot.afterVeniceTurn(
                previous: previous, headers: headers, costUSD: record?.costUSD, costDiem: record?.reportedCostDiem,
                succeeded: accounting.succeeded && !accounting.fromCache, now: now, launchID: Self.launchID) {
                store(updated, for: preset)
            }
        default:
            limits = AnthropicHeaderParser.rateLimits(headers, now: now)
            if let updated = ProviderAccountSnapshot.afterAnthropicTurn(
                previous: snapshot(for: preset), headers: headers, now: now, launchID: Self.launchID) {
                store(updated, for: preset)
            }
        }

        let facts = RemoteUsageFacts(
            inputTokens: record?.usage?.inputTokens, outputTokens: record?.usage?.outputTokens,
            cachedInputTokens: record?.usage?.cachedInputTokens, costUSD: record?.costUSD,
            costDiem: record?.reportedCostDiem, costOrigin: Self.origin(record, providerName: preset.shortName),
            fromCache: accounting.fromCache, balanceAfter: balanceAfter, rateLimits: limits,
            statusCode: accounting.responseInfo?.statusCode, resetIsBucketRefill: presetID == .anthropic)
        let caption = record != nil || accounting.fromCache
            ? RemoteUsageCaption(line: RemoteUsageLine.text(facts, now: now),
                                 spoken: RemoteUsageLine.spoken(facts, now: now))
            : nil

        var notice: String?
        let limitUSD = threshold(for: preset)
        if presetID == .venice,
           LowBalanceRule.shouldWarn(balanceAfter: warnBalance, thresholdUSD: limitUSD,
                                     alreadyWarned: warnedSession == ledger.sessionID),
           let usd = warnBalance?.usd {
            warnedSession = ledger.sessionID
            notice = LowBalanceRule.notice(providerName: preset.displayName, balanceUSD: usd, thresholdUSD: limitUSD)
        }
        return (caption, record?.costUSD != nil, notice)
    }

    private func store(_ snapshot: ProviderAccountSnapshot, for preset: ProviderPreset) {
        defaults.set(snapshot.encoded(), forKey: Self.accountKey(preset))
    }

    static func origin(_ record: CostLedger.Record?, providerName: String) -> RemoteCostOrigin {
        switch record?.costOrigin {
        case .reported: .reported(providerName: providerName)
        case .priceTable: .priceTable
        case .estimate: .estimate
        case .localNetwork: .localNetwork
        case .unknown, nil: .unknown
        }
    }

    // MARK: Prices

    /// Claude's dated table and the Venice prices stored from its model list, registered in the shared ledger at
    /// launch so chat turns are priced before any judge run.
    static func registerPrices(ledger: CostLedger? = nil, defaults: UserDefaults = .standard) {
        let ledger = ledger ?? .shared
        for entry in ClaudeJudgePrices.allKnown {
            ledger.setPrice(tokenPrice(entry.price.inputUSDPerMillion, entry.price.outputUSDPerMillion),
                            provider: ProviderPreset.anthropic.keychainAccount, model: entry.model)
        }
        let venice = ProviderPreset.venice
        let stored = StoredModelPrice.decoded(defaults.data(forKey: StoredModelPrice.defaultsKey(for: venice)))
        for (model, price) in stored {
            ledger.setPrice(tokenPrice(price.inputUSDPerMillion, price.outputUSDPerMillion),
                            provider: venice.keychainAccount, model: model)
        }
    }

    /// Keeps and registers the price of a model picked from the provider's full list; one without a price is left
    /// unpriced («Coste desconocido»).
    static func rememberPrice(of entry: ProviderModelEntry, for preset: ProviderPreset,
                              ledger: CostLedger? = nil, defaults: UserDefaults = .standard) {
        let ledger = ledger ?? .shared
        guard let price = StoredModelPrice(entry) else { return }
        let key = StoredModelPrice.defaultsKey(for: preset)
        var stored = StoredModelPrice.decoded(defaults.data(forKey: key))
        stored[entry.id] = price
        defaults.set(StoredModelPrice.encoded(stored), forKey: key)
        ledger.setPrice(tokenPrice(price.inputUSDPerMillion, price.outputUSDPerMillion),
                        provider: preset.keychainAccount, model: entry.id)
    }

    private static func tokenPrice(_ input: Decimal, _ output: Decimal) -> TokenPrice {
        TokenPrice(inputUSDPerMillion: input, outputUSDPerMillion: output)
    }
}
