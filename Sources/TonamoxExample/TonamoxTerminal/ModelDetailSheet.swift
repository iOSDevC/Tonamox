import SwiftUI
import TerminalBridgeKit

/// A card's details: what it is and its limits here, format, version and size, where it comes from, Tonamox's memory
/// verdict for this iPhone, the licence and the capabilities. Read-only; «Abrir en Hugging Face» leaves the app.
struct ModelDetailSheet: View {
    let content: ModelCardContent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: content.name)
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: content.originLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Label(content.limits.line, systemImage: "iphone")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(Text(verbatim: content.limits.spokenLine))
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                Section {
                    row(ModelBrowserText.formatRow, ModelCardText.runtimeLine(content.weights.format))
                    row(ModelBrowserText.versionRow, ModelCardText.precisionLine(content.weights))
                    row(ModelBrowserText.sizeRow, content.weights.sizeText ?? ModelBrowserText.unknownSize)
                } footer: {
                    Text(verbatim: ModelBrowserText.quantizationNote)
                }
                Section {
                    if let fit = content.fit {
                        LabeledContent {
                            HStack(spacing: 6) {
                                Image(systemName: fit.symbol)
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                                Text(verbatim: fit.title)
                                    .multilineTextAlignment(.trailing)
                            }
                        } label: {
                            Text(verbatim: ModelBrowserText.fitRow)
                        }
                        .accessibilityIdentifier("model.details.fit")
                    }
                    row(ModelBrowserText.licenseRow, content.license ?? ModelBrowserText.unknownLicense)
                    if content.safetyFiltersRemoved {
                        SafetyFiltersMark()
                    }
                    if let summary = content.summary {
                        Text(verbatim: summary.text)
                            .accessibilityLabel(Text(verbatim: summary.accessibilityText))
                    }
                }
                Section {
                    if content.tags.isEmpty {
                        Text(verbatim: ModelBrowserText.noCapabilities)
                            .foregroundStyle(.secondary)
                    } else {
                        TagFlowLayout(spacing: 6) {
                            ForEach(content.tags, id: \.self) { tag in
                                ModelTagLabel(tag: tag)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text(verbatim: ModelBrowserText.capabilitiesSection)
                } footer: {
                    Text(verbatim: ModelBrowserText.capabilitiesFooter)
                }
                sourceSection
            }
            .navigationTitle(ModelBrowserText.detailsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: ModelBrowserText.done) }
                        .accessibilityIdentifier("model.details.done")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var sourceSection: some View {
        Section {
            if let repoID = content.repoID {
                row(ModelBrowserText.repoRow, repoID)
                if let url = ModelCardText.huggingFaceURL(repoID: repoID) {
                    Link(destination: url) {
                        Label(ModelBrowserText.openOnHuggingFace, systemImage: "safari")
                    }
                    .accessibilityIdentifier("model.details.openOnHuggingFace")
                }
            }
            LabeledContent {
                Text(verbatim: content.fileID)
                    .textSelection(.enabled)
            } label: {
                Text(verbatim: ModelBrowserText.fileRow)
            }
            .accessibilityIdentifier("model.details.fileID")
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
        } label: {
            Text(verbatim: title)
        }
    }
}
