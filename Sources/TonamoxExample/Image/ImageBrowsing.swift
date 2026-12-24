import Foundation

/// What one window shows of the shared history. Kept above the segments and apart from ImageGenState, which every
/// window of the app shares.
@Observable
final class ImageBrowsing {
    /// Shown in the detail sheet.
    var selected: ImageItem?
    var showsAll = false
    /// Notices already scrolled to and read out: a segment is rebuilt each time it is shown.
    @ObservationIgnored var revealedNotices: Set<StudioNotice.ID> = []

    func close() {
        selected = nil
        showsAll = false
    }
}
