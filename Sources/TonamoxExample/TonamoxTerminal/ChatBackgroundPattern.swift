import SwiftUI

/// The app icon as a faint, fixed tile pattern behind the chat. Decorative: hidden from VoiceOver and kept faint
/// enough that bubbles and text keep their contrast.
struct ChatBackgroundPattern: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static let tile: CGFloat = 36
    static let spacing: CGFloat = 44

    var body: some View {
        Canvas { context, size in
            guard let symbol = context.resolveSymbol(id: 0) else { return }
            let step = Self.tile + Self.spacing
            var row = 0
            var y: CGFloat = Self.spacing / 2
            while y < size.height + step {
                // Alternate rows are offset by half a step, like a brick pattern.
                var x: CGFloat = (row.isMultiple(of: 2) ? 0 : step / 2) + Self.spacing / 2
                while x < size.width + step {
                    context.draw(symbol, at: CGPoint(x: x, y: y))
                    x += step
                }
                y += step
                row += 1
            }
        } symbols: {
            Image("ChatPattern")
                .resizable()
                .scaledToFit()
                .frame(width: Self.tile, height: Self.tile)
                .tag(0)
        }
        // White on dark, dark on light: the same faint tone either way.
        .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
        .opacity(reduceTransparency ? 0 : (colorScheme == .dark ? 0.05 : 0.035))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
