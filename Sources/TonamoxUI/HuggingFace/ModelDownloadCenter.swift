import Foundation
import Observation
import TonamoxCore
#if canImport(UIKit)
import UIKit
#endif

/// Where one model's download stands in this run of the app.
enum DownloadPhase: Equatable {
    case idle
    case downloading(done: Int64, total: Int64)
    case failed(String)
    case finished(URL)
}

/// Thrown when a delete targets a file that is still being written.
struct DownloadInProgressError: LocalizedError {
    let name: String
    var errorDescription: String? {
        String(localized: "\(name) is downloading. Cancel the download before deleting it.", bundle: .module)
    }
}

/// Why ``ModelDownloadCenter/deleteInstalled(_:filesInUse:extraFolders:)`` or ``ModelDownloadCenter/cancel(_:)``
/// left a model's files in place.
public enum ModelDeleteRefusal: LocalizedError, Equatable {
    /// Loaded or served in this app.
    case inUse(name: String)
    /// A download writes it, in this app or another app of the group (``ModelFilesInUseError``).
    case downloading(name: String)
    /// Not a GGUF file in a folder Tonamox downloads or copies models into.
    case outsideModelFolders(name: String)
    case notOnDisk(name: String)

    public var errorDescription: String? {
        switch self {
        case .inUse(let name):
            String(localized: "\(name) is in use. Stop the chat or the server that uses it, then delete it.",
                   bundle: .module)
        case .downloading(let name):
            String(localized: "\(name) is being downloaded, here or in another Tonamox app. Delete it when the download ends.",
                   bundle: .module)
        case .outsideModelFolders(let name):
            String(localized: "\(name) is not in Tonamox's models folder, so it is not deleted.", bundle: .module)
        case .notOnDisk(let name):
            String(localized: "\(name) is no longer on this device.", bundle: .module)
        }
    }
}

/// The center's download as a Live Activity or another system surface shows it.
public struct ModelDownloadActivity: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        case downloading
        case waitingForNetwork
        case paused
        case verifying
        case finished
        case failed(String)
        case cancelled
    }

    /// ``DownloadRecords/key(for:)`` of the file.
    public let fileKey: String
    public let modelName: String
    /// «GGUF» or «MLX».
    public let format: String
    public let done: Int64
    /// 0 until the server reported the size.
    public let total: Int64
    public let state: Stage
}

/// Owns the single running download from the Hugging Face browser, records it, registers it when it finishes and
/// tells the pickers when files appear or disappear.
///
/// One download at a time keeps memory, disk checks and GGUF single-flight simple; a second start is refused while
/// one runs. Observe ``revision`` to refresh anything that lists models or scans the disk.
///
/// Pause stops the transfer and keeps its `.partial` file, which survives a relaunch: ``status(of:)`` then reports
/// it paused, and ``resume(_:)`` continues with HTTP range requests. The background window ending, or iOS
/// suspending the app, leaves the download paused the same way; one the background window paused continues on its
/// own when the app is active again, if nothing else downloads by then. The total size of a paused download is
/// saved, so a relaunch still shows its fraction.
///
/// When the app called ``ModelDownloads/enableBackgroundTransfers(sessionIdentifier:)``, a download runs as a
/// background `URLSession` transfer instead: it keeps going while the app is suspended, a pause keeps the system's
/// resume data, and a transfer an earlier launch left running is adopted when its first update arrives. An MLX
/// snapshot is one group of tasks, one per file, that pauses, resumes, cancels and reports progress as one download
/// under its model's file key.
@MainActor
@Observable
public final class ModelDownloadCenter {
    public static let shared = ModelDownloadCenter()

