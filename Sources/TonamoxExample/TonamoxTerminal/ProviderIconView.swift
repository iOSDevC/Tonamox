import SwiftUI

/// A provider's logo from `ProviderIcons.xcassets`, or the generic symbol when it has none. Decorative: the provider's
/// name next to it is the label.
struct ProviderIconView: View {
    let iconName: String?
    let fallbackSymbol: String

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 24

    var body: some View {
        Group {
            if let iconName {
                // Each catalog entry sets its own rendering: template icons take the primary colour, the others
                // keep theirs; the clip rounds the logos that bring a square tile.
                Image(iconName)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.primary)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous))
            } else {
                Image(systemName: fallbackSymbol)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
