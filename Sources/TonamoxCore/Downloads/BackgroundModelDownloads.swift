import Foundation
import os
import Synchronization

/// What a background download reports to the app.
package struct BackgroundDownloadUpdate: Sendable {
    package enum Status: Sendable {
        case transferring(done: Int64, total: Int64)
        /// The task waits for a network it may use (Wi-Fi only, or none at all).
        case waitingForNetwork(done: Int64, total: Int64)
        case paused(done: Int64, total: Int64)
        /// The bytes are all here; the SHA-256 check and the move into place run.
        case verifying(total: Int64)
        case finished(URL)
        case failed(any Error)
        case cancelled
    }

    package let fileKey: String
    package let modelID: String
    package let displayName: String
    package let format: String
    package let phase: Status
}

package enum BackgroundStartOutcome: Sendable, Equatable {
    /// The file was already on disk.
    case finished(URL)
    case started
    case alreadyRunning
}

/// Background `URLSession` transfers of GGUF models and MLX snapshots, opt-in per app with
/// ``ModelDownloads/enableBackgroundTransfers(sessionIdentifier:)``.
///
/// Each file is one download task created in the foreground and keyed by its file key. The task requests the CDN URL
/// resolved beforehand and carries no token. An MLX snapshot is a ``BackgroundDownloadGroup``: one task per file,
/// commands and updates under the model's key, and `.complete` written only after its last file is in place. A split
/// GGUF is a group too, one task per part, without the marker. A ticket
/// in ``BackgroundDownloadStore`` keeps what finishing, pausing or cancelling needs across relaunches. A finished response is staged as `<file>.partial.tail`, joined to the partial
/// under the file's ``DownloadGate`` turn, hashed against the published SHA-256 and moved into place. While a ticket
/// exists the file counts as being downloaded (``isBusy(_:)``), since the process lock does not outlive the process
/// while the transfer does.
package final class BackgroundModelDownloads: BackgroundTransferEvents, Sendable {
    package typealias UpdateHandler = @Sendable (BackgroundDownloadUpdate) -> Void

    private struct Bookkeeping {
        var tickets: [String: BackgroundDownloadTicket] = [:]
        var groups: [String: BackgroundDownloadGroup] = [:]
        var finalizing: Set<String> = []
        /// Launches waiting on their URL; a pause, cancel or failure withdraws the entry so the launch starts nothing.
        var launches: [String: UUID] = [:]
        var observer: UpdateHandler?
        var eventsCompletion: (@Sendable () -> Void)?
        var eventsDelivered = false
    }

    let store: BackgroundDownloadStore
    let roots: @Sendable () -> BackgroundDownloadRoots
    let fallbackRoots: @Sendable () -> [URL]
    let makeTransfer: @Sendable () -> HubFileTransfer
    /// Where the events completion handler runs; UIKit expects the main queue.
    private let completionQueue: DispatchQueue
    /// The app named on the snapshot folders this engine's groups write (``BackgroundDownloadMarker``).
    let markerOwner: String
    private let state = Mutex(Bookkeeping())
    private let sessionBox = Mutex<(any BackgroundTransferSession)?>(nil)
    static let log = Logger(subsystem: "dev.auralocal", category: "BackgroundDownloads")

    init(store: BackgroundDownloadStore = .standard,
                 roots: @escaping @Sendable () -> BackgroundDownloadRoots = { .current },
                 fallbackRoots: @escaping @Sendable () -> [URL] = { ModelStorage.fallbackRoots },
                 makeTransfer: @escaping @Sendable () -> HubFileTransfer = { HubFileTransfer(auth: KeychainDownloadAuth()) },
                 completionQueue: DispatchQueue = .main,
                 markerOwner: String = BackgroundDownloadMarker.currentOwner,
                 makeSession: (any BackgroundTransferEvents) -> any BackgroundTransferSession) {
        self.store = store
        self.roots = roots
        self.fallbackRoots = fallbackRoots
        self.makeTransfer = makeTransfer
        self.completionQueue = completionQueue
        self.markerOwner = markerOwner
        let loaded = store.loadAll()
        let loadedGroups = store.loadGroups()
        state.withLock { current in
            for ticket in loaded { current.tickets[ticket.fileKey] = ticket }
            for group in loadedGroups { current.groups[group.groupKey] = group }
        }
        let session = makeSession(self)
        sessionBox.withLock { $0 = session }
    }

    var session: any BackgroundTransferSession {
        // Set in init before anything can call in.
        sessionBox.withLock { $0! }
    }

    // MARK: Reading

    package func ticket(_ key: String) -> BackgroundDownloadTicket? {
        state.withLock { $0.tickets[key] }
    }

    package var tickets: [BackgroundDownloadTicket] {
        state.withLock { Array($0.tickets.values) }
    }

    /// The keys commands and updates use: a single file's key, or a group's for every file of a snapshot.
    package var downloadKeys: Set<String> {
        state.withLock { current in
            Set(current.tickets.values.map { $0.groupKey ?? $0.fileKey }).union(current.groups.keys)
        }
    }

    /// Where `key`'s download stands, summed over the files of a group; `nil` when there is none.
    package func summary(_ key: String) -> BackgroundDownloadSummary? {
        state.withLock { current in
            if let group = current.groups[key] {
                return BackgroundDownloadSummary.of(group, members: Self.members(of: key, in: current.tickets))
            }
            guard let ticket = current.tickets[key], ticket.groupKey == nil else { return nil }
            return BackgroundDownloadSummary(stage: ticket.stage, doneBytes: ticket.doneBytes,
                                             totalBytes: ticket.expectedSize)
        }
    }

    func group(_ key: String) -> BackgroundDownloadGroup? {
        state.withLock { $0.groups[key] }
    }

    static func members(of groupKey: String,
                        in tickets: [String: BackgroundDownloadTicket]) -> [BackgroundDownloadTicket] {
        tickets.values.filter { $0.groupKey == groupKey }
    }

    /// Whether a ticket, running or paused, names `destination` or a file inside it, or a group writes it:
    /// only this engine may write or remove it then.
    package func isBusy(_ destination: URL) -> Bool {
        let path = destination.storagePath
        let roots = roots()
        let (files, folders) = state.withLock { current in
            (Array(current.tickets.values), Array(current.groups.values))
        }
        let written = files.compactMap { try? $0.destination(in: roots).storagePath }
            + folders.flatMap { $0.writtenPaths(in: roots) }
        return written.contains { $0 == path || $0.hasPrefix(path + "/") }
    }

    /// Sets the one observer and replays where every download stands, so an observer set after a relaunch catches up.
    package func setObserver(_ observer: UpdateHandler?) {
        let (singles, groupKeys) = state.withLock { current in
            current.observer = observer
            return (current.tickets.values.filter { $0.groupKey == nil }, Array(current.groups.keys))
        }
        for ticket in singles {
            notify(ticket, Self.phase(of: ticket))
        }
        for key in groupKeys {
            notifyGroup(key)
        }
    }

    static func phase(of ticket: BackgroundDownloadTicket) -> BackgroundDownloadUpdate.Status {
        switch ticket.stage {
        case .transferring: .transferring(done: ticket.doneBytes, total: ticket.expectedSize)
        case .paused: .paused(done: ticket.doneBytes, total: ticket.expectedSize)
        case .stagedAppend, .stagedReplace, .merged: .verifying(total: ticket.expectedSize)
        }
    }

    // MARK: Relaunch

    /// Sorts out tickets left by an earlier process: a task the session no longer runs is paused (force-quit or
    /// crash; resume data, if any, arrives as a failure event), a staged or merged file is finished.
    package func reattach() async {
        let active = await session.activeKeys()
        for key in state.withLock({ Array($0.tickets.keys) }) {
            let orphan = state.withLock { current -> BackgroundDownloadTicket? in
                guard var ticket = current.tickets[key], ticket.stage == .transferring, !active.contains(key) else {
                    return nil
                }
                ticket.stage = .paused
                current.tickets[key] = ticket
                return ticket
            }
            if let orphan {
                store.save(orphan)
                notify(orphan, Self.phase(of: orphan))
            } else if let ticket = ticket(key), [.stagedAppend, .stagedReplace, .merged].contains(ticket.stage) {
                await finalize(key)
            }
        }
        // A group whose last file was moved into place before the process died still needs its `.complete`.
        let idle = state.withLock { current in
            current.groups.keys.filter { Self.members(of: $0, in: current.tickets).isEmpty }
        }
        for key in idle {
            completeGroupIfDone(key)
        }
    }

    /// Stores the completion handler of `application(_:handleEventsForBackgroundURLSession:completionHandler:)`;
    /// it runs on the main queue once the session delivered its events.
    package func handleEvents(completion: @escaping @Sendable () -> Void) {
        let runNow = state.withLock { current -> Bool in
            guard current.eventsDelivered else {
                current.eventsCompletion = completion
                return false
            }
            current.eventsDelivered = false
            return true
        }
        if runNow { completionQueue.async(execute: completion) }
    }

    // MARK: Commands

    /// Starts `model`'s download, or resumes its paused one: one task for a GGUF, a group of tasks for an MLX
    /// snapshot or a split GGUF. Throws for anything ``ModelDownloads/download(_:auth:progress:)`` refuses (local file,
    /// no space, gated repo) and with ``ModelFilesInUseError`` for a snapshot another app's group holds.
    ///
    /// `keptFiles` names the parts of a split a cancel leaves in place; `nil` is those finished now.
    package func start(_ model: Model, allowsCellular: Bool,
                       keptFiles: [String]? = nil) async throws -> BackgroundStartOutcome {
        try GGUFChipSupport.require(for: model)
        let key = DownloadRecords.key(for: model)
        if let existing = summary(key) {
            guard existing.stage == .paused else { return .alreadyRunning }
            try await resume(key, allowsCellular: allowsCellular)
            return .started
        }
        if model.format == .mlx {
            return try await startSnapshot(model, key: key, allowsCellular: allowsCellular)
        }
        if model.ggufPartFilenames.count > 1 {
            return try await startGGUFSet(model, key: key, allowsCellular: allowsCellular, keptFiles: keptFiles)
        }
        let roots = roots()
        let target = try ModelDownloads.ggufDestination(for: model, root: roots.storageRoot, appFolder: roots.appFolder)
        let searched = [roots.storageRoot] + fallbackRoots()
        if let finished = try ModelDownloads.finishedGGUF(model, roots: searched, appFolder: roots.appFolder,
                                                          progress: { _, _ in }) {
            return .finished(finished)
        }
        guard let (rootKind, relativePath) = BackgroundDownloadTicket.locate(target.file, in: roots) else {
            throw ModelDownloadError.unsupported("\(target.file.lastPathComponent) is outside the download roots.")
        }
        let transfer = makeTransfer()
        let fallbacks = fallbackRoots()
        return try await DownloadGate.shared.exclusive(target.file) { _ in
            if let finished = try ModelDownloads.finishedGGUF(model, roots: [roots.storageRoot],
                                                              appFolder: roots.appFolder, progress: { _, _ in }) {
                return .finished(finished)
            }
            if roots.appFolder == nil {
                ModelDownloads.adoptFallbackPartials(of: model, to: [target.file], from: fallbacks)
            }
            let path = target.file.lastPathComponent
            let total = try await transfer.size(of: target.source, repoID: model.repoID, path: path)
            let directory = target.file.deletingLastPathComponent()
            try transfer.ensureSpace(remaining: max(0, total - ModelDownloads.onDiskBytes(target.file)), at: directory)
            let sha256 = try await transfer.publishedSHA256(of: target.source)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // The empty partial keeps the folder the gate's lock would otherwise remove on release.
            let partial = HubFileTransfer.partialURL(for: target.file)
            if !FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)) {
                FileManager.default.createFile(atPath: partial.path(percentEncoded: false), contents: nil)
            }
            if rootKind == .appFolder { AppFolderLayout.markOrigin(model.repoID, on: partial) }
            let ticket = BackgroundDownloadTicket(
                fileKey: key, modelID: model.id, displayName: model.displayName, format: "GGUF",
                repoID: model.repoID, rootKind: rootKind, relativePath: relativePath, source: target.source,
                expectedSize: total, sha256: sha256, allowsCellular: allowsCellular)
            try await launch(ticket, destination: target.file, transfer: transfer)
            return .started
        }
    }

    /// Stops `key`'s task, or every task of its group, and keeps the resume data, so ``resume(_:allowsCellular:)``
    /// continues where it stopped.
    package func pause(_ key: String) async {
        if group(key) != nil {
            await pauseGroup(key)
            return
        }
        guard pauseIfTransferring(key) else { return }
        let data = await session.pause(key: key)
        if let data { store.saveResumeData(data, for: key) }
        // The task may have finished in the meantime and staged its file.
        guard let latest = ticket(key), latest.stage == .paused else { return }
        store.save(latest)
        notify(latest, Self.phase(of: latest))
    }

    /// Marks a transferring file paused before its task is cancelled: the failure event the cancel produces must not
    /// read as a real failure.
    func pauseIfTransferring(_ key: String) -> Bool {
        state.withLock { current -> Bool in
            let withdrewLaunch = current.launches.removeValue(forKey: key) != nil
            guard var ticket = current.tickets[key], ticket.stage == .transferring else {
                return withdrewLaunch && current.tickets[key] != nil
            }
            ticket.stage = .paused
            current.tickets[key] = ticket
            return true
        }
    }

    /// Continues a paused download: from its resume data when there is some, else from the partial with a newly
    /// resolved URL (the bytes only the system's temp file held are lost then).
    package func resume(_ key: String, allowsCellular: Bool? = nil) async throws {
        if group(key) != nil {
            let paused = state.withLock { current in
                Self.members(of: key, in: current.tickets).filter { $0.stage == .paused }.map(\.fileKey)
            }
            for member in paused {
                try await resumeFile(member, allowsCellular: allowsCellular)
            }
            return
        }
        try await resumeFile(key, allowsCellular: allowsCellular)
    }

    private func resumeFile(_ key: String, allowsCellular: Bool?) async throws {
        let resumed = state.withLock { current -> (BackgroundDownloadTicket, Data?)? in
            guard var ticket = current.tickets[key], ticket.stage == .paused else { return nil }
            // Resume data replays the archived request, mobile data setting included, so a changed setting restarts
            // from the partial; bytes only the system's temp file held are downloaded again.
            let cellularChanged = allowsCellular.map { $0 != ticket.allowsCellular } ?? false
            if let allowsCellular { ticket.allowsCellular = allowsCellular }
            let data = cellularChanged ? nil : store.resumeData(for: key)
            if data != nil {
                ticket.stage = .transferring
                ticket.resumedFromData = true
            }
            current.tickets[key] = ticket
            return (ticket, data)
        }
        guard let (ticket, data) = resumed else { return }
        if let data {
            store.removeResumeData(key)
            store.save(ticket)
            notify(ticket, Self.phase(of: ticket))
            session.begin(resumeData: data, key: key)
        } else {
            try await restart(key)
        }
    }

    /// Stops `key`'s download and deletes its ticket, resume data, partial and tail; for a group, every file's, and the
    /// files it already moved into place, but not the parts of a split that were there before it.
    package func cancel(_ key: String) {
        if group(key) != nil {
            cancelGroup(key)
            return
        }
        let removed = state.withLock { current in
            current.launches[key] = nil
            return current.tickets.removeValue(forKey: key)
        }
        guard let ticket = removed else { return }
        session.cancel(key: key)
        store.remove(key)
        if let destination = try? ticket.destination(in: roots()) {
            BackgroundDownloadFinalizer.discard(destination: destination)
        }
        notify(ticket, .cancelled)
    }

    // MARK: Tasks

    func restart(_ key: String) async throws {
        guard let ticket = ticket(key) else { return }
        do {
            let destination = try ticket.destination(in: roots())
            try await launch(ticket, destination: destination, transfer: makeTransfer())
        } catch {
            fail(key, error)
            throw error
        }
    }

    /// Creates the task for `base` from what the partial holds now, or finishes at once when it holds everything.
    /// Starts nothing once `reservation` (a fresh one when `nil`) was withdrawn by a pause, cancel or failure.
    func launch(_ base: BackgroundDownloadTicket, destination: URL, transfer: HubFileTransfer,
                reservation: UUID? = nil) async throws {
        let token = reservation ?? reserveLaunch(base.fileKey)
        guard state.withLock({ $0.launches[base.fileKey] == token }) else { return }
        var ticket = base
        let partial = HubFileTransfer.partialURL(for: destination)
        var present = HubFileTransfer.fileSize(at: partial) ?? 0
        if ticket.expectedSize > 0, present > ticket.expectedSize {
            try? FileManager.default.removeItem(at: partial)
            present = 0
        }
        if ticket.expectedSize > 0, present == ticket.expectedSize {
            ticket.stage = .merged
            guard commitLaunch(ticket, token: token) else { return }
            Task { await self.finalize(ticket.fileKey) }
            return
        }
        let location = try await transfer.resolvedLocation(of: ticket.source, repoID: ticket.repoID,
                                                           path: destination.lastPathComponent)
        let request = Self.request(for: location, from: present, validator: HubFileTransfer.validator(of: partial),
                                   allowsCellular: ticket.allowsCellular)
        ticket.baseOffset = present
        ticket.reportedBytes = 0
        ticket.stage = .transferring
        ticket.resumedFromData = false
        guard commitLaunch(ticket, token: token) else { return }
        store.removeResumeData(ticket.fileKey)
        notify(ticket, Self.phase(of: ticket))
        session.begin(request, key: ticket.fileKey)
    }

    func reserveLaunch(_ key: String) -> UUID {
        let token = UUID()
        state.withLock { $0.launches[key] = token }
        return token
    }

    /// Saves the launched ticket only while its reservation stands, so a pause or cancel during the URL lookup is
    /// not undone.
    private func commitLaunch(_ ticket: BackgroundDownloadTicket, token: UUID) -> Bool {
        state.withLock { current -> Bool in
            guard current.launches[ticket.fileKey] == token else { return false }
            current.launches[ticket.fileKey] = nil
            current.tickets[ticket.fileKey] = ticket
            store.save(ticket)
            return true
        }
    }

    /// The task's request: no token, `Range` from the partial's size with its ETag as `If-Range`, and no Low Data
    /// Mode; mobile data only when allowed.
    static func request(for url: URL, from offset: Int64, validator: String?, allowsCellular: Bool) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
            if let validator { request.setValue(validator, forHTTPHeaderField: "If-Range") }
        }
        request.allowsExpensiveNetworkAccess = allowsCellular
        request.allowsConstrainedNetworkAccess = false
        return request
    }

    /// Books a group, its files' tickets and a launch reservation for each file in one step.
    func register(_ group: BackgroundDownloadGroup, members: [BackgroundDownloadTicket]) -> [String: UUID] {
        let reservations = Dictionary(uniqueKeysWithValues: members.map { ($0.fileKey, UUID()) })
        state.withLock { current in
            current.groups[group.groupKey] = group
            for member in members {
                current.tickets[member.fileKey] = member
            }
            current.launches.merge(reservations) { _, new in new }
        }
        store.saveGroup(group)
        for member in members {
            store.save(member)
        }
        return reservations
    }

    /// Takes `groupKey` and its files' tickets out of the books, in one step so a racing finish or failure finds
    /// nothing left to act on.
    func removeGroup(_ groupKey: String) -> (BackgroundDownloadGroup, [BackgroundDownloadTicket])? {
        let removed = state.withLock { current -> (BackgroundDownloadGroup, [BackgroundDownloadTicket])? in
            guard let group = current.groups.removeValue(forKey: groupKey) else { return nil }
            let members = Self.members(of: groupKey, in: current.tickets)
            current.tickets = current.tickets.filter { $0.value.groupKey != groupKey }
            for member in members {
                current.launches[member.fileKey] = nil
            }
            return (group, members)
        }
        guard let (group, members) = removed else { return nil }
        for member in members {
            store.remove(member.fileKey)
        }
        store.removeGroup(groupKey)
        return (group, members)
    }

    /// Takes the group out of the books once no file of it has a ticket left.
    func claimFinishedGroup(_ groupKey: String) -> BackgroundDownloadGroup? {
        let claimed = state.withLock { current -> BackgroundDownloadGroup? in
            guard current.groups[groupKey] != nil, Self.members(of: groupKey, in: current.tickets).isEmpty else {
                return nil
            }
            return current.groups.removeValue(forKey: groupKey)
        }
        if claimed != nil { store.removeGroup(groupKey) }
        return claimed
    }

    /// Saves `ticket` only while its download still exists, so a cancel during the join is not undone.
    func putIfPresent(_ ticket: BackgroundDownloadTicket) -> Bool {
        state.withLock { current -> Bool in
            guard current.tickets[ticket.fileKey] != nil else { return false }
            current.tickets[ticket.fileKey] = ticket
            // Inside the lock: a cancel removes the ticket first and its file after, never between.
            store.save(ticket)
            return true
        }
    }

    func fail(_ key: String, _ error: any Error) {
        if let groupKey = ticket(key)?.groupKey {
            failGroup(groupKey, error)
            return
        }
        let removed = state.withLock { current in
            current.launches[key] = nil
            return current.tickets.removeValue(forKey: key)
        }
        guard let ticket = removed else { return }
        store.remove(key)
        if let destination = try? ticket.destination(in: roots()) {
            try? FileManager.default.removeItem(at: BackgroundDownloadFinalizer.tailURL(for: destination))
        }
        Self.log.error("\(key, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        notify(ticket, .failed(error))
    }

    /// Reports `ticket`'s phase; a file of a group reports its group's sum instead.
    func notify(_ ticket: BackgroundDownloadTicket, _ phase: BackgroundDownloadUpdate.Status) {
        if let groupKey = ticket.groupKey {
            let waiting = if case .waitingForNetwork = phase { true } else { false }
            notifyGroup(groupKey, waiting: waiting)
            return
        }
        guard let observer = state.withLock({ $0.observer }) else { return }
        observer(BackgroundDownloadUpdate(fileKey: ticket.fileKey, modelID: ticket.modelID,
                                          displayName: ticket.displayName, format: ticket.format, phase: phase))
    }

    func notifyGroup(_ groupKey: String, waiting: Bool = false) {
        let found = state.withLock { current -> (BackgroundDownloadGroup, BackgroundDownloadSummary)? in
            guard let group = current.groups[groupKey] else { return nil }
            let members = Self.members(of: groupKey, in: current.tickets)
            return (group, BackgroundDownloadSummary.of(group, members: members))
        }
        guard let (group, summary) = found else { return }
        emit(group, summary.status(waiting: waiting))
    }

    func emit(_ group: BackgroundDownloadGroup, _ phase: BackgroundDownloadUpdate.Status) {
        guard let observer = state.withLock({ $0.observer }) else { return }
        observer(BackgroundDownloadUpdate(fileKey: group.groupKey, modelID: group.modelID,
                                          displayName: group.displayName, format: group.format, phase: phase))
    }

    // MARK: Finishing

    private enum Completion {
        case done
        case continueFromPartial
    }

    /// Joins a staged tail, then hashes and moves the file into place, under the file's gate turn.
    package func finalize(_ key: String) async {
        let claimed = state.withLock { $0.finalizing.insert(key).inserted }
        guard claimed else { return }
        defer { state.withLock { _ = $0.finalizing.remove(key) } }
        guard let ticket = ticket(key) else { return }
        do {
            let destination = try ticket.destination(in: roots())
            let completion = try await DownloadGate.shared.exclusive(destination) { _ in
                try completeLocked(key, destination: destination)
            }
            if completion == .continueFromPartial { try await restart(key) }
        } catch {
            fail(key, error)
        }
    }

    private func completeLocked(_ key: String, destination: URL) throws -> Completion {
        guard var ticket = ticket(key) else { return .done }
        let path = destination.lastPathComponent
        let partial = HubFileTransfer.partialURL(for: destination)
        switch ticket.stage {
        case .stagedAppend, .stagedReplace:
            try BackgroundDownloadFinalizer.merge(destination: destination, append: ticket.stage == .stagedAppend,
                                                  baseOffset: ticket.baseOffset, expectedSize: ticket.expectedSize,
                                                  path: path)
            if let etag = ticket.etag { HubFileTransfer.setValidator(etag, of: partial) }
            if ticket.rootKind == .appFolder { AppFolderLayout.markOrigin(ticket.repoID, on: partial) }
            ticket.stage = .merged
            ticket.reresolved = false
            guard putIfPresent(ticket) else { return .done }
        case .merged:
            // A crash between the move into place and the ticket's removal leaves exactly this behind.
            if ticket.expectedSize > 0, HubFileTransfer.fileSize(at: partial) == nil,
               HubFileTransfer.fileSize(at: destination) == ticket.expectedSize {
                return finished(ticket, destination: destination, size: ticket.expectedSize)
            }
        case .transferring, .paused:
            return .done
        }
        let size = HubFileTransfer.fileSize(at: partial) ?? 0
        if ticket.expectedSize > 0, size < ticket.expectedSize {
            // A short reply: another task continues from the partial, but only if this one added bytes.
            guard size > ticket.baseOffset else {
                throw ModelDownloadError.sizeMismatch(path: path, expected: ticket.expectedSize, actual: size)
            }
            ticket.stage = .paused
            guard putIfPresent(ticket) else { return .done }
            return .continueFromPartial
        }
        notify(ticket, .verifying(total: ticket.expectedSize))
        if let sha256 = ticket.sha256 {
            try FileIntegrity.verify(partial, expectedSHA256: sha256, path: path)
        }
        try HubFileTransfer.promote(partial, to: destination, expectedSize: size, path: path)
        if ticket.rootKind == .appFolder { AppFolderLayout.markOrigin(ticket.repoID, on: destination) }
        return finished(ticket, destination: destination, size: size)
    }

    /// Drops the ticket of a file now in place and reports it, or its group's progress or completion.
    private func finished(_ ticket: BackgroundDownloadTicket, destination: URL, size: Int64) -> Completion {
        state.withLock { _ = $0.tickets.removeValue(forKey: ticket.fileKey) }
        store.remove(ticket.fileKey)
        if let groupKey = ticket.groupKey {
            completeGroupIfDone(groupKey)
            return .done
        }
        TonamoxSharedStorage.postChange(.models)
        Self.log.info("\(destination.lastPathComponent, privacy: .public) finished in the background · \(size) bytes")
        notify(ticket, .finished(destination))
        return .done
    }

    // MARK: BackgroundTransferEvents

    package func transferWrote(key: String, bytes: Int64, expected: Int64) {
        let updated = state.withLock { current -> BackgroundDownloadTicket? in
            guard var ticket = current.tickets[key], ticket.stage == .transferring else { return nil }
            ticket.reportedBytes = bytes
            current.tickets[key] = ticket
            return ticket
        }
        if let updated { notify(updated, Self.phase(of: updated)) }
    }

    package func transferWaiting(key: String) {
        guard let ticket = ticket(key), ticket.stage == .transferring else { return }
        notify(ticket, .waitingForNetwork(done: ticket.doneBytes, total: ticket.expectedSize))
    }

    package func transferFinished(key: String, location: URL, response: HTTPURLResponse?) {
        guard var ticket = ticket(key), ticket.stage == .transferring || ticket.stage == .paused else { return }
        let status = response?.statusCode ?? 0
        let destination: URL
        do {
            destination = try ticket.destination(in: roots())
        } catch {
            fail(key, error)
            return
        }
        switch status {
        case 200, 206:
            do {
                try BackgroundDownloadFinalizer.stageTail(from: location, for: destination)
            } catch {
                fail(key, error)
                return
            }
            ticket.stage = status == 206 ? .stagedAppend : .stagedReplace
            ticket.etag = response?.value(forHTTPHeaderField: "ETag")
        case 416:
            // Nothing past the partial: it already holds the whole file.
            ticket.stage = .merged
        case let refused where Self.isExpiredURL(refused) && !ticket.reresolved:
            // The signed CDN URL expired; resolve it again once.
            ticket.reresolved = true
            ticket.stage = .paused
            store.removeResumeData(key)
            guard putIfPresent(ticket) else { return }
            Task { try? await self.restart(key) }
            return
        default:
            let failure = response.flatMap {
                ModelDownloadError(response: $0, repoID: ticket.repoID, path: destination.lastPathComponent,
                                   sentToken: false)
            } ?? ModelDownloadError.http(status: status)
            fail(key, failure)
            return
        }
        // A cancel or group failure since the ticket was read must not be undone.
        guard putIfPresent(ticket) else {
            try? FileManager.default.removeItem(at: BackgroundDownloadFinalizer.tailURL(for: destination))
            return
        }
        notify(ticket, .verifying(total: ticket.expectedSize))
        Task { await self.finalize(key) }
    }

    /// How a CDN refuses a signed URL that expired.
    static func isExpiredURL(_ status: Int) -> Bool {
        [401, 403, 410].contains(status)
    }

    package func transferFailed(key: String, error: any Error, resumeData: Data?) {
        enum Outcome {
            case ignore
            case paused(BackgroundDownloadTicket)
            case fallBackToPartial
            case failed
        }
        let outcome = state.withLock { current -> Outcome in
            guard var ticket = current.tickets[key] else { return .ignore }
            if ticket.stage == .paused {
                // Our own pause, or a relaunch that already paused it; keep the data a force-quit leaves.
                if let resumeData, store.resumeData(for: key) == nil { store.saveResumeData(resumeData, for: key) }
                return .ignore
            }
            guard ticket.stage == .transferring else { return .ignore }
            if let resumeData {
                store.saveResumeData(resumeData, for: key)
                ticket.stage = .paused
                current.tickets[key] = ticket
                return .paused(ticket)
            }
            if ticket.resumedFromData {
                ticket.stage = .paused
                current.tickets[key] = ticket
                return .fallBackToPartial
            }
            if (error as? URLError)?.code == .cancelled {
                ticket.stage = .paused
                current.tickets[key] = ticket
                return .paused(ticket)
            }
            return .failed
        }
        switch outcome {
        case .ignore:
            break
        case .paused(let ticket):
            store.save(ticket)
            notify(ticket, Self.phase(of: ticket))
        case .fallBackToPartial:
            Self.log.notice("\(key, privacy: .public): resume data refused, continuing from the partial")
            Task { try? await self.restart(key) }
        case .failed:
            fail(key, error)
        }
    }

    package func transferEventsDelivered() {
        let completion = state.withLock { current -> (@Sendable () -> Void)? in
            guard let completion = current.eventsCompletion else {
                current.eventsDelivered = true
                return nil
            }
            current.eventsCompletion = nil
            return completion
        }
        if let completion { completionQueue.async(execute: completion) }
    }
}
