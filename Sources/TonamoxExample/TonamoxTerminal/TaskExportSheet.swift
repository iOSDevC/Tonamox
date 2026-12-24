import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// Exports a task's steps. Nothing is written before the tap, and closing the share sheet removes the files.
struct TaskExportSheet: View {
    let trace: RunTrace
    @Environment(\.dismiss) private var dismiss
    @State private var shared: SharedExport?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        export()
                    } label: {
                        Label(TaskModeText.exportTitle, systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("taskExport.export")
                } header: {
                    Text(verbatim: TaskModeText.exportNote)
                        .font(.callout)
                        .textCase(nil)
                        .foregroundStyle(Color.primary)
                        .padding(.bottom, 8)
                        .accessibilityRemoveTraits(.isHeader)
                        .accessibilityIdentifier("taskExport.note")
                } footer: {
                    if let failure {
                        Text(verbatim: failure)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(TaskChatText.stepsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ChatComposerText.done) { dismiss() }
                        .accessibilityIdentifier("taskExport.done")
                }
            }
        }
        .exportShareSheet($shared)
        .onAppear(perform: ExportDirectory.clear)
        .onDisappear(perform: ExportDirectory.clear)
    }

    private func export() {
        do {
            shared = SharedExport(fileURL: try Self.write(trace))
            failure = nil
        } catch {
            failure = TerminalChatViewModel.describe(error)
        }
    }

    private static func write(_ trace: RunTrace) throws -> URL {
        let folder = try ExportDirectory.newFileURL(named: "tonamox-tarea-" + ExportText.timestamp(.now))
        do {
            let files = try RunTraceExporter().export(trace, to: folder)
            for file in [files.stepsFile, files.reviewFile] {
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                      ofItemAtPath: file.path)
            }
        } catch {
            ExportDirectory.remove(folder)
            throw error
        }
        return folder
    }
}
