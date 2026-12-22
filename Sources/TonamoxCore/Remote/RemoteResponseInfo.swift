import Foundation
import Synchronization

/// The HTTP status and the allow-listed response headers of a remote call: balances, rate limits and support ids.
/// Every other header (cookies, auth echoes, anything not named in ``allowedHeaders``) is dropped before this value
/// exists, and nothing from the request is ever in it.
public struct RemoteResponseInfo: Sendable, Hashable {
    public let statusCode: Int
    /// Lower-cased allow-listed names → values as sent.
    public let headers: [String: String]

    public init(statusCode: Int, headers: [String: String]) {
        self.statusCode = statusCode
        var kept: [String: String] = [:]
        for (name, value) in headers {
            let lowered = name.lowercased()
            if Self.allowedHeaders.contains(lowered) { kept[lowered] = value }
        }
        self.headers = kept
    }

    /// Reads only the allow-listed names; `value(forHTTPHeaderField:)` matches them case-insensitively.
    public init(_ response: HTTPURLResponse) {
        var kept: [String: String] = [:]
        for name in Self.allowedHeaders {
            if let value = response.value(forHTTPHeaderField: name) { kept[name] = value }
        }
        self.init(statusCode: response.statusCode, headers: kept)
    }

    /// Enumerated on purpose: no wildcard, so a new header never slips in.
    public static let allowedHeaders: Set<String> = {
        var names: Set<String> = [
            "x-venice-balance-usd", "x-venice-balance-diem",
            "x-ratelimit-remaining", "x-ratelimit-resets", "cf-ray",
            "retry-after", "request-id",
        ]
        for part in ["limit", "remaining", "reset"] {
            for kind in ["requests", "tokens"] {
                names.insert("x-ratelimit-\(part)-\(kind)")
            }
            for kind in ["requests", "tokens", "input-tokens", "output-tokens"] {
                names.insert("anthropic-ratelimit-\(kind)-\(part)")
            }
        }
        return names
    }()

    /// The value of an allow-listed header, by any case of its name.
    public func value(_ name: String) -> String? { headers[name.lowercased()] }
}

/// A cost the provider itself reported in the response body (Venice's top-level `cost {usd, diem}`).
public struct ReportedCost: Sendable, Hashable {
    /// US dollars, bundled credits included as their USD equivalent.
    public let usd: Decimal
    /// Venice's DIEM tokens spent; 0 when none.
    public let diem: Decimal

    public init(usd: Decimal, diem: Decimal = 0) {
        self.usd = usd
        self.diem = diem
    }
}

/// Holds the response info `SSELineStream` hands over from its own task until the provider attaches it to usage.
final class ResponseInfoBox: Sendable {
    private let stored = Mutex<RemoteResponseInfo?>(nil)

    var value: RemoteResponseInfo? { stored.withLock { $0 } }

    func set(_ info: RemoteResponseInfo) { stored.withLock { $0 = info } }
}
