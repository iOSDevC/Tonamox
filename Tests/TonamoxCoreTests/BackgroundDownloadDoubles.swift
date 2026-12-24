import Foundation
import Synchronization
@testable import TonamoxCore

// Test doubles shared by the background download suites: no network, no real background session.

struct HubTokenAuth: DownloadAuthorizing {
    func headers(for url: URL) -> [String: String] {
        guard let host = url.host(), HuggingFaceRepo.isHuggingFaceHost(host) else { return [:] }
        return ["Authorization": "Bearer hub-token"]
    }
}

/// A progress update in a comparable form; `nil` for the terminal ones.
struct ProgressReading: Equatable {
    let kind: String
    let done: Int64
    let total: Int64
}

extension BackgroundDownloadUpdate.Status {
    var reading: ProgressReading? {
        switch self {
        case .transferring(let done, let total): ProgressReading(kind: "transferring", done: done, total: total)
        case .waitingForNetwork(let done, let total):
            ProgressReading(kind: "waitingForNetwork", done: done, total: total)
        case .paused(let done, let total): ProgressReading(kind: "paused", done: done, total: total)
        case .verifying(let total): ProgressReading(kind: "verifying", done: total, total: total)
        case .finished, .failed, .cancelled: nil
        }
    }
}

final class UpdateLog: Sendable {
    private let entries = Mutex<[BackgroundDownloadUpdate]>([])

    func append(_ update: BackgroundDownloadUpdate) {
        entries.withLock { $0.append(update) }
    }

    var all: [BackgroundDownloadUpdate] {
        entries.withLock { $0 }
    }

    var finished: [String] {
        entries.withLock { list in
            list.compactMap { if case .finished(let url) = $0.phase { url.storagePath } else { nil } }
        }
    }

    var failures: Int {
        entries.withLock { list in list.filter { if case .failed = $0.phase { true } else { false } }.count }
    }

    var cancelled: Int {
        entries.withLock { list in list.filter { if case .cancelled = $0.phase { true } else { false } }.count }
    }

    var lastPaused: Int64? {
        entries.withLock { list in
            list.compactMap { if case .paused(let done, _) = $0.phase { done } else { nil } }.last
        }
    }
}

final class FakeBackgroundSession: BackgroundTransferSession {
    struct Begun: Sendable {
        let key: String
        let request: URLRequest?
        let resumeData: Data?
    }

    private struct Recorded {
        var started: [Begun] = []
        var cancelled: [String] = []
        var pauseData: Data?
        var active: Set<String>?
        var onBegin: (@Sendable (String) -> Void)?
    }

    private let state = Mutex(Recorded())

    var started: [Begun] { state.withLock { $0.started } }
    var cancelled: [String] { state.withLock { $0.cancelled } }

    var pauseData: Data? {
        get { state.withLock { $0.pauseData } }
        set { state.withLock { $0.pauseData = newValue } }
    }

    /// Runs after a task is recorded, outside the lock, to act while the engine is still launching other files.
    var onBegin: (@Sendable (String) -> Void)? {
        get { state.withLock { $0.onBegin } }
        set { state.withLock { $0.onBegin = newValue } }
    }

    /// `nil` reports every started key as running.
    var active: Set<String>? {
        get { state.withLock { $0.active } }
        set { state.withLock { $0.active = newValue } }
    }

    func begin(_ request: URLRequest, key: String) {
        let hook = state.withLock { current in
            current.started.append(Begun(key: key, request: request, resumeData: nil))
            return current.onBegin
        }
        hook?(key)
    }

    func begin(resumeData: Data, key: String) {
        state.withLock { $0.started.append(Begun(key: key, request: nil, resumeData: resumeData)) }
    }

    func pause(key: String) async -> Data? {
        state.withLock { $0.pauseData }
    }

    func cancel(key: String) {
        state.withLock { $0.cancelled.append(key) }
    }

    func activeKeys() async -> Set<String> {
        state.withLock { $0.active ?? Set($0.started.map(\.key)) }
    }
}

/// Routes keyed by `"<METHOD> <url>"`; a 3xx with `Location` is a real redirect the session's delegate decides on.
/// Each subclass has its own table, so suites that run in parallel never reset each other's routes.
class HubRouteStub: URLProtocol, @unchecked Sendable {
    final class RouteTable: Sendable {
        struct Route: Sendable {
            let status: Int
            let headers: [String: String]
            let body: Data
        }

        private struct Recorded {
            var routes: [String: Route] = [:]
            var received: [String: [URLRequest]] = [:]
        }

        private let state = Mutex(Recorded())

        func reset() {
            state.withLock { $0 = Recorded() }
        }

        func route(_ key: String, status: Int, headers: [String: String] = [:], body: Data = Data()) {
            state.withLock { $0.routes[key] = Route(status: status, headers: headers, body: body) }
        }

        func received(_ key: String) -> [URLRequest] {
            state.withLock { $0.received[key] ?? [] }
        }

        func reply(to request: URLRequest) -> Route {
            let key = "\(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "")"
            return state.withLock { current in
                current.received[key, default: []].append(request)
                return current.routes[key] ?? Route(status: 404, headers: [:], body: Data())
            }
        }
    }

    class var routes: RouteTable { preconditionFailure("A subclass names its route table.") }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let route = type(of: self).routes.reply(to: request)
        guard let response = HTTPURLResponse(url: url, statusCode: route.status, httpVersion: "HTTP/1.1",
                                             headerFields: route.headers) else { return }
        if (300..<400).contains(route.status), let location = route.headers["Location"],
           let next = URL(string: location) {
            var redirected = request
            redirected.url = next
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
            // Only a delegate that refuses the redirect needs this response. On a starved Mac it can overtake a
            // redirect that is being followed, and the caller then reads the 302.
            guard task?.delegate is NoRedirectDelegate else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: route.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class BackgroundHubStub: HubRouteStub, @unchecked Sendable {
    private static let table = RouteTable()
    override class var routes: RouteTable { table }
}

final class SplitHubStub: HubRouteStub, @unchecked Sendable {
    private static let table = RouteTable()
    override class var routes: RouteTable { table }
}

final class SnapshotHubStub: HubRouteStub, @unchecked Sendable {
    private static let table = RouteTable()
    override class var routes: RouteTable { table }
}
