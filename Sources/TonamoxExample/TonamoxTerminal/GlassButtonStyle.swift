import SwiftUI

/// Liquid Glass on iOS 26 and later; a plain bordered button before. The app's one primary-button look.
struct GlassButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

extension View {
    /// The compact label of «Ver y descargar»: semibold subheadline, 36 pt tall.
    func glassButtonLabel() -> some View {
        font(.subheadline.weight(.semibold))
            .padding(.horizontal, 6)
            .frame(minHeight: 36)
    }
}

/// A filter chip: prominent glass when selected, plain glass otherwise (bordered before iOS 26).
struct SelectableGlassButtonStyle: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if isSelected {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if isSelected {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}
