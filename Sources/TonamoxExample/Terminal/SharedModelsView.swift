import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// Read-only view of what the App Group shares with this app: the storage scope, the models on disk and whether
/// a Hugging Face token is stored. No downloads and no model loads.
struct SharedModelsView: View {
    @State private var ggufFiles: [DownloadedGGUF] = []
    @State private var mlxSnapshots: [DownloadedSnapshot] = []
    @State private var hasToken = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Almacenamiento") {
                    LabeledContent("Ámbito", value: scopeText)
                    LabeledContent("Carpeta de modelos") {
                        Text(ModelStorage.rootDirectory.path(percentEncoded: false))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    LabeledContent("Token de Hugging Face", value: tokenText)
                }

                Section("Modelos GGUF") {
                    if ggufFiles.isEmpty {
                        Text("Ninguno").foregroundStyle(.secondary)
                    }
                    ForEach(ggufFiles) { file in
                        LabeledContent {
                            Text(file.sizeText)
                        } label: {
                            Text(file.displayName)
                            if let missing = file.firstMissingPart {
                                Text("Incompleto: falta la parte \(missing.index) de \(missing.total).")
                            }
                        }
                    }
                }

                Section("Instantáneas MLX") {
                    if mlxSnapshots.isEmpty {
                        Text("Ninguno").foregroundStyle(.secondary)
                    }
                    ForEach(mlxSnapshots) { snapshot in
                        LabeledContent(snapshot.repoID, value: Self.completenessText(snapshot))
                    }
                }
            }
            .navigationTitle("Modelos compartidos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                        .accessibilityIdentifier("sharedModels.done")
                }
            }
            .refreshable { rescan() }
        }
        .onAppear(perform: rescan)
        .onSharedStorageChange([.models]) { rescan() }
    }

    private var scopeText: String {
        switch TonamoxSharedStorage.scope {
        case .standard:
            AppLanguage.current.pick(es: "Solo esta app", en: "This app only", ko: "이 앱만", zh: "仅此App")
        case .appGroup(let identifier, _): "App Group \(identifier)"
        case .userWide(let identifier):
            AppLanguage.current.pick(es: "Todo el usuario (\(identifier))", en: "Entire user account (\(identifier))",
                                     ko: "사용자 계정 전체(\(identifier))", zh: "整个用户账户（\(identifier)）")
        }
    }

    private var tokenText: String {
        hasToken
            ? AppLanguage.current.pick(es: "Guardado", en: "Saved", ko: "저장됨", zh: "已保存")
            : AppLanguage.current.pick(es: "No guardado", en: "Not saved", ko: "저장되지 않음", zh: "未保存")
    }

    private static func completenessText(_ snapshot: DownloadedSnapshot) -> String {
        snapshot.isComplete
            ? AppLanguage.current.pick(es: "Completa", en: "Complete", ko: "완전함", zh: "完整")
            : AppLanguage.current.pick(es: "Parcial", en: "Partial", ko: "불완전함", zh: "不完整")
    }

    private func rescan() {
        ggufFiles = DownloadedModels.scan()
        mlxSnapshots = DownloadedModels.scanSnapshots()
        hasToken = KeychainDownloadAuth.hasHuggingFaceToken
    }
}
