import Foundation
import Synchronization

// MARK: - HuggingFaceRateLimit

/// Reads how long Hugging Face asks to wait after HTTP 429. It counts API requests per address in fixed windows of
/// ``window`` seconds.
public enum HuggingFaceRateLimit {
    public static let statusCode = 429
    /// The length of a counting window, in seconds: no wait is longer, and it is the wait when the answer gives none.
    public static let window: TimeInterval = 300

    /// Seconds to wait, from `Retry-After` (seconds or an HTTP date), else the `t=` of `RateLimit`
    /// (`"api";r=0;t=249`). `nil` when neither says. Only meaningful for a 429: a 200 also carries `t=`.
    public static func retryAfter(in response: HTTPURLResponse, now: Date = Date()) -> TimeInterval? {
        response.value(forHTTPHeaderField: "Retry-After").flatMap { wait(fromRetryAfter: $0, now: now) }
            ?? response.value(forHTTPHeaderField: "RateLimit").flatMap(wait(fromRateLimit:))
    }

    /// The checker's problem for a 429; `nil` for any other status.
    static func problem(for response: HTTPURLResponse, subject: FetchedResource) -> FetchProblem? {
        guard response.statusCode == statusCode else { return nil }
        let wait = retryAfter(in: response)
        // scripts/verify_catalog.py looks for "HTTP 429" to tell a throttled report from a real answer.
        let message = "\(subject.rawValue): HTTP \(statusCode) — \(englishText(retryAfter: wait))"
        return FetchProblem(subject: subject, statusCode: statusCode, message: message,
                            reason: .rateLimited(retryAfter: wait))
    }

    /// `Hugging Face limits how many requests it answers. Try again in 249 seconds.`
    static func englishText(retryAfter: TimeInterval?) -> String {
        let moment = retryAfter.map { "in \(Int($0.rounded(.up))) seconds" } ?? "in a few minutes"
        return "Hugging Face limits how many requests it answers. Try again \(moment)."
    }

    private static func wait(fromRetryAfter text: String, now: Date) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return plausible(Double(trimmed) ?? httpDateFormatter.date(from: trimmed)?.timeIntervalSince(now))
    }

    /// Several policies may be listed: the exhausted ones (`r=0`) decide, else all of them; the longest wait wins.
    private static func wait(fromRateLimit text: String) -> TimeInterval? {
        let policies = text.split(separator: ",").map(parameters(of:))
        let waits = { (chosen: [[String: Double]]) in chosen.compactMap { plausible($0["t"]) }.max() }
        return waits(policies.filter { $0["r"] == 0 }) ?? waits(policies)
    }

    private static func parameters(of policy: Substring) -> [String: Double] {
        policy.split(separator: ";").reduce(into: [:]) { found, part in
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2 { found[pair[0].lowercased()] = Double(pair[1]) }
        }
    }

    private static func plausible(_ seconds: TimeInterval?) -> TimeInterval? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        return min(max(seconds, 1), window)
    }

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()
}

// MARK: - RateLimitLatch

/// Remembers the first 429 of one snapshot, so its other reads neither ask again nor hide it.
final class RateLimitLatch: Sendable {
    private let first = Mutex<FetchProblem?>(nil)

    var problem: FetchProblem? { first.withLock { $0 } }

    func record(_ problem: FetchProblem) {
        guard problem.isRateLimited else { return }
        first.withLock { $0 = $0 ?? problem }
    }
}
