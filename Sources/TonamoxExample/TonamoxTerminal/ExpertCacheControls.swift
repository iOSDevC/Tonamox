import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// «Caché de expertos» for the selected on-device mixture of experts, kept per model; nothing for a model that would
/// not use one. Applies the next time the model loads; the chat's next turn reloads it.
struct ExpertCacheControls: View {
    let choice: ModelChoice
    let local: Model
    /// Rebuilds the catalogue, so the selected choice carries the new setting.
    let onChange: () -> Void
    @ObservedObject private var manager = ModelManager.shared
    /// Re-reads the stored setting after a change; the preferences are not observable.
    @State private var revision = 0
    /// Only redraws: the app can turn the cache off by itself while this is on screen.
    @AppStorage(ExpertCacheTurnedOffStore.defaultsKey) private var turnedOff: Data?
    /// Going to the background unloads the model, which is when its last use is written.
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let _ = (revision, scenePhase, turnedOff)
        let profile = HardwareProfile.current()
        let sizing = LocalModelCatalog.sizingModel(for: local, catalogueID: choice.catalogueID)
        if LocalModelCatalog.offersExpertCache(sizing, profile: profile) {
            rows(ExpertCacheSummary(stored: ExpertCachePreferences().setting(for: local.id),
                                    fitsNow: fitCheckNow(for: sizing, limit: profile)) { bytes, reads in
                let options = ExpertCacheOptions(.cache(bytes: bytes, reads: reads))
                return HardwareAnalyzer.expertCacheFits(sizing.withExpertCache(options), profile: profile)
            })
        }
    }

    /// What the load itself checks: the experts already placed on the CPU and the memory free now, where an unknown
    /// reading counts as none. Nil while any model is loaded, loading or still being freed.
    private func fitCheckNow(for sizing: Model, limit: HardwareProfile) -> ExpertCacheSummary.FitCheck? {
        guard !manager.hasInstancesInMemory, !manager.hasRunningLoads,
              !manager.states.values.contains(where: { $0 == .ready || $0 == .loading }) else { return nil }
        let freeGB = Double(HardwareProfile.availableMemoryBytes() ?? 0) / 1_073_741_824
        let free = HardwareProfile(totalMemoryGB: limit.totalMemoryGB, availableMemoryGB: freeGB,
                                   deviceName: limit.deviceName, memoryBandwidthGBs: limit.memoryBandwidthGBs)
        return { bytes, reads in
            let options = ExpertCacheOptions(.cache(bytes: bytes, reads: reads))
            return HardwareAnalyzer.expertCacheFits(sizing.withExpertCache(options), placement: .cpu, profile: free)
        }
    }

    @ViewBuilder
    private func rows(_ summary: ExpertCacheSummary) -> some View {
        Picker(selection: Binding(get: { summary.selected }, set: { select($0) })) {
            ForEach(summary.options, id: \.self) { option in
                Text(verbatim: ExpertCacheText.optionTitle(option)).tag(option)
            }
        } label: {
            Text(verbatim: ExpertCacheText.title)
        }
        .accessibilityIdentifier("model.expertCache")
        if let reads = summary.selected.reads {
            Picker(selection: Binding(get: { reads }, set: { select(summary.selected.reading($0)) })) {
                ForEach(ExpertCacheSetting.ReadMode.allCases, id: \.self) { mode in
                    Text(verbatim: ExpertCacheText.readsOption(mode)).tag(mode)
                }
            } label: {
                Text(verbatim: ExpertCacheText.readsTitle)
            }
            .accessibilityIdentifier("model.expertCache.reads")
        }
        if let record = ExpertCacheTurnedOffStore().value(for: local.id) {
            ExpertCacheTurnedOffNotice(modelID: local.id, record: record, onChange: onChange)
        }
        note(ExpertCacheText.footer, identifier: "model.expertCache.footer")
        if let memory = summary.memoryNote {
            note(memory, identifier: "model.expertCache.memory")
        }
        if let warning = summary.warning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("model.expertCache.warning")
        }
        if let use = lastUse(of: summary.selected) {
            note(ExpertCacheText.lastUse(ExpertCacheLastUse(use)), identifier: "model.expertCache.lastUse")
        }
    }

    private func note(_ text: String, identifier: String) -> some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }

    /// Nil when the last load used another size or read mode: its figures would read as the selected setting's.
    private func lastUse(of setting: ExpertCacheSetting) -> ExpertCacheUse? {
        guard let options = ExpertCacheOptions(setting), let use = ExpertCacheUse.last(for: local),
              use.options == options else { return nil }
        return use
    }

    private func select(_ setting: ExpertCacheSetting) {
        ExpertCacheTurnedOffStore().forget(modelID: local.id)
        ExpertCachePreferences().set(setting, for: local.id)
        revision += 1
        onChange()
    }
}

extension ExpertCacheOptions {
    /// Nil when off.
    init?(_ setting: ExpertCacheSetting) {
        guard case .cache(let bytes, let reads) = setting else { return nil }
        self.init(bytes: bytes, reads: ReadMode(reads))
    }
}

private extension ExpertCacheOptions.ReadMode {
    init(_ reads: ExpertCacheSetting.ReadMode) {
        self = switch reads {
        case .automatic: .automatic
        case .mapped: .mapped
        case .direct: .direct
        }
    }
}

extension ExpertCacheLastUse {
    init(_ use: ExpertCacheUse) {
        switch use.result {
        case .noData, .unconfirmed: self = .noData
        case .notUsed: self = .notUsed
        case .used:
            guard let reply = use.decodeLookups else {
                self = .notUsedInReply
                return
            }
            self = .used(hits: reply.hits, misses: reply.misses, uploadedBytes: reply.uploadedBytes,
                         directReadBytes: use.directReadBytes, directReadsFailed: use.directReadsFailed)
        }
    }
}

extension ExpertCacheError {
    /// The refusal in the app's language; TonamoxCore's own messages are English.
    var terminalText: String {
        switch self {
        case .tooLarge: ExpertCacheText.doesNotFit
        // Only a size too large is expected here: the control is hidden where no cache can work.
        case .unsupported, .unavailableHere, .toolFormat, .engineRefused: ExpertCacheText.engineRefused
        }
    }
}
