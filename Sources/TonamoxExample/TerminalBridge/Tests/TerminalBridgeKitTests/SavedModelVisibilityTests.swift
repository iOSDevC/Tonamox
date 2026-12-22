import Testing
@testable import TerminalBridgeKit

@Suite struct SavedModelVisibilityTests {
    private let saved = ["gguf:new.gguf:10", "mlx:gone", "apple:26", "gguf:old.gguf:20", "mlx:kept"]
    private let installed: Set<String> = ["gguf:new.gguf:10", "mlx:kept"]

    @Test func hidesModelsNoLongerInstalledByDefault() {
        let visibility = SavedModelVisibility(saved: saved, installed: installed, showsDeleted: false)
        #expect(visibility.visible == ["gguf:new.gguf:10", "apple:26", "mlx:kept"])
        #expect(visibility.deleted == ["mlx:gone", "gguf:old.gguf:20"])
        #expect(visibility.hiddenCount == 2)
    }

    @Test func toggleShowsDeletedModelsInSavedOrder() {
        let visibility = SavedModelVisibility(saved: saved, installed: installed, showsDeleted: true)
        #expect(visibility.visible == saved)
        #expect(visibility.isDeleted("mlx:gone") && !visibility.isDeleted("mlx:kept"))
        #expect(visibility.hiddenCount == 0)
    }

    @Test func unknownCatalogueHidesNothing() {
        let visibility = SavedModelVisibility(saved: saved, installed: nil, showsDeleted: false)
        #expect(visibility.visible == saved)
        #expect(visibility.deleted.isEmpty && visibility.hiddenCount == 0)
    }

    @Test func emptyCatalogueHidesEveryOnDiskModel() {
        let visibility = SavedModelVisibility(saved: saved, installed: [], showsDeleted: false)
        #expect(visibility.visible == ["apple:26"])
        #expect(visibility.hiddenCount == 4)
    }

    @Test func onlyOnDiskKeysCanCountAsDeleted() {
        #expect(SavedModelVisibility.canBeDeleted("mlx:org/repo"))
        #expect(SavedModelVisibility.canBeDeleted("gguf:a.gguf:1"))
        #expect(!SavedModelVisibility.canBeDeleted("apple:26"))
        #expect(!SavedModelVisibility.canBeDeleted("smoke:qwen"))
    }

    @Test func captionsAgreeInNumber() {
        #expect(CapabilityText.deletedModelsCaption(1, shown: false) == "1 modelo eliminado oculto.")
        #expect(CapabilityText.deletedModelsCaption(3, shown: false) == "3 modelos eliminados ocultos.")
        #expect(CapabilityText.deletedModelsCaption(1, shown: true) == "Se muestra 1 modelo eliminado.")
        #expect(CapabilityText.deletedModelsCaption(2, shown: true) == "Se muestran 2 modelos eliminados.")
        #expect(CapabilityText.clearIncludesHidden(1) == "«Borrar resultados» borra también los resultados del modelo oculto.")
        #expect(CapabilityText.clearIncludesHidden(4) == "«Borrar resultados» borra también los resultados de los 4 modelos ocultos.")
    }
}
