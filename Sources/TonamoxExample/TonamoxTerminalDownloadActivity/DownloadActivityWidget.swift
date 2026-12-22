import ActivityKit
import AppIntents
import os
import SwiftUI
import TerminalBridgeKit
import WidgetKit

@main
struct DownloadActivityBundle: WidgetBundle {
    #if DEBUG
    private static let log = Logger(subsystem: "dev.tonamox.remote", category: "DownloadActivityLanguage")
    #endif

    init() {
        // Its own process, so the app's bootstrap does not reach it. Not `Bundle.main.preferredLocalizations`: in the
        // extension a list with neither language resolves to English, in the app to Spanish (simulator, 2026-12-04).
        AppLanguage.bootstrap(preferredLocalizations: Locale.preferredLanguages)
        #if DEBUG
        let preferred = Bundle.main.preferredLocalizations.joined(separator: ",")
        let kit = AppLanguage.current.rawValue
        let user = Locale.preferredLanguages.joined(separator: ",")
        let bundled = Bundle.main.localizations.joined(separator: ",")
        Self.log.notice("""
            TNX-LANGUAGE appex preferred=\(preferred, privacy: .public) kit=\(kit, privacy: .public) \
            user=\(user, privacy: .public) bundled=\(bundled, privacy: .public)
            """)
        #endif
    }

    var body: some Widget {
        DownloadActivityWidget()
    }
}

/// Tonamox Remote's model download on the Lock Screen and in the Dynamic Island. It moves only while the app runs:
/// with no push server, a suspended app's activity keeps its last values and reads «En segundo plano» once stale.
struct DownloadActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            DownloadLockScreenView(fileKey: context.attributes.fileKey, content: context.state,
                                   isStale: context.isStale)
        } dynamicIsland: { context in
            let content = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DownloadRing(content: content)
                        .frame(width: 40, height: 40)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(verbatim: DownloadActivityText.percent(content))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: DownloadActivityText.title(content))
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: DownloadActivityText.progress(content))
                                .font(.subheadline)
                                .monospacedDigit()
                            Text(verbatim: DownloadActivityText.status(content, isStale: context.isStale))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if !content.state.isFinal {
                            StopDownloadButton(fileKey: context.attributes.fileKey)
                        }
                    }
                }
            } compactLeading: {
                DownloadRing(content: content)
                    .frame(width: 20, height: 20)
            } compactTrailing: {
                Text(verbatim: DownloadActivityText.percent(content))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
            } minimal: {
                DownloadRing(content: content)
                    .frame(width: 20, height: 20)
            }
            .keylineTint(DownloadRing.tint(for: content.state))
        }
    }
}

struct DownloadLockScreenView: View {
    let fileKey: String
    let content: DownloadActivityContent
    let isStale: Bool

    var body: some View {
        HStack(spacing: 14) {
            DownloadRing(content: content)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: DownloadActivityText.title(content))
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: DownloadActivityText.progress(content))
                    .font(.subheadline)
                    .monospacedDigit()
                Text(verbatim: DownloadActivityText.status(content, isStale: isStale))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if !content.state.isFinal {
                StopDownloadButton(fileKey: fileKey)
            }
        }
        .padding(16)
    }
}

/// A ring filled to the fraction, with the state's symbol inside.
struct DownloadRing: View {
    let content: DownloadActivityContent

    var body: some View {
        let tint = Self.tint(for: content.state)
        ZStack {
            Circle()
                .stroke(tint.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: content.fraction ?? 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: Self.symbol(for: content.state))
                .font(.system(size: 9, weight: .bold))
                .imageScale(.small)
                .foregroundStyle(tint)
        }
        .padding(1.5)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: DownloadActivityText.state(content.state)))
        .accessibilityValue(Text(verbatim: DownloadActivityText.percent(content)))
    }

    static func tint(for state: DownloadActivityContent.Stage) -> Color {
        switch state {
        case .downloading, .verifying: .orange
        case .waitingForNetwork, .paused: .yellow
        case .finished: .green
        case .failed, .cancelled: .red
        }
    }

    static func symbol(for state: DownloadActivityContent.Stage) -> String {
        switch state {
        case .downloading: "arrow.down"
        case .waitingForNetwork: "wifi.exclamationmark"
        case .paused: "pause.fill"
        case .verifying: "checkmark.shield"
        case .finished: "checkmark"
        case .failed: "exclamationmark"
        case .cancelled: "xmark"
        }
    }
}

struct StopDownloadButton: View {
    let fileKey: String

    var body: some View {
        Button(intent: StopDownloadIntent(fileKey: fileKey)) {
            Label(DownloadActivityText.stop, systemImage: "stop.fill")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .tint(.red)
        .accessibilityHint(Text(verbatim: DownloadActivityText.stopHint))
    }
}