    /// Bumped whenever models are downloaded, deleted or registered, here or through ``OnDemandDownloads``.
    public var revision: Int { changes + OnDemandDownloads.shared.revision }
    private var changes = 0
    /// Keeps the screen on while a download runs (iOS). Takes effect at once, also mid-download.
    public var keepsScreenAwake = false {
        didSet { ScreenAwakeCoordinator.shared.setHeld(keepsScreenAwake && isBusy, for: .download) }
    }
    /// Whether a download runs.
    public var isBusy: Bool { job != nil || backgroundRuns }
    /// Whether a background download may use mobile data; it waits for Wi-Fi otherwise. Read when a download starts or
    /// resumes. Low Data Mode always waits.
    public var allowsCellularDownloads = false
    /// The latest state of this center's download, for a Live Activity.
    public private(set) var activity: ModelDownloadActivity?
    /// Called on every change of ``activity``, progress included; throttle before passing it to the system.
    @ObservationIgnored public var activityChanged: (@MainActor (ModelDownloadActivity) -> Void)?
    /// File keys of the background downloads that exist, running or paused; an MLX snapshot counts once.
    public var backgroundFileKeys: Set<String> {
        _ = changes
        return ModelDownloads.background?.downloadKeys ?? []
    }
    /// The running download is a background `URLSession` transfer.
    private var backgroundRuns = false

    private(set) var phases: [String: DownloadPhase] = [:]
    private(set) var activeModelID: String?
    private var activeKey: String?
    /// The file key whose partial a ``cancel(_:)`` throws away once the running transfer stops.
    private var discardKey: String?
    /// Per file key, why the last attempt failed or a cancel could not throw the partial away; keyed by file so
    /// every id of it shows the same failure.
    private var failures: [String: String] = [:]
    /// The user paused or cancelled the running transfer; a background expiry while it winds down is not remembered.
    private var stopRequested = false
    /// Total bytes per file key of downloads that were started, so a paused one keeps its fraction across launches.
    private var savedTotals: [String: Int64] = ModelDownloadCenter.loadSavedTotals()
    private static let savedTotalsKey = "dev.tonamox.downloadCenter.totals"
    /// The parts of a split that were there before its download started: a cancel leaves them.
    private let keptParts = KeptPartsLedger()
    /// File keys that a catalog row (``ModelSection``) is downloading.
    private var claimedKeys: Set<String> = []
    private var job: Task<Void, Never>?
    /// The running download and whether it records its model, so a background-expiry pause can start it again.
    private var activeStart: (candidate: Model, records: Bool)?
    /// The download the background window stopped; cleared by any other start, pause or cancel.
    private var pausedByExpiry: (candidate: Model, records: Bool)?
    #if canImport(UIKit)
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    #endif

