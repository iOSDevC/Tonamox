import SwiftUI

// MARK: - Failure

struct FailureNotice {
    let message: String
    let recovery: String?

    init(message: String, recovery: String?) {
        self.message = message
        self.recovery = recovery
    }

    init(_ error: any Error) {
        let localized = error as? any LocalizedError
        self.init(message: localized?.errorDescription ?? error.localizedDescription,
                  recovery: localized?.recoverySuggestion)
    }
}

/// The last error, with its recovery suggestion.
struct FailureSection: View {
    let problem: FailureNotice?

    var body: some View {
        if let problem {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(problem.message).textSelection(.enabled)
                        if let recovery = problem.recovery {
                            Text(recovery).font(.caption)
                        }
                    }
                } icon: {
                    Image(systemName: "xmark.octagon")
                }
                .foregroundStyle(.red)
            }
        }
    }
}

// MARK: - Notice

/// Something that happened while the person was elsewhere on the screen or outside the app.
struct StudioNotice: Identifiable {
    let id = UUID()
    let title: String
    let details: [String]
    let systemImage: String
    /// The run to offer again.
    var interruptedRun: ImageRun?

    static func restored(_ details: [String]) -> StudioNotice {
        StudioNotice(title: "Settings restored", details: details, systemImage: "slider.horizontal.3")
    }

    /// The line for settings that bring a seed along.
    static func fixedSeed(_ seed: UInt64?) -> [String] {
        seed.map { ["The seed is fixed at \($0), so the same settings make the same image again. Clear it for a "
                    + "different one."] } ?? []
    }

    /// The line for a form that has no field for the text on the picture.
    static func captionNotKept(_ caption: String?) -> [String] {
        caption == nil ? [] : ["The text on the picture is not kept here. Add it to the new image once it is finished."]
    }

    /// "Generate again" could not start.
    static func notStarted(_ details: [String]) -> StudioNotice {
        StudioNotice(title: "Settings restored, but nothing was generated", details: details,
                     systemImage: "exclamationmark.triangle")
    }

    static func interrupted(_ run: ImageRun) -> StudioNotice {
        StudioNotice(title: "The image was not finished",
                     details: ["Generating stops when you leave the app or the screen locks. Generate again starts "
                                + "over with the same settings and seed."],
                     systemImage: "pause.circle", interruptedRun: run)
    }
}

struct NoticeSection: View {
    let message: StudioNotice
    var generateAgain: (() -> Void)?
    let dismiss: () -> Void

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.title)
                    ForEach(message.details, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
            } icon: {
                Image(systemName: message.systemImage)
            }
            .id(message.id)
            .accessibilityElement(children: .combine)
            if let generateAgain {
                Button(action: generateAgain) { Label("Generate again", systemImage: "arrow.clockwise") }
            }
            Button("Dismiss", action: dismiss)
        }
    }
}

extension View {
    /// Scrolls to a new notice and has VoiceOver read it, once: it can appear while the person looks at the history
    /// below or at another segment.
    func revealsNotice(_ notice: StudioNotice?, with proxy: ScrollViewProxy) -> some View {
        modifier(NoticeReveal(message: notice, proxy: proxy))
    }
}

private struct NoticeReveal: ViewModifier {
    let message: StudioNotice?
    let proxy: ScrollViewProxy
    @Environment(ImageBrowsing.self) private var browsing

    func body(content: Content) -> some View {
        content.onChange(of: message?.id, initial: true) {
            guard let message, browsing.revealedNotices.insert(message.id).inserted else { return }
            withAnimation { proxy.scrollTo(message.id, anchor: .top) }
            AccessibilityNotification.Announcement(([message.title] + message.details).joined(separator: " ")).post()
        }
    }
}
