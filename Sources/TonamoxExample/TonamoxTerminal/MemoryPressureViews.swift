import SwiftUI
import TerminalBridgeKit

/// The switch, then the last memory events with their figures, updated while one is still being measured.
struct MemoryEventsSection: View {
    @Environment(MemoryPressureController.self) private var controller: MemoryPressureController?
    @AppStorage(MemoryEventLog.defaultsKey) private var stored: Data?

    var body: some View {
        if let controller {
            Section {
                Toggle(isOn: Binding(get: { controller.reactsToPressure },
                                     set: { controller.reactsToPressure = $0 })) {
                    Text(verbatim: MemoryPressureText.reactionSwitch)
                }
                .accessibilityIdentifier("model.memoryReaction")
            } footer: {
                Text(verbatim: MemoryPressureText.reactionFooter)
            }
        }
        let events = MemoryEventLog(data: stored).entries
        Section {
            if events.isEmpty {
                Text(verbatim: MemoryPressureText.logEmpty).foregroundStyle(.secondary)
            }
            ForEach(events, content: row)
        } header: {
            Text(verbatim: MemoryPressureText.logTitle)
        }
    }

    private func row(_ entry: MemoryEventEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: MemoryPressureText.headline(entry, launchID: BackgroundModelRelease.launchID))
            Text(verbatim: MemoryPressureText.detail(entry))
                .font(.footnote)
                .foregroundStyle(.secondary)
            DisclosureGroup {
                ForEach(entry.samples, id: \.self) { sample in
                    Text(verbatim: MemoryPressureText.figures(sample))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } label: {
                Text(verbatim: MemoryPressureText.figuresTitle).font(.footnote)
            }
        }
        .accessibilityIdentifier("model.memoryEvent")
    }
}

/// An expert cache the app turned off, with the button that gives it back.
struct ExpertCacheTurnedOffNotice: View {
    let modelID: String
    let record: ExpertCacheTurnedOff
    /// Rebuilds the catalogue, so the selected choice carries the setting again.
    let onChange: () -> Void
    /// Nil where the notice stays until the setting changes.
    var onDismiss: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(verbatim: MemoryPressureText.cacheTurnedOff(record))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "memorychip")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if let bytes = record.setting?.bytes {
                Button {
                    ExpertCacheTurnedOffStore().turnOnAgain(modelID: modelID)
                    onChange()
                } label: {
                    Text(verbatim: MemoryPressureText.turnCacheOnAgain(bytes: bytes))
                }
                .accessibilityIdentifier("model.expertCache.turnOnAgain")
            }
            if let onDismiss {
                Button(action: onDismiss) {
                    Text(verbatim: MemoryPressureText.dismiss)
                }
                .accessibilityIdentifier("model.expertCache.dismiss")
            }
        }
        .font(.footnote)
        .buttonStyle(.borderless)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("model.expertCache.turnedOff")
    }
}

/// Above the composer: a cache turned off because the app closed with it on, until it is dismissed.
struct ExpertCacheClosureBanner: View {
    @ObservedObject var chat: TerminalChatViewModel
    @AppStorage(ExpertCacheTurnedOffStore.defaultsKey) private var stored: Data?

    var body: some View {
        // The value itself is read through the store; `stored` only redraws.
        let _ = stored
        let pending = ExpertCacheTurnedOffStore().all
            .filter { $0.value.reason == .appClosed && !$0.value.isDismissed }
            .min { $0.key < $1.key }
        if let pending {
            ExpertCacheTurnedOffNotice(modelID: pending.key, record: pending.value, onChange: chat.refreshCatalog) {
                ExpertCacheTurnedOffStore().dismiss(modelID: pending.key)
            }
            // As the control: the setting must not change while a turn or a run uses the model.
            .disabled(chat.isBusy || chat.isRunningCapabilityTests)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.1))
        }
    }
}
