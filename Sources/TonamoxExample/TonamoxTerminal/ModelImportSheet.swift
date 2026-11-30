import SwiftUI
import TerminalBridgeKit
import TonamoxCore
import UniformTypeIdentifiers

extension UTType {
    /// GGUF has no system type; one made from the extension matches the files Files lists with it.
    static let gguf = UTType(filenameExtension: "gguf", conformingTo: .data) ?? .data
}

/// «Importar modelo local»: a name, an optional description and one `.gguf` from Files, checked by its header, then
/// copied into the shared models folder. No mmproj field: GGUF vision is not wired, images would be dropped.
struct ModelImportSheet: View {
    let installedTitles: [String]
    let installedFileNames: [String]
    let onImported: (String) -> Void
    @StateObject private var importer = ModelImporter()
    @State private var showsPicker = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(ModelImportText.namePlaceholder, text: $importer.name)
                        .textInputAutocapitalization(.sentences)
                        .accessibilityLabel(Text(verbatim: ModelImportText.nameSection))
                        .accessibilityIdentifier("model.import.name")
                } header: {
                    Text(verbatim: ModelImportText.nameSection)
                }
                Section {
                    TextField(ModelImportText.descriptionPlaceholder, text: $importer.summary, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityLabel(Text(verbatim: ModelImportText.descriptionSection))
                        .accessibilityIdentifier("model.import.description")
                } header: {
                    Text(verbatim: ModelImportText.descriptionSection)
                }
                fileSection
                if case .success(let candidate)? = importer.picked?.check {
                    verdictSection(candidate)
                }
                if case .copying(let copied, let total) = importer.phase {
                    copySection(copied: copied, total: total)
                }
                Section {
                    if let problem = importer.problem {
                        Label(problem.message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("model.import.problem")
                    } else if importer.wasCancelled {
                        Text(verbatim: ModelImportText.cancelled)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(verbatim: ModelImportText.footer)
                }
            }
            .navigationTitle(ModelImportText.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ModelImportText.cancel) {
                        importer.cancel()
                        // The copy finished but its name was not saved: the list must still pick the file up.
                        if case .finished(let name) = importer.phase { onImported(name) }
                        dismiss()
                    }
                    .accessibilityIdentifier("model.import.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ModelImportText.importAction) {
                        importer.start(installedTitles: installedTitles, installedFileNames: installedFileNames) { name in
                            onImported(name)
                            dismiss()
                        }
                    }
                    .disabled(!importer.canImport)
                    .accessibilityIdentifier("model.import.confirm")
                }
            }
            .fileImporter(isPresented: $showsPicker, allowedContentTypes: [.gguf], allowsMultipleSelection: false) {
                importer.pick($0)
            }
            // A swipe would leave the copy running with no way to cancel it.
            .interactiveDismissDisabled(importer.isCopying)
            .onChange(of: importer.problem) { _, found in
                if let found { AccessibilityNotification.Announcement(found.message).post() }
            }
        }
    }

    private var fileSection: some View {
        Section {
            if let picked = importer.picked {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: picked.fileName)
                        .font(.body.monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: picked.weights.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    switch picked.check {
                    case nil:
                        ProgressView(ModelImportText.checking)
                    case .failure(let problem)?:
                        Label(problem.message, systemImage: "xmark.octagon")
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    case .success?:
                        EmptyView()
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("model.import.file")
            }
            Button {
                showsPicker = true
            } label: {
                Label(importer.picked == nil ? ModelImportText.chooseFile : ModelImportText.changeFile,
                      systemImage: "doc.badge.plus")
            }
            .disabled(importer.isCopying)
            .accessibilityHint(Text(verbatim: ModelImportText.chooseFileHint))
            .accessibilityIdentifier("model.import.choose")
        } header: {
            Text(verbatim: ModelImportText.fileSection)
        }
    }

    private func verdictSection(_ candidate: GGUFImportCandidate) -> some View {
        Section {
            if let fit = importer.fit() {
                Label {
                    Text(verbatim: fit.title)
                } icon: {
                    Image(systemName: fit.symbol)
                        .foregroundStyle(.tint)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: fit.title))
                .accessibilityIdentifier("model.import.fit")
            }
            Text(verbatim: ModelImportText.architectureLine(candidate.architecture, known: candidate.isKnownArchitecture,
                                                            build: GGUFImportCandidate.llamaCppBuild))
                .font(.subheadline)
                .foregroundStyle(candidate.isKnownArchitecture ? Color.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("model.import.architecture")
        } header: {
            Text(verbatim: ModelImportText.verdictSection)
        }
    }

    private func copySection(copied: Int64, total: Int64) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(ModelImportText.percent(copied: copied, total: total)), total: 100) {
                    Text(verbatim: ModelImportText.copying)
                } currentValueLabel: {
                    Text(verbatim: ModelImportText.progress(copied: copied, total: total))
                }
                .accessibilityIdentifier("model.import.progress")
                Button(ModelImportText.cancelCopy, role: .destructive) {
                    importer.cancel()
                }
                .accessibilityIdentifier("model.import.cancel")
            }
        }
    }
}