    private init() {
        // Registered once for the app's lifetime: the center is a singleton.
        _ = NotificationCenter.default.addObserver(forName: TonamoxSharedStorage.didChangeNotification, object: nil,
                                                   queue: .main) { [weak self] notification in
            guard TonamoxSharedStorage.change(of: notification) == .models else { return }
            MainActor.assumeIsolated { self?.reloadSharedState() }
        }
        #if canImport(UIKit)
        _ = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                                   queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeIfPausedByExpiry() }
        }
        #endif
        ModelDownloads.background?.setObserver { [weak self] update in
            Task { @MainActor in self?.apply(update) }
        }
    }

    /// Re-reads the download records after another app of the group, or this one, changed models: registers what
    /// appeared, unregisters what other apps deleted, and bumps ``revision``. Runs on its own for every
    /// ``TonamoxSharedStorage/didChangeNotification`` about models; call it also when the app becomes active,
    /// since a suspended app misses those signals.
    public func reloadSharedState() {
        let records = DownloadRecords.standard
        records.registerDownloaded()
        records.unregisterVanished()
        // A background transfer can finish before this center observes it.
        for model in records.models where model.ggufPartFilenames.count > 1 && model.isDownloaded {
            forgetTotal(DownloadRecords.key(for: model))
        }
        changes += 1
    }

    /// Whether another download writes `candidate`'s file: this center's, a catalog row's or a download placeholder's.
    func isWritingElsewhere(_ candidate: Model) -> Bool {
        let key = DownloadRecords.key(for: candidate)
        return claimedKeys.contains(key) || (activeKey == key && activeModelID != candidate.id)
            || OnDemandDownloads.shared.isDownloading(candidate)
    }

    /// Starts `candidate`'s download, or continues it from its `.partial` file. Does nothing while another download
    /// runs (``isBusy``) or another writer holds the file.
    ///
    /// - Parameter records: record `candidate` now and register it when the download finishes. Pass `true` only
    ///   for a sized model built from a search result or read from a record; a catalog model is already
    ///   registered, and an unsized one would pass the memory guard (size 0 always fits).
    public func start(_ candidate: Model, records: Bool) {
        let key = DownloadRecords.key(for: candidate)
        guard !isBusy, !claimedKeys.contains(key), !OnDemandDownloads.shared.isDownloading(candidate) else { return }
        let records = records && candidate.approximateSizeMB > 0
        if records { DownloadRecords.standard.remember(candidate) }
        let isResuming = savedTotals[key] != nil || ModelDownloads.background?.summary(key) != nil
            || ModelDownloads.resumableBytes(for: candidate, isStarted: false) > 0
        let kept = keptParts.downloadStarts(key, isResuming: isResuming,
                                            finished: ModelDownloads.finishedParts(of: candidate))
        if let engine = ModelDownloads.background {
            startInBackground(candidate, records: records, keptFiles: kept, engine: engine)
            return
        }
        pausedByExpiry = nil
        stopRequested = false
        failures[key] = nil
        activeStart = (candidate, records)
        activeModelID = candidate.id
        activeKey = key
        phases[candidate.id] = .downloading(done: ModelDownloads.bytesOnDisk(for: candidate), total: 0)
        beginBackgroundWindow()
        let throttle = ProgressThrottle()
        let id = candidate.id
        job = Task {
            let outcome: DownloadPhase
            do {
                let url = try await ModelDownloads.download(candidate) { done, total in
                    guard throttle.admits(done: done, total: total) else { return }
                    Task { @MainActor in self.report(id: id, done: done, total: total) }
                }
                if records { DownloadRecords.standard.registerIfDownloaded(candidate) }
                outcome = .finished(url)
            } catch is CancellationError {
                outcome = .idle
            } catch {
                // A cancel can also surface as URLError(.cancelled).
                outcome = Task.isCancelled ? .idle : .failed(DownloadMessages.text(for: error))
            }
            finish(id: id, outcome: outcome)
            if discardKey == key {
                discardKey = nil
                if case .finished = outcome {} else { discardPartial(of: candidate) }
            }
            resumeIfPausedByExpiry()
        }
    }

    // MARK: Background transfers

    private func startInBackground(_ candidate: Model, records: Bool, keptFiles: [String]?,
                                   engine: BackgroundModelDownloads) {
        let key = DownloadRecords.key(for: candidate)
        let id = candidate.id
        pausedByExpiry = nil
        stopRequested = false
        failures[key] = nil
        activeModelID = id
        activeKey = key
        backgroundRuns = true
        let existing = engine.summary(key)
        let done = existing?.doneBytes ?? ModelDownloads.bytesOnDisk(for: candidate)
        let total = existing?.totalBytes ?? savedTotals[key] ?? 0
        phases[id] = .downloading(done: done, total: total)
        publish(fileKey: key, name: candidate.displayName, format: Self.formatName(candidate.format), done: done,
                total: total, state: .downloading)
        let cellular = allowsCellularDownloads
        Task {
            do {
                switch try await engine.start(candidate, allowsCellular: cellular, keptFiles: keptFiles) {
                case .finished(let url):
                    if records { DownloadRecords.standard.registerIfDownloaded(candidate) }
                    finish(id: id, outcome: .finished(url))
                    publish(fileKey: key, name: candidate.displayName, format: Self.formatName(candidate.format),
                            done: total, total: total, state: .finished)
                case .started, .alreadyRunning:
                    break
                }
            } catch {
                let message = DownloadMessages.text(for: error)
                failures[key] = message
                if activeKey == key { finish(id: id, outcome: .failed(message)) }
                publish(fileKey: key, name: candidate.displayName, format: Self.formatName(candidate.format),
                        done: done, total: total, state: .failed(message))
            }
        }
    }

    /// Stops and throws away the download of `fileKey`, as the Live Activity's stop button does: a background
    /// transfer (every file of an MLX snapshot), or this center's foreground one in an app without background
    /// transfers. Its search record goes too, as with ``cancel(_:)``.
    public func cancelDownload(fileKey: String) {
        guard let engine = ModelDownloads.background, engine.summary(fileKey) != nil else {
            if activeKey == fileKey, job != nil, let candidate = activeStart?.candidate { try? cancel(candidate) }
            return
        }
        if activeKey == fileKey, let active = activeModelID { finish(id: active, outcome: .idle) }
        engine.cancel(fileKey)
        for record in DownloadRecords.standard.models where DownloadRecords.key(for: record) == fileKey {
            DownloadRecords.standard.remove(record)
        }
        forgetTotal(fileKey)
        changes += 1
    }

    /// Mirrors an engine update into the card state and the activity, adopting a transfer an earlier launch started.
    private func apply(_ update: BackgroundDownloadUpdate) {
        let key = update.fileKey
        let id = update.modelID
        let adoptable = !isBusy || activeKey == key
        func show(_ done: Int64, _ total: Int64, _ state: ModelDownloadActivity.Stage) {
            publish(fileKey: key, name: update.displayName, format: update.format, done: done, total: total,
                    state: state)
        }
        switch update.phase {
        case .transferring(let done, let total), .waitingForNetwork(let done, let total):
            // A late progress report must not undo a pause that was already applied.
            guard ModelDownloads.background?.summary(key)?.stage == .transferring, adoptable else { return }
            adopt(key: key, id: id)
            phases[activeModelID ?? id] = .downloading(done: done, total: total)
            remember(total: total, for: key)
            if case .waitingForNetwork = update.phase { show(done, total, .waitingForNetwork) } else {
                show(done, total, .downloading)
            }
        case .verifying(let total):
            guard adoptable else { return }
            adopt(key: key, id: id)
            phases[activeModelID ?? id] = .downloading(done: total, total: total)
            beginBackgroundWindow()
            show(total, total, .verifying)
        case .paused(let done, let total):
            remember(total: total, for: key)
            if activeKey == key, let active = activeModelID { finish(id: active, outcome: .idle) } else { changes += 1 }
            show(done, total, .paused)
        case .finished(let url):
            if activeKey == key, let active = activeModelID { finish(id: active, outcome: .finished(url)) }
            forgetTotal(key)
            reloadSharedState()
            let total = activity?.fileKey == key ? activity?.total ?? 0 : 0
            show(total, total, .finished)
        case .failed(let error):
            let message = DownloadMessages.text(for: error)
            failures[key] = message
            if activeKey == key, let active = activeModelID {
                finish(id: active, outcome: .failed(message))
            } else {
                changes += 1
            }
            show(activity?.done ?? 0, activity?.total ?? 0, .failed(message))
        case .cancelled:
            if activeKey == key, let active = activeModelID { finish(id: active, outcome: .idle) } else { changes += 1 }
            show(0, activity?.total ?? 0, .cancelled)
        }
    }

    private func adopt(key: String, id: String) {
        guard activeKey != key else { return }
        activeKey = key
        activeModelID = id
        backgroundRuns = true
        changes += 1
    }

    private func remember(total: Int64, for key: String) {
        guard total > 0, savedTotals[key] != total else { return }
        savedTotals[key] = total
        UserDefaults.standard.set(savedTotals, forKey: Self.savedTotalsKey)
    }

    /// Throws away what a cancelled download left; a failure shows on the model instead of keeping the file silently.
    private func discardPartial(of candidate: Model, isEngineCancelled: Bool = false) {
        do {
            try discard(candidate, isEngineCancelled: isEngineCancelled)
        } catch {
            let reason = error.localizedDescription
            failures[DownloadRecords.key(for: candidate)] =
                String(localized: "The download stopped, but its partial file could not be deleted: \(reason)",
                       bundle: .module)
            changes += 1
        }
    }

    /// Removes what a cancelled download wrote. For a split, the parts that were there before stay, and an engine that
    /// cancelled it already removed the rest, though a start winding down may still hold the locks.
    private func discard(_ candidate: Model, isEngineCancelled: Bool = false) throws {
        guard candidate.ggufPartFilenames.count > 1 else { return try delete(candidate) }
        let key = DownloadRecords.key(for: candidate)
        do {
            try ModelDownloads.discardTransfer(of: candidate, keeping: keptParts.parts(for: key))
        } catch is ModelFilesInUseError where isEngineCancelled {}
        DownloadRecords.standard.remove(candidate)
        phases[candidate.id] = nil
        failures[key] = nil
        forgetTotal(key)
        changes += 1
    }

    // MARK: Card controls

    /// Where `candidate`'s download stands: from this launch's transfer when one runs or failed, else from the disk.
    /// Reads the disk on each call (a few `stat`s).
    public func status(of candidate: Model) -> ModelDownloadStatus {
        _ = changes
        let key = DownloadRecords.key(for: candidate)
        var active: (done: Int64, total: Int64)?
        if activeKey == key, let id = activeModelID, case .downloading(let done, let total)? = phases[id] {
            active = (done, total)
        } else if isWritingElsewhere(candidate) {
            active = (ModelDownloads.bytesOnDisk(for: candidate), savedTotals[key] ?? 0)
        }
        let failure = failures[key]
        let isDownloaded = active == nil && candidate.isDownloaded
        let pausedTransfer = ModelDownloads.background?.summary(key).flatMap { $0.stage == .paused ? $0 : nil }
        let partial = active == nil && !isDownloaded
            ? ModelDownloads.resumableBytes(for: candidate, isStarted: savedTotals[key] != nil || pausedTransfer != nil)
            : 0
        return ModelDownloadStatus.resolve(active: active, failure: failure, isDownloaded: isDownloaded,
                                           partialBytes: partial,
                                           savedTotal: savedTotals[key] ?? pausedTransfer?.totalBytes,
                                           pausedTransferBytes: pausedTransfer?.doneBytes)
    }

    /// Whether this center's own transfer writes `candidate`'s file, whichever model id started it. Only then do
    /// ``pause()`` and ``cancel(_:)`` stop it; a catalog row's or a placeholder's download is not this center's.
    public func runsDownload(of candidate: Model) -> Bool {
        isBusy && activeKey == DownloadRecords.key(for: candidate)
    }

    /// Stops the running download and keeps its `.partial` file for ``resume(_:)``, in this launch or a later one.
    public func pause() {
        pausedByExpiry = nil
        if backgroundRuns, let key = activeKey, let engine = ModelDownloads.background {
            Task { await engine.pause(key) }
            return
        }
        if job != nil { stopRequested = true }
        job?.cancel()
    }

    /// Continues `candidate`'s paused or failed download from its `.partial` file. Records it again only when it
    /// came from a search result.
    public func resume(_ candidate: Model) {
        start(candidate, records: DownloadRecords.standard.contains(candidate))
    }

    /// Stops `candidate`'s download if it runs and removes its `.partial` file and its search record, so it starts
    /// from zero next time. For a split it removes every part this download wrote, finished or not. A finished file
    /// is never removed here; use ``deleteInstalled(_:filesInUse:extraFolders:)``. Throws
    /// ``ModelDeleteRefusal/downloading(name:)`` while another writer holds the file.
    public func cancel(_ candidate: Model) throws {
        let key = DownloadRecords.key(for: candidate)
        if let paused = pausedByExpiry, DownloadRecords.key(for: paused.candidate) == key { pausedByExpiry = nil }
        if let engine = ModelDownloads.background, engine.summary(key) != nil {
            // The engine's `.cancelled` arrives later; until then the running download would refuse the delete.
            if activeKey == key, let active = activeModelID { finish(id: active, outcome: .idle) }
            engine.cancel(key)
            if !candidate.isDownloaded { discardPartial(of: candidate, isEngineCancelled: true) }
            return
        }
        if activeKey == key, job != nil {
            discardKey = key
            stopRequested = true
            job?.cancel()
            return
        }
        guard !isWritingElsewhere(candidate) else { throw ModelDeleteRefusal.downloading(name: candidate.displayName) }
        guard !candidate.isDownloaded else { return }
        do {
            try discard(candidate)
        } catch is ModelFilesInUseError {
            throw ModelDeleteRefusal.downloading(name: candidate.displayName)
        }
    }

    /// Deletes an installed model's files and returns the bytes freed: a GGUF file (a downloaded, copied or dropped-in
    /// one, under ``DownloadedModels/modelsDirectories`` or directly in one of `extraFolders`), every part of a split
    /// that is on disk even when some are missing, or an MLX snapshot.
    /// Search records pointing at the file are forgotten.
    ///
    /// Refuses with ``ModelDeleteRefusal`` while the model is loaded here: a cached ``ModelManager`` instance or a
    /// load in flight, or one of `filesInUse`, the files the app's own chat or server hold outside ``ModelManager``.
    /// Also refuses while a download writes the file, in this app or another app of the group. A model another app
    /// keeps loaded is not seen: its mapping keeps the bytes until that app unloads it.
    @discardableResult
    public func deleteInstalled(_ model: Model, filesInUse: Set<URL> = [], extraFolders: [URL] = []) throws -> Int64 {
        let name = model.displayName
        guard activeModelID != model.id, !isWritingElsewhere(model), activeKey != DownloadRecords.key(for: model) else {
            throw ModelDeleteRefusal.downloading(name: name)
        }
        switch model.format {
        case .mlx:
            guard model.isDownloaded else { throw ModelDeleteRefusal.notOnDisk(name: name) }
            guard !isLoaded(sharingFileWith: model) else { throw ModelDeleteRefusal.inUse(name: name) }
            let bytes = ModelDownloads.bytesOnDisk(for: model)
            do {
                try delete(model)
            } catch is ModelFilesInUseError {
                throw ModelDeleteRefusal.downloading(name: name)
            }
            return bytes
        case .gguf:
            guard let file = model.resolvedFileURL else { throw ModelDeleteRefusal.notOnDisk(name: name) }
            let set = GGUFFileSet(fileAt: file)
            guard !set.present.isEmpty else { throw ModelDeleteRefusal.notOnDisk(name: name) }
            let paths = Set(set.files.map(LocalFile.path))
            guard !filesInUse.contains(where: { paths.contains(LocalFile.path($0)) }),
                  !set.files.contains(where: ModelManager.shared.isUsingFile)
            else { throw ModelDeleteRefusal.inUse(name: name) }
            let recorded = DownloadRecords.standard.models.filter { recorded in
                recorded.format == .gguf && recorded.resolvedFileURL.map { paths.contains(LocalFile.path($0)) } == true
            }
            let bytes: Int64
            do {
                bytes = try ModelDownloads.deleteFile(at: file, extraFolders: extraFolders)
            } catch is ModelFilesInUseError {
                throw ModelDeleteRefusal.downloading(name: name)
            } catch is ModelFileOutsideStorageError {
                throw ModelDeleteRefusal.outsideModelFolders(name: name)
            }
            for stale in recorded {
                DownloadRecords.standard.remove(stale)
                // `model` may be the file itself, whose key is not the download's.
                forgetTotal(DownloadRecords.key(for: stale))
            }
            phases[model.id] = nil
            failures[DownloadRecords.key(for: model)] = nil
            forgetTotal(DownloadRecords.key(for: model))
            changes += 1
            return bytes
        }
    }

    private func isLoaded(sharingFileWith candidate: Model) -> Bool {
        let key = DownloadRecords.key(for: candidate)
        let manager = ModelManager.shared
        return manager.isLoaded(candidate)
            || ModelRegistry.shared.models.contains { DownloadRecords.key(for: $0) == key && manager.isLoaded($0) }
    }

    /// Whether a download writes `candidate`'s file now: this center's, a ``ModelSection`` row's or a
    /// ``ModelDownloadPlaceholder``'s.
    public func isDownloading(_ candidate: Model) -> Bool {
        let key = DownloadRecords.key(for: candidate)
        return activeKey == key || claimedKeys.contains(key) || OnDemandDownloads.shared.isDownloading(candidate)
    }

    /// Unloads every model that reads this file, removes its finished and partial files, forgets its record and
    /// unregisters it. Catalog models stay registered. Throws while a download writes the file.
    public func delete(_ candidate: Model) throws {
        guard activeModelID != candidate.id, !isWritingElsewhere(candidate) else {
            throw DownloadInProgressError(name: candidate.displayName)
        }
        let key = DownloadRecords.key(for: candidate)
        if let engine = ModelDownloads.background, engine.summary(key)?.stage == .paused { engine.cancel(key) }
        evictAll(sharingFileWith: candidate)
        try ModelDownloads.delete(candidate)
        DownloadRecords.standard.remove(candidate)
        phases[candidate.id] = nil
        failures[DownloadRecords.key(for: candidate)] = nil
        forgetTotal(DownloadRecords.key(for: candidate))
        changes += 1
    }

    /// Removes only `partial`, a paused file whose finished copy is already on disk; the finished file, its record
    /// and its registration stay.
    func deleteLeftover(_ partial: URL, of candidate: Model) throws {
        guard activeModelID != candidate.id, !isWritingElsewhere(candidate) else {
            throw DownloadInProgressError(name: candidate.displayName)
        }
        // The download lock is keyed by the finished file, as another app of the group writing the partial holds it.
        try ModelDownloads.whileNotDownloading(partial.deletingPathExtension()) {
            try FileManager.default.removeItem(at: partial)
        }
        changes += 1
    }

    /// The cache is keyed by id: a search record and the catalog entry for the same file are two cache entries,
    /// and the picker loads the catalog one.
    private func evictAll(sharingFileWith candidate: Model) {
        let key = DownloadRecords.key(for: candidate)
        let manager = ModelManager.shared
        manager.evict(candidate)
        for model in ModelRegistry.shared.models where DownloadRecords.key(for: model) == key {
            manager.evict(model)
        }
    }

    // MARK: Catalog rows

    /// Reserves a file for a catalog row's own download, so two transfers never write one `.partial`.
    func claim(_ candidate: Model) -> Bool {
        let key = DownloadRecords.key(for: candidate)
        guard activeKey != key, !claimedKeys.contains(key), !OnDemandDownloads.shared.isDownloading(candidate) else {
            return false
        }
        claimedKeys.insert(key)
        return true
    }

    func release(_ key: String) {
        claimedKeys.remove(key)
    }

    /// Files changed outside this center (a catalog row finished or stopped).
    func noteDiskChange() {
        changes += 1
    }

    // MARK: Progress

    private func report(id: String, done: Int64, total: Int64) {
        guard activeModelID == id else { return }
        phases[id] = .downloading(done: done, total: total)
        if total > 0, let key = activeKey, savedTotals[key] != total {
            savedTotals[key] = total
            UserDefaults.standard.set(savedTotals, forKey: Self.savedTotalsKey)
        }
        if let candidate = activeStart?.candidate {
            publish(fileKey: DownloadRecords.key(for: candidate), name: candidate.displayName,
                    format: Self.formatName(candidate.format), done: done, total: total, state: .downloading)
        }
    }

    private func publish(fileKey: String, name: String, format: String, done: Int64, total: Int64,
                         state: ModelDownloadActivity.Stage) {
        let next = ModelDownloadActivity(fileKey: fileKey, modelName: name, format: format, done: done, total: total,
                                         state: state)
        guard next != activity else { return }
        activity = next
        activityChanged?(next)
    }

    private static func formatName(_ format: ModelFormat) -> String {
        format == .gguf ? "GGUF" : "MLX"
    }

    /// The download ended for good: it has no paused fraction to show and no earlier parts to keep.
    private func forgetTotal(_ key: String) {
        keptParts.forget(key)
        guard savedTotals.removeValue(forKey: key) != nil else { return }
        UserDefaults.standard.set(savedTotals, forKey: Self.savedTotalsKey)
    }

    private static func loadSavedTotals() -> [String: Int64] {
        let stored = UserDefaults.standard.dictionary(forKey: savedTotalsKey) ?? [:]
        return stored.compactMapValues { ($0 as? NSNumber)?.int64Value }
    }

    private func finish(id: String, outcome: DownloadPhase) {
        if !backgroundRuns, let candidate = activeStart?.candidate {
            let key = DownloadRecords.key(for: candidate)
            let last = activity?.fileKey == key ? activity : nil
            let state: ModelDownloadActivity.Stage = switch outcome {
            case .finished: .finished
            case .failed(let message): .failed(message)
            case .idle, .downloading: discardKey == key ? .cancelled : .paused
            }
            publish(fileKey: key, name: candidate.displayName, format: Self.formatName(candidate.format),
                    done: last?.done ?? 0, total: last?.total ?? 0, state: state)
        }
        backgroundRuns = false
        if case .finished = outcome, let key = activeKey { forgetTotal(key) }
        if case .failed(let message) = outcome, let key = activeKey { failures[key] = message }
        if case .idle = outcome {} else { pausedByExpiry = nil }
        phases[id] = outcome
        activeModelID = nil
        activeKey = nil
        activeStart = nil
        job = nil
        changes += 1
        endBackgroundWindow()
    }

    // MARK: App lifecycle

    /// Not a background download: it only buys ~30 s so a quick app switch does not fail the transfer.
    private func beginBackgroundWindow() {
        ScreenAwakeCoordinator.shared.setHeld(keepsScreenAwake, for: .download)
        #if canImport(UIKit)
        // A background transfer reports `.verifying` more than once; a second window would never be ended.
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Model download") { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if DownloadAutoResume.remembersExpiryPause(transferRuns: self.job != nil,
                                                           userStopped: self.stopRequested) {
                    self.pausedByExpiry = self.activeStart
                }
                self.job?.cancel()
                self.endBackgroundWindow()
            }
        }
        #endif
    }

    /// Starts again the download the background window stopped, once the app is active and nothing else downloads.
    /// Runs when the app becomes active and when a stopped transfer finishes winding down.
    private func resumeIfPausedByExpiry() {
        guard let paused = pausedByExpiry else { return }
        #if canImport(UIKit)
        let appIsActive = UIApplication.shared.applicationState == .active
        #else
        let appIsActive = true
        #endif
        let candidate = paused.candidate
        let otherRuns = isBusy || !claimedKeys.isEmpty || OnDemandDownloads.shared.isBusy
        guard DownloadAutoResume.shouldResume(pausedByBackgroundExpiry: true, appIsActive: appIsActive,
                                              anotherDownloadRuns: otherRuns,
                                              isDownloaded: candidate.isDownloaded) else {
            // The stopped transfer may still be winding down; otherwise the user resumes it by hand.
            if appIsActive, !runsDownload(of: candidate) { pausedByExpiry = nil }
            return
        }
        start(candidate, records: paused.records)
    }

    private func endBackgroundWindow() {
        ScreenAwakeCoordinator.shared.setHeld(false, for: .download)
        #if canImport(UIKit)
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
        #endif
    }
}

/// Paths compared as the file system spells them: the shared storage root contains a space.
private enum LocalFile {
    static func path(_ url: URL) -> String {
        url.diskIndependentFileURL.path(percentEncoded: false)
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: path(url))
    }
}
