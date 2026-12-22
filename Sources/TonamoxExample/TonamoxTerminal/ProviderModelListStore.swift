import Foundation
import Observation
import TerminalBridgeKit
import TonamoxCore

/// A preset's full model list, fetched only when the owner taps for it and kept in memory for the session.
@MainActor @Observable
final class ProviderModelListStore {
    static let shared = ProviderModelListStore()

    enum Phase: Equatable {
        case idle
        case loading
        case loaded([ProviderModelEntry])
        case failed(String)
    }

    /// The list is ~180 KB today; anything far larger is not a model list, and reading stops at this size.
    nonisolated static let maxBytes = 4 * 1024 * 1024

    private(set) var phases: [ProviderPresetID: Phase] = [:]
    @ObservationIgnored private let transport: URLSession

    init(transport: URLSession = ProviderModelListStore.makeTransport()) {
        self.transport = transport
    }

    func phase(_ id: ProviderPresetID) -> Phase { phases[id] ?? .idle }

    /// True once the list is in memory; a cached list returns at once without a request.
    @discardableResult
    func load(_ preset: ProviderPreset) async -> Bool {
        guard let endpoint = preset.modelCatalog else { return false }
        switch phase(preset.id) {
        case .loaded: return true
        case .loading: return false
        case .idle, .failed: break
        }
        phases[preset.id] = .loading
        let key = endpoint.sendsKey ? KeychainStore.read(for: preset.keychainAccount) : nil
        do {
            let entries = try await Self.fetch(endpoint, key: key, transport: transport)
            phases[preset.id] = .loaded(entries)
            // The model in use may have been picked before its capabilities were kept.
            if preset.id == .venice, let current = RemoteTargets.modelID(for: preset),
               let entry = entries.first(where: { $0.id == current }) {
                ReasoningControls.rememberVeniceCapability(of: entry)
            }
            return true
        } catch {
            // Leaving the form cancels the request; that is not a failure to show next time.
            phases[preset.id] = Self.isCancellation(error)
                ? .idle : .failed(ProviderModelListText.loadFailed(preset, reason: Self.reason(error)))
            return false
        }
    }

    enum FetchError: Error {
        case status(Int)
    }

    nonisolated static func fetch(
        _ endpoint: ProviderModelListEndpoint, key: String?, transport: URLSession
    ) async throws -> [ProviderModelEntry] {
        var request = URLRequest(url: endpoint.url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key, !key.isEmpty {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        let (bytes, response) = try await transport.bytes(for: request, delegate: RedirectRefusal.shared)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else {
            bytes.task.cancel()
            throw FetchError.status(status)
        }
        do {
            let data = try await ProviderModelListBody.collect(
                bytes, expectedLength: response.expectedContentLength, limit: maxBytes)
            return try ProviderModelListDecoder.decode(data, format: endpoint.listFormat)
        } catch {
            bytes.task.cancel()
            throw error
        }
    }

    nonisolated static func makeTransport() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func reason(_ error: any Error) -> String {
        switch error {
        case let list as ProviderModelListError: ProviderModelListText.failureReason(list)
        case FetchError.status(let status): ProviderModelListText.failureReason(status: status)
        case let url as URLError where url.code == .notConnectedToInternet: ProviderModelListText.offlineReason
        default: ProviderModelListText.networkReason
        }
    }
}

/// A redirect would send the request somewhere the footer did not name, so none is followed.
nonisolated private final class RedirectRefusal: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = RedirectRefusal()

    // The completion-handler form: the async one crashes Swift 6.4.2's SILGen in this MainActor-default target.
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
