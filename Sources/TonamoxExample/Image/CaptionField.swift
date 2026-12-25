import SwiftUI
import TonamoxImageGen

/// The one line the app draws over a picture, with a warning when a picture of that size, in pixels, can't hold it all.
struct CaptionField: View {
    @Binding var text: String
    let width: Int
    let height: Int
    private static let title = "Text on the picture"

    var body: some View {
        TextField(Self.title, text: $text, prompt: Text("Optional, one short line"))
            .labelsHidden()
            .submitLabel(.done)
            .accessibilityLabel(Self.title)
        if PictureCaption(text)?.isTruncated(width: width, height: height) == true {
            Label("Too long for one small line: the picture shows “…” in place of the end. Shorten it to show it all.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
        }
    }
}
