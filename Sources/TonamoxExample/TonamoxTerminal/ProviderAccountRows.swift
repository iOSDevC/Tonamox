import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// The account part of the Claude and Venice cards: what the last responses said about the balance and the rate
/// limits, the session spend, and (Venice) the low-balance threshold. Read from this device only.
struct ProviderAccountRows: View {
    let preset: ProviderPreset
    @ObservedObject private var ledger = CostLedger.shared
    @AppStorage private var threshold: Double

    init(preset: ProviderPreset) {
        self.preset = preset
        _threshold = AppStorage(wrappedValue: NSDecimalNumber(decimal: LowBalanceRule.defaultThresholdUSD).doubleValue,
                                ProviderAccountStore.thresholdKey(preset))
    }

    var body: some View {
        let now = Date.now
        let snapshot = ProviderAccountStore.shared.snapshot(for: preset)
        let suffix = preset.id.rawValue
        switch preset.id {
        case .venice:
            Text(verbatim: ProviderAccountText.venice(snapshot, now: now, launchID: ProviderAccountStore.launchID))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("providers.account." + suffix)
            Stepper(value: $threshold, in: 0.5...500, step: 0.5) {
                Text(verbatim: ProviderAccountText.thresholdLabel(LowBalanceRule.threshold(stored: threshold)))
            }
            .accessibilityIdentifier("providers.lowBalance." + suffix)
            Text(verbatim: ProviderAccountText.thresholdFooter)
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        default:
            Text(verbatim: ProviderAccountText.claude(
                sessionCostUSD: ledger.sessionCostUSD(provider: preset.keychainAccount), snapshot: snapshot, now: now,
                launchID: ProviderAccountStore.launchID))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("providers.account." + suffix)
            Link(destination: ProviderAccountText.claudeBillingURL) {
                Label(ProviderAccountText.claudeBillingLink, systemImage: ProvidersFormText.getKeySymbol)
            }
            .accessibilityIdentifier("providers.billing." + suffix)
        }
    }
}
