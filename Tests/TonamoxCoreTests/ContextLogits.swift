import llama
@testable import LocalLLMClientLlama

extension LocalLLMClientLlama.Context {
    /// A hash of the bits of the last row of logits, stable within a process; `nil` when there is none. The context
    /// must be idle.
    var lastLogitsHash: Int? {
        guard let row = llama_get_logits_ith(context, -1) else { return nil }
        var hasher = Hasher()
        let logits = UnsafeBufferPointer(start: row, count: cursorPointer.count)
        hasher.combine(bytes: UnsafeRawBufferPointer(logits))
        return hasher.finalize()
    }
}
