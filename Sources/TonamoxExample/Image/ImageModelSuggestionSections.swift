import SwiftUI
import TonamoxCore
import TonamoxImageGen

/// What the finder shows above the results before a search: models to inspect, and models no engine here can run.
struct ImageModelSuggestionSections: View {
    @Bindable var browser: ImageModelFinderVM

    var body: some View {
        Section {
            ForEach(ImageModelSuggestion.runnable) { suggestion in
                if let repoID = suggestion.inspectableRepoID {
                    NavigationLink(value: repoID) {
                        SuggestedModelRow(suggestion: suggestion, report: browser.reports[repoID],
                                          failure: browser.failures[repoID])
                    }
                }
            }
        } header: {
            Text("Suggested")
        } footer: {
            Text("Chosen on \(ImageModelSuggestion.checkedOn) from their file listings and model cards; Tonamox has "
                 + "not run them. Open one to check it on this device. None of them can write "
                 + "readable text in a picture.")
        }
        Section {
            DisclosureGroup(isExpanded: $browser.showsUnsupported) {
                ForEach(ImageModelSuggestion.awaitingEngine) { suggestion in
                    UnsupportedModelRow(suggestion: suggestion, budgetGB: browser.target.budgetGB)
                }
            } label: {
                Text("Can't run here yet (\(ImageModelSuggestion.awaitingEngine.count))")
            }
        } footer: {
            Text("Newer image models. By their cards, ERNIE writes readable text and FLUX.2 klein edits pictures. "
                 + "Stable Diffusion (Core ML), the engine this list is for, can't run them, so they can't be "
                 + "downloaded or used from here.")
        }
    }
}

private struct SuggestedModelRow: View {
    let suggestion: ImageModelSuggestion
    let report: CoreMLDiffusionRepoReport?
    let failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(suggestion.displayName).font(.callout.weight(.medium))
            Text(suggestion.purpose).font(.caption)
            Text(suggestion.id).font(.caption2).foregroundStyle(.secondary)
            Text(facts).font(.caption).foregroundStyle(.secondary)
            Text(suggestion.licenseSummary).font(.caption).foregroundStyle(.secondary)
            ImageModelVerdictLabel(report: report, failure: failure) {
                Label("Not checked on this device yet", systemImage: "clock")
            }
            .font(.caption)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Checks this model on this device")
    }

    private var facts: String {
        guard case .coreML(let bytes, let acceptsPicture) = suggestion.availability else { return "" }
        let source = acceptsPicture ? "from text or a picture" : "from text only"
        return "\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) download · \(source)"
    }
}

private struct UnsupportedModelRow: View {
    let suggestion: ImageModelSuggestion
    let budgetGB: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(suggestion.displayName).font(.callout.weight(.medium))
                Label("Can't run here yet", systemImage: "nosign").font(.caption)
                if case .missing(let reason, let bytes, _) = suggestion.availability {
                    Text(reason).font(.caption)
                    if let problem = suggestion.memoryProblem(budgetGB: budgetGB) {
                        Text(problem).font(.caption)
                    }
                    Text(suggestion.purpose).font(.caption)
                    Text("\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) of files")
                        .font(.caption)
                    Text(suggestion.licenseSummary).font(.caption)
                }
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            // Borderless keeps the rest of the row from opening the link.
            Link("Model card", destination: suggestion.cardURL)
                .font(.caption)
                .buttonStyle(.borderless)
                .accessibilityLabel("Model card of \(suggestion.displayName)")
                .accessibilityHint("Opens huggingface.co in the browser")
        }
    }
}
