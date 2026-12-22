import Foundation
import os
import Synchronization

/// The background `URLSession` as the engine uses it, so tests can drive the engine with a fake. Tasks are named by
/// file key (`taskDescription`); the ticket store holds the rest.
package protocol BackgroundTransferSession: AnyObject, Sendable {
    func begin(_ request: URLRequest, key: String)
    func begin(resumeData: Data, key: String)
    /// Cancels `key`'s task and returns its resume data, `nil` when the server does not allow resuming.
    func pause(key: String) async -> Data?
    func cancel(key: String)
    /// Keys of the tasks the session still runs, including those it kept across a relaunch.
    func activeKeys() async -> Set<String>
}

/// What the session reports back. `transferFinished` must take the file at `location` before it returns.
package protocol BackgroundTransferEvents: AnyObject, Sendable {
    func transferWrote(key: String, bytes: Int64, expected: Int64)
    func transferWaiting(key: String)
    func transferFinished(key: String, location: URL, response: HTTPURLResponse?)
    func transferFailed(key: String, error: any Error, resumeData: Data?)
    func transferEventsDelivered()
}

/// The real session: `URLSessionConfiguration.background`, not discretionary, launching the app for its events.
package final class URLBackgroundTransferSession: NSObject, BackgroundTransferSession, URLSessionDownloadDelegate,
    @unchecked Sendable {
    // @unchecked: `session` is set once in init; URLSession is thread-safe.
    private var session: URLSession!
    private weak var events: (any BackgroundTransferEvents)?
    private static let log = Logger(subsystem: "dev.auralocal", category: "BackgroundDownloads")

    package init(identifier: String, events: any BackgroundTransferEvents) {
        self.events = events
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.isDiscretionary = false
        #if os(iOS) || os(visionOS)
        configuration.sessionSendsLaunchEvents = true
        #endif
        configuration.allowsCellularAccess = true
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "dev.tonamox.background-downloads"
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    package func begin(_ request: URLRequest, key: String) {
        let task = session.downloadTask(with: request)
        task.taskDescription = key
        task.resume()
    }

    package func begin(resumeData: Data, key: String) {
        let task = session.downloadTask(withResumeData: resumeData)
        task.taskDescription = key
        task.resume()
    }

    package func pause(key: String) async -> Data? {
        guard let task = await task(for: key) else { return nil }
        return await task.cancelByProducingResumeData()
    }

    package func cancel(key: String) {
        Task { await task(for: key)?.cancel() }
    }

    package func activeKeys() async -> Set<String> {
        let tasks = await session.allTasks
        return Set(tasks.filter { $0.state == .running || $0.state == .suspended }.compactMap(\.taskDescription))
    }

    private func task(for key: String) async -> URLSessionDownloadTask? {
        await session.allTasks.lazy.compactMap { $0 as? URLSessionDownloadTask }.first { $0.taskDescription == key }
    }

    // MARK: URLSessionDownloadDelegate

    package func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                            totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = downloadTask.taskDescription else { return }
        events?.transferWrote(key: key, bytes: totalBytesWritten, expected: totalBytesExpectedToWrite)
    }

    package func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                            didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        events?.transferFinished(key: key, location: location, response: downloadTask.response as? HTTPURLResponse)
    }

    package func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let key = task.taskDescription else { return }
        let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        Self.log.notice("\(key, privacy: .public) stopped: \(error.localizedDescription, privacy: .public)")
        events?.transferFailed(key: key, error: error, resumeData: resumeData)
    }

    package func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        guard let key = task.taskDescription else { return }
        events?.transferWaiting(key: key)
    }

    package func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        events?.transferEventsDelivered()
    }
}
