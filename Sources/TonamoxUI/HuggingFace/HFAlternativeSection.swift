import SwiftUI
import TonamoxCore

/// Under the verdict of a repo that does not fit: a catalogue model that does, on the device the search is set to.
struct HFAlternativeSection: View {
    let alternative: FittingAlternative
    var caution: String?
    let onOpen: () -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: "checkmark.circle")
                    .font(.headline)
                Text(verbatim: alternative.entry.displayName)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Download of about \(size)", bundle: .module)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let caution {
                    HFRepoCautionLabel(text: caution)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            Button(action: onOpen) {
                Label(String(localized: "View \(alternative.entry.displayName)", bundle: .module),
                      systemImage: "arrow.right.circle")
            }
        }
    }

    private var title: String {
        alternative.isSimilar ? String(localized: "This one fits and is similar", bundle: .module)
            : String(localized: "This one fits", bundle: .module)
    }

    /// The catalogue's figure is an estimate in MiB.
    private var size: String {
        CheckerNumbers.gigabytes(Int64(alternative.entry.approximateSizeMB) * 1_048_576)
    }
}

/// Returns from a suggested repo to the one that did not fit.
struct HFBackLink: View {
    let name: String
    let onBack: () -> Void

    var body: some View {
        Button(action: onBack) {
            Label(String(localized: "Back to \(name)", bundle: .module), systemImage: "arrow.uturn.backward")
        }
    }
}
