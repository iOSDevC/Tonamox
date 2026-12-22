import Foundation

/// Splits a byte stream into newline-delimited messages. A line longer than `maxLineBytes` is discarded while it
/// streams in, so memory stays bounded by the cap plus one read chunk.
struct LineFramer {
    enum Event: Equatable, Sendable {
        case line(Data)
        case overlong
    }

    static let defaultMaxLineBytes = 1 << 20

    let maxLineBytes: Int
    private var pending = Data()
    private var discarding = false
    private(set) var peakBufferedBytes = 0

    init(maxLineBytes: Int = LineFramer.defaultMaxLineBytes) {
        self.maxLineBytes = maxLineBytes
    }

    mutating func feed(_ chunk: Data) -> [Event] {
        chunk.withUnsafeBytes { feed($0) }
    }

    mutating func feed(_ buffer: UnsafeMutableRawBufferPointer, count: Int) -> [Event] {
        feed(UnsafeRawBufferPointer(rebasing: buffer[0..<count]))
    }

    mutating func feed(_ chunk: UnsafeRawBufferPointer) -> [Event] {
        var events: [Event] = []
        var start = 0
        let newline = UInt8(ascii: "\n")
        while start < chunk.count {
            let end = chunk[start...].firstIndex(of: newline)
            let pieceEnd = end ?? chunk.count
            append(chunk, from: start, to: pieceEnd)
            if end != nil {
                closeLine(into: &events)
                start = pieceEnd + 1
            } else {
                start = chunk.count
            }
        }
        return events
    }

    /// End of input: an unterminated final line still counts as a message.
    mutating func finish() -> [Event] {
        var events: [Event] = []
        if discarding || !pending.isEmpty { closeLine(into: &events) }
        return events
    }

    private mutating func append(_ chunk: UnsafeRawBufferPointer, from start: Int, to end: Int) {
        guard !discarding else { return }
        let piece = UnsafeRawBufferPointer(rebasing: chunk[start..<end])
        if pending.count + piece.count > maxLineBytes {
            pending.removeAll(keepingCapacity: false)
            discarding = true
            return
        }
        pending.append(contentsOf: piece)
        peakBufferedBytes = max(peakBufferedBytes, pending.count)
    }

    private mutating func closeLine(into events: inout [Event]) {
        if discarding {
            discarding = false
            events.append(.overlong)
            return
        }
        if pending.last == UInt8(ascii: "\r") { pending.removeLast() }
        let blank = pending.allSatisfy { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\t") }
        if !blank { events.append(.line(pending)) }
        pending.removeAll(keepingCapacity: true)
    }
}
