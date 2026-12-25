import Foundation

/// Where the engines of this app write before the history copies an image. What is not saved stays here, the start
/// picture included, and goes away at the latest the next time the app opens.
nonisolated enum ImageRunFiles {
    /// Named by the app: outside a sandbox every program of the person shares the temporary folder.
    private static let allLaunches = FileManager.default.temporaryDirectory
        .appending(path: "\(Bundle.main.bundleIdentifier ?? "Tonamox").image-runs", directoryHint: .isDirectory)
    private static let thisLaunch = allLaunches.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    /// One folder per run, not created yet: ``ImageHistoryModel`` removes a run by its folder.
    static func newFolder() -> URL {
        thisLaunch.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    /// The copies of one image with its text drawn, for the screen and the share sheet.
    static func captionedCopies(of id: UUID) -> URL {
        thisLaunch.appending(path: "captioned-\(id.uuidString)", directoryHint: .isDirectory)
    }

    /// Leaves the folder of this launch alone, so it can overlap with the first run.
    @concurrent static func removeEarlierLaunches() async {
        let folders = (try? FileManager.default.contentsOfDirectory(at: allLaunches, includingPropertiesForKeys: nil))
            ?? []
        for folder in folders where folder.lastPathComponent != thisLaunch.lastPathComponent {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    static func removeThisLaunch() {
        try? FileManager.default.removeItem(at: thisLaunch)
    }
}
