---
layout: docs
title: TonamoxCore
parent: API Reference
nav_order: 1
description: "TonamoxCore API reference — Tonamox, ModelManager, ConversationStore, HardwareAnalyzer."
---

# TonamoxCore
{: .no_toc }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## Tonamox

The main entry point. All methods are `@MainActor`.

### Factory Methods

```swift
// Load a text-generation model
static func text(
    _ model: Model = .qwen35_2b_slim_text,
    temperature: Float? = nil,            // nil: backend default; 0 is greedy
    topP: Float? = nil,                   // nil: backend default; 0 < topP <= 1
    onProgress: @escaping @MainActor (String) -> Void = { _ in }
) async throws -> Tonamox

// Load a vision model
static func vision(
    _ model: Model = .qwen35_2b,
    temperature: Float? = nil,
    topP: Float? = nil,
    onProgress: @escaping @MainActor (String) -> Void = { _ in }
) async throws -> Tonamox

// Load an OCR/document-specialized model
static func specialized(
    _ model: Model = .qwen35_2b_ocr,
    temperature: Float? = nil,
    topP: Float? = nil,
    onProgress: @escaping @MainActor (String) -> Void = { _ in }
) async throws -> Tonamox
```

`temperature` and `topP` hold for the instance's lifetime and behave as in
[`ModelManager.load`](#loading); an out-of-range value throws `ModelConfigurationError` before loading.

The factories download MLX weights on first use but not GGUF files: an uncached GGUF throws *GGUF file not
found*. They also skip `ModelManager`'s cache and memory guard. Use `ModelManager.shared.load(_:)`, which
downloads, caches and applies the guard, or fetch the file first with [`ModelDownloads`](#modeldownloads).

### One-Liners

```swift
// Static chat — loads the model on each call, returns the reply
static func chat(
    _ prompt: String,
    model: Model = .qwen35_2b_slim_text,
    systemPrompt: String? = nil,
    onProgress: @escaping @MainActor (String) -> Void = { _ in }
) async throws -> String

// Static chat that stores the exchange; conversationID nil creates a new conversation
@discardableResult
static func chat(
    _ prompt: String,
    in conversationID: UUID? = nil,
    model: Model = .qwen35_2b_slim_text,
    systemPrompt: String? = nil,
    store: ConversationStore = .shared,
    onProgress: @escaping @MainActor (String) -> Void = { _ in }
) async throws -> (reply: String, conversationID: UUID)

// Static receipt/document extraction
static func extractDocument(
    _ image: PlatformImage,
    model: Model = .qwen35_2b_ocr,
    onProgress: @escaping @MainActor (String) -> Void = { _ in }
) async throws -> String

// Parse DocTags output (models whose entry sets docTags; none in the bundled catalog)
static func parseDocTags(_ raw: String) -> String
```

### Instance Methods

```swift
// Text generation (constraint: GGUF on llama.cpp only, see below)
func chat(_ prompt: String, systemPrompt: String? = nil, maxTokens: Int = 1024,
          constraint: GenerationConstraint? = nil) async throws -> String
func stream(_ prompt: String, systemPrompt: String? = nil, maxTokens: Int = 1024,
            constraint: GenerationConstraint? = nil) -> AsyncThrowingStream<String, Error>
// Awaitable stream: returns only after the backend stopped, cancellation included (for GenerationTurnstile.run)
func generate(_ prompt: String, systemPrompt: String? = nil, maxTokens: Int = 1024,
              reasoning: ReasoningOptions? = nil, onPiece: @escaping @MainActor (String) -> Void) async throws
// The same with the exchanges before the prompt, oldest first; nothing is saved (see below)
func generate(_ prompt: String, history: [ChatExchange], systemPrompt: String? = nil, maxTokens: Int = 1024,
              reasoning: ReasoningOptions? = nil, onPiece: @escaping @MainActor (String) -> Void) async throws
var lastHistoryKept: Int? { get }   // exchanges the last prompt really had

// Vision (image nil = text-only)
func analyze(_ prompt: String, image: PlatformImage? = nil, maxTokens: Int = 800) async throws -> String
func streamVision(_ prompt: String, image: PlatformImage? = nil, maxTokens: Int = 800) -> AsyncThrowingStream<String, Error>
// On MLX an image that cannot be encoded as JPEG throws TonamoxError.imageProcessingFailed.
// Awaitable form of streamVision; only a model with the .vision capability sees the image, the others drop it
func generateVision(_ prompt: String, image: PlatformImage?, maxTokens: Int = 800,
                    onPiece: @escaping @MainActor (String) -> Void) async throws
func extractDocument(_ image: PlatformImage, maxTokens: Int? = nil) async throws -> String   // nil: 2048 for DocTags models, else 600

// Multi-turn with conversation history
func chat(_ prompt: String, in conversationID: UUID, systemPrompt: String? = nil, maxTokens: Int = 1024,
          maxContextTokens: Int = 3072, store: ConversationStore = .shared) async throws -> String
func stream(_ prompt: String, in conversationID: UUID, systemPrompt: String? = nil, maxTokens: Int = 1024,
            maxContextTokens: Int = 3072, store: ConversationStore = .shared) -> AsyncThrowingStream<String, Error>
// Stopping iteration cancels the generation; what it produced is stored as the reply (see below).
```

`ChatExchange(question:answer:)` is one question and its answer. `generate(_:history:…)` removes reasoning at the start of
each answer and leaves out an exchange with a blank side; with nothing left it is the single-turn call. A prompt over the
context window loses its oldest exchanges, never the system prompt or `prompt`, and `lastHistoryKept` counts those that
stayed, from the newest. It is also set when the reply was stopped (on GGUF, when it failed) after the prompt was read, and
is `nil` after a turn without history, when the prompt was not read, and for Apple Intelligence and remote models.

```swift
enum HistorySupport { case reusesPrompt, rereadsPrompt, tooSlow }
func historySupport(profile: HardwareProfile = .current()) -> HistorySupport   // on Model
```

`historySupport(profile:)` says what sending history costs: most of what was read is kept; everything is read again with each
message, or it is not known; or it is read again with the experts in storage, which can take minutes. It reads no file. For a
file outside the catalogue pass the model `withLocalHeaderMetadata()` returned: without the header's figures the answer is
`.rereadsPrompt`, even for one that would be `.tooSlow`. With `.reusesPrompt` the second message of a conversation still reads
everything; reuse starts with the third when the template removes earlier reasoning.

When the consumer of `stream(_:in:)` stops early, the generation is cancelled and the conversation is settled as
for a `GenerationInterrupted`: the text generated until then becomes the assistant turn, and the user turn is removed
when there was none. Stopping means cancelling the task that iterates, or leaving the loop once nothing else holds
the stream: a stream kept in a variable or property is cancelled only when it is released, so stop one by cancelling
its task. These writes land after the loop has ended, so `chat(_:in:)` and `stream(_:in:)` on the same instance wait
for the previous `stream(_:in:)` to finish, a stopped one included, before they store their prompt. Streams consumed
outside history (`stream`, `streamVision`) store nothing and cancel their decode the same way.

On a GGUF instance with tools (`ModelManager.load(_:tools:)`, an `TonamoxProfile` with tools) whose call format runs on
LocalLLMClient's `LlamaClient` (for example Llama 3.1's or Mistral's), stopping cuts the reply and, in history, stores
it at once, but llama.cpp keeps decoding until the end of generation or a full context window, and the next turn on
that instance waits for it. With `<tool_call>` templates (Qwen2.5's, Qwen4's, and templates without tool support) the
decode stops as without tools: after at most one more token, or early in a running prefill; see
[Multi-turn conversations]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf).

### Constrained Generation

```swift
public enum GenerationConstraint: Sendable, Equatable {
    case json                                          // a JSON object (LocalLLMClient's json.gbnf)
    case grammar(gbnf: String, root: String = "root")  // any GBNF grammar
}

public enum GenerationConstraintError: LocalizedError, Equatable {
    case unsupportedBackend(BackendKind)   // .mlx, .layerStreaming or .remote
    case invalidGrammar(root: String)      // blank, or rejected by llama.cpp
}
```

```swift
let json = try await llm.chat("Return a JSON object with name and age for: Ana, 31.",
                              maxTokens: 128, constraint: .json)
let verdict = try await llm.chat("Is 4 even? Answer yes or no.", maxTokens: 8,
                                 constraint: .grammar(gbnf: #"root ::= "yes" | "no""#))
```

Only `chat(_:systemPrompt:maxTokens:constraint:)` and `stream(_:systemPrompt:maxTokens:constraint:)` take a
constraint. Each constrained call runs on its own short-lived llama.cpp client; see
[Constrained generation]({{ '/guide/backends' | relative_url }}#constrained-generation-gguf-only) for why, what it
costs, and the limits.

{: .warning }
> Only `LlamaCppBackend` enforces a constraint. An MLX, layer-streaming or remote backend throws
> `GenerationConstraintError.unsupportedBackend` instead of answering unconstrained. `maxTokens` or a full context
> window still cuts the output, and a cut JSON object does not parse. A cancelled constrained call throws
> `CancellationError`.

### Tool calling (GGUF and MLX)

An instance loaded with tools (`ModelManager.shared.load(_:tools:)` with a GGUF model or an MLX text model) runs the
calls the model makes and feeds their results back. `toolLoop` sets how many rounds a turn may run and what a
failing tool does:

```swift
var toolLoop: ToolLoopOptions                         // read when a turn starts; no effect without tools
var onToolEvent: (@MainActor (ToolEvent) -> Void)?    // read when a turn starts; no effect without tools
var lastToolTurn: ToolTurnSummary? { get }            // nil without tools, before the first turn, after one that
                                                      // threw, and after a constrained call

public struct ToolLoopOptions: Sendable, Equatable {
    static let defaultMaxToolRounds = 1
    static let `default`: ToolLoopOptions
    var maxToolRounds: Int                // rounds per turn; negative counts as 0, and 0 runs none
    var toolErrors: ToolErrorHandling
    init(maxToolRounds: Int = ToolLoopOptions.defaultMaxToolRounds, toolErrors: ToolErrorHandling = .reportToModel)
}

public enum ToolErrorHandling: Sendable, Equatable {
    case reportToModel                    // the model receives {"error": "…"} and the turn goes on (default)
    case failTurn                         // the turn throws the error
}

public struct ToolInvocation: Sendable, Equatable, Identifiable {
    let id: String                        // the parser's call id; a UUID when the model gave none
    let round: Int                        // 1-based; for a skipped call, the round that did not run
    let name: String
    let arguments: String                 // the arguments JSON
}

public struct ToolCallResult: Sendable, Equatable {
    let call: ToolInvocation
    let output: String                    // exactly what the model received
    let isError: Bool
}

public enum ToolEvent: Sendable, Equatable {
    case started(ToolInvocation)
    case finished(ToolCallResult)
    case roundLimitReached(skipped: [ToolInvocation])
}

public struct ToolTurnSummary: Sendable, Equatable {
    let rounds: Int                       // at most maxToolRounds
    let results: [ToolCallResult]         // every call that ran, in order
    let skipped: [ToolInvocation]         // non-empty only when maxToolRounds ended the loop
}
```

```swift
let llm = try await ModelManager.shared.load(.qwen35_4b_gguf, tools: [WeatherTool()])
llm.toolLoop = ToolLoopOptions(maxToolRounds: 3)
llm.onToolEvent = { event in
    switch event {
    case .started(let call): print("calling \(call.name) \(call.arguments)")
    case .finished(let result): print(result.isError ? "failed: \(result.output)" : "got \(result.output)")
    case .roundLimitReached(let skipped): print("not run: \(skipped.map(\.name))")
    }
}
let answer = try await llm.chat("What should I wear in Lima today?")
print(llm.lastToolTurn?.rounds ?? 0)
```

- A **round** is every call in one reply. The calls run one after another, in the order the model wrote them and
  off the main actor; then the model replies again over the whole conversation, its calls and their results
  included.
- The turn ends at a reply that asks for no tools, at a cut reply (`maxTokens`, which every round of the turn
  shares, or cancellation), or at a reply that asks for tools after `maxToolRounds` rounds. Those last calls do not
  run: `.roundLimitReached(skipped:)` fires and `lastToolTurn.skipped` lists them. The default, 1, runs as many
  rounds as before `ToolLoopOptions` existed.
- Every `.started` is followed by its `.finished` unless the turn throws. Events arrive on the main actor, in order,
  but not ordered relative to the streamed text.
- With `.reportToModel` a failing call becomes the result `{"error": "…"}` with `isError` set: the tool's own error
  description, the argument that did not decode (for example `Invalid arguments for tool "tap": x: expected Int`),
  or an unknown name with the tools that exist. With `.failTurn` the turn throws after `.finished`: the tool's own
  error, LocalLLMClient's `ToolError.argumentDecodingFailed`, or `LLMError.invalidParameter` for an unknown tool.
  A tool that throws `CancellationError` ends the turn with it under either setting.
- Output reaches the model as JSON with sorted keys and unescaped slashes. A value JSON cannot hold (a `Date`, a
  custom type, NaN) falls back to `key: value` pairs sorted by key.
- `ModelManager` never caches an instance with tools, so these settings belong to that instance alone. In a session,
  `TonamoxProfile.toolLoop`, `TonamoxSession.onToolEvent` and `TonamoxSession.lastToolTurn` do the same (see
  [TonamoxSession](#tonamoxsession)).

{: .warning }
> Tools on an MLX vision or document model, or on any MLX model in the iOS Simulator, throw
> `ModelConfigurationError.toolsUnsupported(.mlx)`. On GGUF, models asked to write
> calls in `<tool_call>` tags (JSON, as in Qwen2.5's template and any template without tool support, or
> `<function=…>`, as in Qwen4's) run on Tonamox's own
> parser: every call in a reply runs, and a round's reply joins the conversation as the model wrote it. On a template
> that renders tool turns natively (Qwen2.5's) the next reply then decodes only what the round added while another
> round may run, and the reply after the last allowed round prefills the whole conversation; on a template without
> tool support each round's results join the reply's assistant turn, so a round prefills the whole conversation unless
> a marked special token lies in the part it shares with the cache.
> Other formats run on LocalLLMClient's parser, which keeps only the first call per tool name in one reply, and every
> round prefills the whole conversation again. A tool's output is not capped: a large one makes the oldest exchanges
> drop out of the window, or overflows it. The native tool-turn format has been checked on Qwen2.5 only. See
> [Multi-turn conversations]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf).

{: .warning }
> On MLX, calls are parsed in the format mlx-swift-lm infers from the model's `config.json` (JSON in `<tool_call>`
> tags when it infers none): a model that writes another format gets no calls. With tagged formats (JSON in
> `<tool_call>`, xmlFunction, gemma…) a call whose text does not parse is dropped, neither run nor shown. With
> Llama 3's untagged format, a `{…}` that does not parse streams as text, and text after a `{` that never closes
> is lost at the end of the reply. Every call in a reply runs, the same tool twice included, and every generated
> token counts against `maxTokens`, call text included. The tools reach the template only as `tools`, so a
> template that ignores them leaves the model unaware of them. Each reply prefills only what the prompt cache does
> not hold. Checked on Qwen3 0.6B 4-bit only. See
> [Prompt cache and tool rounds]({{ '/guide/backends' | relative_url }}#prompt-cache-and-tool-rounds-mlx).

### History Methods

```swift
// Auto-generate a title from the first message
func autoTitle(conversationID: UUID, store: ConversationStore = .shared) async throws

// Summarize and prune long conversations
func summarizeAndPrune(
    conversationID: UUID,
    keepLastN: Int = 10,
    maxContextTokens: Int = 4096,
    store: ConversationStore = .shared
) async throws
```

### Properties

```swift
var model: Model { get }                           // the loaded model
var lastGenerationStats: GenerationStats? { get }  // the last generation that returned; nil after one that threw

// Opt-in guard checked before and during every generation; nil (default) is off.
// Instances from ModelManager without tools are shared per model and sampling setting, so this applies to every
// caller of that cached instance and not to the same GGUF at another setting; a tool-enabled instance is never
// shared.
var deviceGuard: DeviceConditions?

// Set when the last generation outgrew the MLX KV window (which drops old tokens silently);
// nil when it fit, the model does not run on MLX, its architecture ignores the window (for example
// Qwen3.5 text, Gemma 3/4 and LFM2 keep their own caches, so nothing was dropped),
// or the last generation threw.
var lastContextOverflow: ContextWindowOverflow? { get }

// The KV window the loaded model got on this device: llama.cpp's n_ctx for GGUF (chosen at load from free
// memory), the rotating cache's size for MLX; nil before a load and for remote models. Prompt, reasoning
// budget and answer share it.
var contextWindow: Int? { get }

// What the loaded backend runs with; nil before a load, after an unload, and for layer streaming and remote models
var runtimeReport: BackendRuntimeReport? { get }
```

### Runtime report

What a benchmark or report records next to its results. A `nil` field means the backend did not say.

```swift
public struct BackendRuntimeReport: Sendable, Hashable {
    let backend: String                    // BackendKind raw value
    var contextWindow, batch, microBatch, threads, prefillStep, topK, repeatLastN: Int?
    var gpuLayers: String?                 // "0" on the simulator; "default" leaves llama.cpp's own value
    var expertsOnCPU: Bool?
    var expertCacheBytes: Int?             // requested; this and the next three are nil without an expert cache
    var expertCacheReads: String?          // ExpertCacheOptions.ReadMode raw value
    var expertCacheAllocatedBytes: Int?    // from llama.cpp's log; nil when unconfirmed, 0 when the load ignored it
    var expertCacheInDecodeGraph: Bool?    // from the log too; not proof of use (see ExpertCacheUse)
    var flashAttention, kvCacheType, speculative: String?
    var temperature, topP, minP, typicalP, repeatPenalty: Double?
    var seed: String?                      // "random" when the engine draws one per reply
    var chatTemplateSource: String?        // "gguf", "tokenizerConfig" or "fallback"
    var chatTemplateSHA256: String?        // first 16 hex digits
    var engineFeatures: String?            // llama_print_system_info()
    var engineBinaryUUID: String?          // Mach-O UUID of the loaded engine image
    init(backend: String)
    static func shortHash(_ text: String) -> String   // first 16 hex digits of the SHA-256
}

public struct DeviceIdentity: Sendable, Hashable {     // never the device's name
    let osName: String; let osVersion: String; let osBuild: String?
    let modelIdentifier: String?           // "iPhone18,2"; on the simulator the simulated device's
    let chip: String?                      // macOS only
    let physicalMemoryBytes: Int; let gpuWorkingSetBytes: Int?
    static let current: DeviceIdentity
    init(osName: String, osVersion: String, osBuild: String?, modelIdentifier: String?, chip: String?,
         physicalMemoryBytes: Int, gpuWorkingSetBytes: Int?)
    static func modelIdentifier(simulatorModel: String?, machine: String?, hardwareModel: String?, isMac: Bool) -> String?
    static func osBuild(simulatorBuild: String?, kernelBuild: String?) -> String?
    static func versionText(_ version: OperatingSystemVersion) -> String   // major.minor.patch
}
```

### Generation Stats

Token counts and timings of the last generation, labelled with where they come from. Read them after `chat`
returns or a stream finishes:

```swift
for try await delta in llm.stream("Summarize this in one line.") { print(delta, terminator: "") }
if let stats = llm.lastGenerationStats {
    print(stats.source.label, stats.timeToFirstToken, stats.decodeTokensPerSecond ?? 0)
}
```

```swift
public struct GenerationStats: Sendable, Hashable {
    public enum Provenance: String, Sendable, Hashable, CaseIterable {
        case runtime    // exact token counts (MLX); prefill and decode timed by Tonamox
        case measured   // Tonamox's clock around the stream; output counted per piece; prompt estimated
        case estimated  // counts from text length (UTF-8 bytes ÷ 4)
        var label: String
    }
    let backend: BackendKind
    let source: Provenance
    let promptTokens: Int              // MLX: the whole prompt; llama.cpp: only the part prefilled; exact only for .runtime
    let generatedTokens: Int           // stop token excluded
    let promptTime: TimeInterval       // prefill through the first token; equals timeToFirstToken unless .runtime
    let timeToFirstToken: TimeInterval // from when the backend starts the request; includes template + tokenization
    let decodeTime: TimeInterval       // first generated token to last
    let cachedPromptTokens: Int?       // prompt tokens taken from the KV cache; nil when unknown
    let cachedPromptBytes: Int?        // llama.cpp only: prompt bytes the KV cache already held
    let decodeIntervals: DecodeIntervalStats? // inter-token intervals; nil for .estimated
    var evaluatedPromptTokens: Int      // promptTokens − (cachedPromptTokens ?? 0)
    var decodeTokensPerSecond: Double?  // (generatedTokens − 1) ÷ decodeTime; nil below two tokens
    var prefillTokensPerSecond: Double? // evaluatedPromptTokens ÷ promptTime; reused tokens never count
}
```

```swift
public struct DecodeIntervalStats: Sendable, Hashable {
    let sampleCount: Int                     // intervals timed: tokens timed − 1
    let p50Interval: TimeInterval            // median inter-token latency (ITL/TPOT), nearest rank
    let p95Interval: TimeInterval            // 95th percentile, nearest rank
    let peakTokensPerSecond: Double?         // tokens in the best 1 s window; nil when the decode lasted under 1 s
    let sustainedTokensPerSecond: Double?    // intervals ÷ their total time (= decodeTokensPerSecond unless truncated)
    let isTruncated: Bool                    // more than 4096 intervals: the stats cover the first 4096
    static func make(intervals: [TimeInterval], truncated: Bool) -> DecodeIntervalStats? // nil below two intervals
}
```

`decodeIntervals` is filled by MLX (`.runtime`, one interval per generated token; with tool rounds the replies'
intervals are joined, the gaps between rounds left out) and by llama.cpp's measured stream (`.measured`, one interval
per streamed piece, timed when the decoder produced it rather than when the main actor handled it). It is `nil` for `.estimated` stats, where pieces are not tokens, and for remote and Apple
Intelligence generations. The buffer is bounded at 4096 intervals per generation.

The init's `cachedPromptTokens`, `cachedPromptBytes` and `decodeIntervals` parameters default to `nil`. Prompt-cache reuse per backend:

| Backend | `cachedPromptTokens` | `cachedPromptBytes` |
|---|---|---|
| `MLXBackend` | exact (the last reply's, with tool rounds) | `nil` |
| `LlamaCppBackend` / `LayerStreamingBackend` | `0` after a full prefill; `nil` when part of the prompt was reused: LocalLLMClient exposes no token count. With tools, the last round's | exact UTF-8 bytes reused (`0` after a full prefill). With tools, the last round's |
| llama.cpp tool formats that run on LocalLLMClient's `LlamaClient`, Apple Intelligence, remote | `nil` | `nil` |

With tool rounds `prefillTokensPerSecond` is low: it divides the last reply's prefilled tokens by a longer time
(MLX: every reply's prefill summed; llama.cpp: the first round's time to first token). The benchmark runs no tools.

| Backend | `source` | Prompt tokens | Output tokens | Durations |
|---|---|---|---|---|
| `MLXBackend` | `.runtime` | exact, the whole prompt | exact | Tonamox's clock around mlx-swift-lm's token iterator. On a prompt-cache hit `promptTime` covers only the tokens prefilled (`cachedPromptTokens` says how many were reused); a tool turn sums prefill and decode over its replies and counts the last reply's prompt |
| `LlamaCppBackend`, no tools; constrained calls | `.measured` | estimated from the text prefilled: the rendered prompt, or only its new part when the KV cache was reused | one per streamed piece (one per sampled token in LocalLLMClient 0.5.0) | Tonamox's clock |
| `LlamaCppBackend` / `LayerStreamingBackend` with tools | `.estimated` | estimated from the text the last round prefilled, as above | estimated | Tonamox's clock |
| `LayerStreamingBackend`, no tools | `.measured` | estimated from the text prefilled, as above | one per streamed piece | Tonamox's clock |
| Remote (`HybridEscalator`) | — | — | — | no stats; provider-reported usage is in `HybridEscalator.Result.usage` |

LocalLLMClient 0.5.0 exposes no tokenizer or prompt count, so llama.cpp prompt counts stay estimates. A constrained
call's clock starts after its dedicated client loads. `InferenceBackend` gained `var lastGenerationStats:
GenerationStats? { get }`, `var lastContextOverflow: ContextWindowOverflow? { get }` and `var contextWindow: Int?
{ get }`, each with a public protocol-extension default of `nil`. It also requires `generate(prompt:systemPrompt:maxTokens:constraint:onToken:)`
with no default, so a conformer written before constrained generation must add it; throwing
`GenerationConstraintError.unsupportedBackend` is enough. No public API accepts a custom backend.

Loaded state is queried on `ModelManager`, not on `Tonamox`:

```swift
// Whether a model's weights are currently held in memory.
ModelManager.shared.isLoaded(_ model: Model) -> Bool
// Whether they are held at this sampling: any valid one for a GGUF, the same one for MLX. The expert placement is not
// compared: load(_:temperature:topP:experts:) reuses the weights only at the placement they were loaded with.
ModelManager.shared.isLoaded(_ model: Model, temperature: Float?, topP: Float? = nil) -> Bool
```

### Engine benchmark

`EngineBenchmark` runs the same workloads through several engines, one at a time, and reports which is fastest
on this device. `tonamox bench` is its command-line front end, and TonamoxExample's **Compare engines** screen
(Chat's model sheet) a SwiftUI one.

```swift
let statuses = await LocalProviderDetector.detectAll()
var candidates: [BenchmarkCandidate] = [.inProcess(.qwen35_4b)]
if let server = statuses.first(where: \.isAvailable), let model = server.models.first(where: \.runsLocally) {
    candidates.append(.server(server, model: model))
}
let benchmark = EngineBenchmark(candidates: candidates, workloads: BenchmarkWorkload.all,
                                settings: BenchmarkSettings(measuredRuns: 3, temperature: 0))
let report = await benchmark.run { event in
    if case .running(let progress) = event { print(progress.summary) }  // "Ollama (2/2) · chat · run 1/3"
}
print(report.fastestDecode(in: "chat")?.label ?? "no result", report.modelsDiffer(in: "chat"))
```

- **Candidates.** `.inProcess(_ model:)` has `ModelManager` load an instance of its own: weights not on disk are
  downloaded and the memory budget applies, as in `ModelManager.load(_:tools:temperature:topP:experts:onProgress:)`, but
  the instance never comes from or goes into the cache. `BenchmarkCandidate(label:weights:load:)` takes any loader
  that returns a `Tonamox` for the benchmark's temperature. `.server(_:model:)` uses
  `OpenAICompatibleProvider.from(_:)`; `BenchmarkCandidate(label:weights:provider:modelID:kind:)` takes any
  `RemoteLLMProvider`. `weights` (`BenchmarkModelIdentity`: name, format, quantization) is what
  `modelsDiffer(in:)` compares.
- **Fairness.** Candidates never overlap. An in-process model is released with `ModelManager.release(_:)` after its
  last run, before the next candidate loads. `.inProcess(_:)` never reuses or releases an instance the app holds,
  though `ModelManager` may evict the app's models to make room, as for any load. Each workload runs
  `warmUpRuns` warm-up runs (default 1), kept in `BenchmarkWorkloadResult.warmUpRuns` but left out of its metrics,
  then `measuredRuns` (default 3). Every run's system prompt starts with a run marker
  (`BenchmarkReport.runMarkerFormat`, `[run {slot} {workload} {nonce}]` and a newline, with the candidate's
  `runMarkerNonce`) unique among the candidate's runs and shared by the same run of every candidate, so outputs stay
  comparable and prompt caches share at most the chat template's opening. Every candidate gets the same prompts,
  temperature and token budget (`maxTokensOverride` replaces the workloads' own).
- **Prompt-cache reuse.** `BenchmarkWorkload.conversation` (opt-in, not in `BenchmarkWorkload.all`) has two
  `followUps`: each run sends three turns on one marker, every turn with the conversation so far (in process through
  the multi-turn path, servers with one request per turn and the earlier answers without their reasoning). The
  opening turn is the `BenchmarkRun` itself and its later turns are `BenchmarkRun.followUps`.
  `BenchmarkRun.cachedPromptTokens` and `cachedPromptBytes` carry `GenerationStats`' figures in process; a server
  run's `cachedPromptTokens` is its `prompt_tokens_details.cached_tokens` (`TokenUsage.cachedInputTokens`) when sent.
  `BenchmarkWorkloadResult.cachedPromptTokens` / `cachedPromptBytes` summarize the runs that know them, and
  `followUpTurns` holds one `BenchmarkTurnSummary` per later turn (`turn`, time to first token, prefill tok/s and
  both cache metrics); the result's other metrics cover the opening turn only.
- **Results.** `BenchmarkReport` (`hasMeasuredRuns`) → `BenchmarkCandidateResult` (`loadSeconds`, a download
  included; `coldTimeToFirstToken`, `loadSeconds` plus the first run's time to first token, or for a server that
  first run's alone; `loadError`; `memoryBeforeLoad` and `peakMemory`) → `BenchmarkWorkloadResult` (`BenchmarkMetric`
  median / minimum / maximum of the measured runs' time to first token, prefill and decode tok/s, token counts and
  cached prompt tokens and bytes;
  `warmUpRuns`; `source`, the least exact provenance; `peakMemory` during the measured runs; `failure`;
  `agreement`) → `BenchmarkRun`. In-process runs report `lastGenerationStats`. Server runs are timed client-side
  (`BenchmarkTiming.clientSide`): first non-empty delta, then the last, reasoning deltas (`RemoteEvent.reasoning`)
  included; counts come from the server's usage (`.runtime`) or from text length (`.estimated`). A server run's
  `output` starts with its reasoning inside `<think>…</think>`, as an in-process engine streams it.
  `OutputAgreement` compares each first measured output with the first candidate that produced one, ignoring
  whitespace around the `<think>` tags and an empty block: `.exact`, `.partial(commonPrefixRatio:)`, or
  `.notApplicable` above temperature 0. `promptTruncationSuspects(in:)` lists candidates whose exact (`.runtime`)
  prompt count is under 70 % of the largest exact one.
- **Comparing engines.** Time to first token is the cross-engine figure. `hasExactPrefill(in:)` is `true` only for
  an in-process MLX model, which times prefill itself; elsewhere prefill tok/s is prompt tokens over the time to
  first token (llama.cpp in process: an estimated count; servers: client-side, HTTP included). Prefill tok/s counts
  `evaluatedPromptTokens` only, so tokens reused from a prompt cache never inflate it. `BenchmarkMemory`
  holds `footprintBytes` (`phys_footprint`) and `residentBytes` (`resident_size`) of this process, servers not
  measured. Neither includes all of the weights: on an M1 Pro a 15.2 GB GGUF grew footprint by 0.77 GB and resident
  by 2.96 GB, and which one counts MLX's Metal buffers has not been measured, so neither figure alone compares the
  two engines.
- **JSON.** The report is `Codable`. `OutputAgreement` encodes as `{"kind": "partial", "commonPrefixRatio": 0.82}`
  (`kind`: `reference`, `exact`, `partial`, `notApplicable`, `unavailable`), and a `BenchmarkRun` also encodes its
  `decodeTokensPerSecond` and `prefillTokensPerSecond`, which decoding recomputes; unknown cache figures and empty
  `followUps` are left out. `BenchmarkReport.formatVersion` is `2`; a report without it (written before the cache
  figures) decodes as `1`, with every cache figure `nil`, no `followUpTurns` and workloads without `followUps`.
- **Failures and cancellation.** `run` never throws: a failed load or run is stored in the report and the next
  workload or candidate goes on. Cancelling the task stops the stream in flight and returns the partial report with
  `wasCancelled`. It also cancels an in-process model's load: an MLX download stops between files, while a GGUF download
  and a load that cannot stop partway finish, and the model is released without running.

---

## ModelManager

Shared singleton for loading and caching models. Preferred over direct `Tonamox` factory calls — prevents redundant downloads and handles memory pressure.
Guide: [Memory Management]({{ '/guide/memory' | relative_url }}).

```swift
@MainActor
public final class ModelManager: ObservableObject
```

### Loading

```swift
// Load a model — returns the cached instance if already loaded with the same sampling; a loaded GGUF is not loaded
// again for another one
// For GGUF models, downloads the file from HuggingFace first
func load(
    _ model: Model,
    tools: [any LLMTool] = [],            // GGUF or MLX text models; instances with tools are never cached
    temperature: Float? = nil,            // nil: backend default; 0 is greedy
    topP: Float? = nil,                   // nil: backend default; 0 < topP <= 1
    experts: GGUFExpertPlacement = .automatic,  // GGUF MoE: routed experts mapped from the file when only the rest fits
    onProgress: (@MainActor (String) -> Void)? = nil
) async throws -> Tonamox

public enum GGUFExpertPlacement: Sendable, Hashable {
    case automatic                        // .cpu when ModelCompatibility.expertOffload is set, else .gpu
    case gpu                              // the routing before expert offload: full load or layer streaming
    case cpu                              // every routed-expert tensor on the CPU (llama.cpp --cpu-moe)
    case cpuFirstLayers(Int)              // the first n blocks' experts on the CPU (--n-cpu-moe n)
}

// llama.cpp's experimental cache of a GGUF MoE's CPU experts in GPU memory; off unless the model asks for it
public struct ExpertCacheOptions: Sendable, Hashable, Codable {
    public enum ReadMode: String { case automatic, mapped, direct }
    public init?(bytes: Int, reads: ReadMode = .automatic)   // nil when bytes <= 0
    let bytes: Int; let reads: ReadMode
}
extension Model {
    var expertCache: ExpertCacheOptions?  // read-only; nil = off
    func withExpertCache(_ options: ExpertCacheOptions?) -> Model
    func acceptsExpertCache() -> Bool     // reads the file's header on every call
}
public struct ExpertCacheUse: Sendable, Hashable, Codable {   // read from llama.cpp's log once the model is freed
    enum Outcome: String { case noData, unconfirmed, notUsed, used }
    struct Lookups { var hits: Int; var misses: Int; var uploadedBytes: Int; var hitRate: Double }  // read-only
    static func last(for model: Model) -> ExpertCacheUse?   // the model's last load with a cache
    let modelID: String; let options: ExpertCacheOptions
    var recordedAt: Date; var result: Outcome               // these and the rest are read-only
    var decodeLookups: Lookups?           // micro-batches of up to 8 tokens: the reply
    var promptLookups: Lookups?           // larger ones; never add them to decodeLookups
    var directReadBytes: Int?             // nil without a direct reader
    var directReadsFailed: Bool; var uncachedLayers: Int
}
public enum ExpertCacheTrace {            // a diagnostic: it slows every token, so never measure speed with it on
    static var file: URL?                 // where the next load with a cache writes the experts looked up; nil = off
}
public enum ExpertCacheError { case tooLarge(requestedBytes: Int),
                               unsupported(architecture: String),   // no architecture today
                               unavailableHere, toolFormat, engineRefused(detail: String?) }

public enum ModelConfigurationError: LocalizedError, Equatable, Sendable {
    case toolsUnsupported(BackendKind)    // tools with an MLX vision or document model
    case invalidTemperature(Float)        // negative, infinite or NaN
    case invalidTopP(Float)               // outside 0 < topP <= 1, or NaN
}

// Separate from TonamoxError so exhaustive switches over it keep compiling.
public struct IncompatibleGGUFError: LocalizedError, Equatable, Sendable {
    let filename: String
    let blockers: [CompatibilityFinding]  // gguf.architecture, read from the file's header
    let underlyingMessage: String         // LocalLLMClient's "Failed to load model from file"
}

// A GGUF on an iPhone or iPad whose chip is older than the A13 (no ARM dot-product instruction).
// Thrown before a download or a load; a type of its own for the same reason.
public struct UnsupportedGGUFChipError: LocalizedError, Equatable, Sendable {
    init()
}
```

`load` checks `tools` and the sampling values first and throws `ModelConfigurationError` before
downloading anything. `temperature` and `topP` hold for the instance's lifetime. `nil` keeps the backend default (GGUF
0.7 / 0.95; MLX 0.7 for text, 0.1 for vision, 0 for OCR, top-p off). Each model and setting is its own cached
instance. The GGUF instances of a model share one load with its context and KV cache and take turns on it; an MLX
model is loaded once per setting. See
[Sampling]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p).

Before downloading, `load` throws `UnsupportedGGUFChipError` for a GGUF when `HardwareProfile.runsGGUF` is `false`, and
`TonamoxError.modelTooLarge` when `HardwareAnalyzer` rates the model `.tooLarge` on its own or, on iOS, iPadOS and
visionOS, when only layer streaming would run it ([Fit Levels]({{ '/guide/models' | relative_url }}#fit-levels)). It
keeps at most `memoryBudget` models loaded (a GGUF counts once at any number of settings, an MLX model once per setting)
and evicts the least recently used to make room. On iOS, where `HardwareProfile.current()` reports the app's memory
limit, it also evicts least-recently-used models until the new one is neither `.tooLarge` nor limited to layer streaming
beside the ones that stay ([Memory Management]({{ '/guide/memory' | relative_url }})).

When llama.cpp fails to load a GGUF whose header the `gguf.architecture` rule blocks (other
than "not a chat model"), `load` throws `IncompatibleGGUFError` instead of LocalLLMClient's `LLMError.failedToLoad`,
as do the `Tonamox` factories; `EngineBenchmark` stores its message in `loadError`. The blocker comes from the header
alone, not from llama.cpp's own reason ([details]({{ '/guide/models' | relative_url }}#what-it-checks)).

{: .warning }
> `tools` run on GGUF models and MLX text models. With an MLX vision or document model, or any MLX model in the iOS
> Simulator, `load` throws `ModelConfigurationError.toolsUnsupported(.mlx)`. An MLX instance with tools runs on the
> weights of a cached instance of the same model when there is one, instead of loading them again; the two generate
> one at a time, and the weights stay in memory until both are released.

### State Observation

```swift
@Published private(set) var states: [Model: ModelLoadState]

func state(for model: Model) -> ModelLoadState

public enum ModelLoadState: Equatable {
    case idle
    case downloading(progress: String)   // human-readable progress text
    case loading
    case ready
    case failed(String)

    var isActive: Bool { get }           // .downloading or .loading
}
```

`ModelLoadingOverlay(model:)` is a SwiftUI view that shows a spinner and the progress text while that
model's state `isActive`, and nothing otherwise.

The state is per model, not per sampling setting. While a loaded model loads again (an MLX model at another
temperature or top-p, a GGUF with another expert placement), the state reports that load, and it returns to `.ready`
when that load fails or is cancelled (`cancelLoad` included) as long as another setting of the model is still cached.

### Backend Query

```swift
// Which backend will be used for a model on the current device
func recommendedBackend(for model: Model) -> BackendKind

public enum BackendKind: String, Sendable {
    case mlx
    case llamaCpp
    case layerStreaming
    case remote   // cloud, or the user's own llama-server / Ollama / Magnitude
    case hybrid   // local backend that can escalate single requests
}
// recommendedBackend(for:) returns only .mlx, .llamaCpp or, on a Mac, .layerStreaming.
```

`BackendRouter.recommendedBackend(for:profile:platform:)` answers the same for another profile or system;
`platform` is a `TargetOS`, `.current` by default. Where layer streaming is off (iOS, iPadOS, visionOS) it returns
`.llamaCpp` for a GGUF that only that tier would run. It never reports a refusal: check
`HardwareAnalyzer.assess(model).fitLevel.on(.current).isRunnable`.

### Eviction

```swift
func evict(_ model: Model)               // every sampling setting the model is loaded with
func evictAll()
func evictAllButMostRecent()             // also runs on every memory pressure signal or memory warning
func release(_ instance: Tonamox)        // unloads one instance; a GGUF stays loaded while one at another sampling holds it
func holds(_ instance: Tonamox) -> Bool  // the cache still serves this instance: false once evicted or released, also
                                         // when its model was loaded again since, and for an instance the caller owns
private(set) var memoryBudget: Int       // max models kept loaded (1–4; a GGUF counts once at any sampling, MLX once
                                         // per setting), sized once from available memory

// Evict like evictAll() / evictAllButMostRecent(), then wait until the evicted models' memory is freed
@discardableResult func evictAllAndWait(timeout: Duration = .seconds(10)) async -> ModelRelease
@discardableResult func evictAllButMostRecentAndWait(timeout: Duration = .seconds(10)) async -> ModelRelease
// evictAllAndWait() that also cancels the loads in progress and waits for them to end; use it when the app is backgrounded
@discardableResult func cancelLoadsAndEvictAllAndWait(timeout: Duration = .seconds(10)) async -> ModelRelease

// What cancelLoadsAndEvictAllAndWait() would wait for; `states` reads .idle for both a cancelled load and an evicted model
var hasRunningLoads: Bool                // a load without tools that has not ended, cancelled ones included
var hasInstancesInMemory: Bool           // a cached instance, or an unloaded one whose memory is not free yet

public enum ModelRelease: Sendable, Equatable {
    case released    // nothing of the evicted models is left in memory
    case timedOut    // a decode still held one when the wait ran out; it is freed when that decode ends
    case cancelled   // the waiting task was cancelled; the release goes on in the background
}
```

The synchronous `evict…` calls return before the memory is free: a GGUF engine is freed once no decode holds it (a
stream cut or cancelled mid-decode can leave its decode finishing in the background, and with tools LocalLLMClient's
decode runs to the end of generation or of the context), and an MLX container while a generation still runs on it.
Call `evictAllAndWait(timeout:)` before loading a different model in its place, so the two never overlap in memory;
the wait shares one deadline across every evicted instance and polls every millisecond. It also waits for the
dedicated client of a cancelled JSON or grammar call. On MLX a release that completes also calls
`MLX.Memory.clearCache()`; a tool instance that shares the weights (see `load(_:tools:…)`) keeps them until it is
released too, so the wait reports `.timedOut`. In-flight loads are cancelled only by
`cancelLoadsAndEvictAllAndWait(timeout:)`. A model evicted earlier, by any `evict…` call
or `release(_:)`, that is still in memory counts in the next wait. `InferenceBackend` gained
`func awaitRelease(timeout: Duration) async -> ModelRelease` (default `.released`, for backends that free everything
in `unload()`), `var hasUnreleasedModels: Bool` (default `false`; implement both) and an extension method
`unloadAndAwaitRelease(timeout:)`.

### Memory pressure

```swift
var memoryPressurePolicy: MemoryPressurePolicy                // default .keepMostRecent
weak var memoryPressureHost: (any MemoryPressureHost)?
// Runs the system's own handler by hand and returns when its release has ended
@discardableResult func respondToMemoryPressure(_ level: MemoryPressureLevel) async -> MemoryPressureEvent

public enum MemoryPressureLevel: String, Sendable, Codable { case warning, critical }

public enum MemoryPressurePolicy: Sendable {
    case keepMostRecent      // the most recently used model stays loaded, whatever the level
    case releaseLastModel    // critical: stop and unload everything; warning: unload a model with an expert cache
}

public struct MemoryPressureEvent: Sendable, Identifiable, Equatable {
    enum Signal: String { case pressureSource, appWarning, manual }
    enum Reaction: String { case none, releaseAfterReplies, stopAndRelease }
    let id: UUID; let startedAt: Date
    let origin: Signal                 // the first signal's
    var level: MemoryPressureLevel     // the highest so far
    var planned: Reaction              // the event's so far, about the last model; .none still evicts the older ones
    var current: Reaction              // what the newest signal sets off; .none for a repeated one
    var signalCount: Int
    var expertCacheModelIDs: [String]  // Model.id, loaded or loading with an expert cache
}

public enum MemoryPressurePhase: Sendable, Equatable {
    case began, escalated, repeated, releasing
    case released(ModelRelease)
    case releaseSkipped      // the replies ended with the model already gone or the policy changed: nothing unloaded
}

@MainActor public protocol MemoryPressureHost: AnyObject {
    func memoryPressure(_ event: MemoryPressureEvent, _ phase: MemoryPressurePhase)          // default: nothing
    func afterReplies(_ release: @escaping @MainActor () async -> Void) async                // default: waits until idle
}
```

An event lasts 30 seconds from its first signal: later signals join it, and a critical one still acts after a warning,
as does a warning that finds an expert cache loaded since. A model loaded with tools belongs to the caller: its
generation is stopped, but the app must release it itself, for example from its `MemoryPressureHost`.
A manual call is always a new event, except while a stop-and-release runs, which it joins. The host is told before
anything is stopped. `afterReplies(_:)` must call `release` once no reply uses the models; override it when your app
queues its own turns. Guide: [Memory Pressure Response]({{ '/guide/memory' | relative_url }}#memory-pressure-response).

### GGUF Download Progress

```swift
// Detailed download progress for GGUF models
let ggufDownloader: GGUFModelDownloader

func cancelLoad(_ model: Model)          // also cancels the GGUF download
func pauseDownload()
func resumeDownload()
var isDownloadPaused: Bool { get }
var isDownloading: Bool { get }          // false while paused

// GGUFModelDownloader published properties (read-only):
@Published private(set) var progress: Double           // 0.0–1.0
@Published private(set) var downloadedBytes: Int64
@Published private(set) var totalBytes: Int64
@Published private(set) var isDownloading: Bool
@Published private(set) var isPaused: Bool
@Published private(set) var error: String?
```

---

## ConversationStore

SQLite-backed store for persistent chat history. Actor-isolated.
Guide: [Conversations & History]({{ '/guide/conversations' | relative_url }}).

The default store (`shared`, or `directory: nil`) is in the App Group's container once
`TonamoxSharedStorage.configure(appGroup:)` applied one, and copies the app's private history in once (see
[TonamoxSharedStorage](#tonamoxsharedstorage)). Connections wait up to 3 s for another connection's lock
(`busy_timeout`). While an App Group app is in the background (iOS), each call opens the database, runs inside its own
background task and closes it again; the default store also closes its idle connection on entering the background.
Every write posts `TonamoxSharedStorage.didChangeNotification` with `.conversations`.

```swift
public actor ConversationStore
static let shared: ConversationStore
```

### Conversations

```swift
func createConversation(model: Model, title: String = "New conversation") async throws -> Conversation
func allConversations() async throws -> [Conversation]
func conversation(id: UUID) async throws -> Conversation?
func updateTitle(_ title: String, for id: UUID) async throws
func deleteConversation(id: UUID) async throws
```

### Messages

```swift
init(directory: URL? = nil)                   // nil = <Application Support>/AuraLocal/conversations.sqlite, in the
                                              // App Group's container once one is configured
// Optional: every call opens the database when needed. On a store from an earlier version it replaces the
// full-text triggers and rebuilds the search index once.
func open() async throws
func close() async
@discardableResult func appendTurn(_ turn: Turn) async throws -> Turn
func deleteTurn(id: UUID) async throws
func turns(for conversationID: UUID) async throws -> [Turn]   // oldest first; insertion order within one millisecond
func contextWindow(for conversationID: UUID, maxTokens: Int = 2048) async throws -> [Turn]  // system turns + newest that fit
func pruneAndSummarize(conversationID: UUID, keepLastN: Int = 10, summary: String) async throws
func stats(for conversationID: UUID) async throws -> ConversationStats  // turnCount, totalTokenEstimate, oldestTurn, newestTurn
func search(_ query: String, limit: Int = 20) async throws -> [Turn]
func searchAgentMemory(_ query: String, limit: Int = 8) async throws -> [Turn]   // "AgentCrew:" conversations only
```

`search` and `searchAgentMemory` return turns containing any of the query's words, best match first (FTS5); each
word is quoted, so FTS5 operators in the query are plain text. `deleteTurn`, `deleteConversation` and
`pruneAndSummarize` remove the turns from the index too. Earlier versions left deleted turns in it, so a search
could return a later turn in their place or end early; opening such a store repairs the index. A read that returns
rows (`search`, `searchAgentMemory`, `turns(for:)`, `contextWindow`, `allConversations`, `conversation(id:)`) and
fails part-way throws `StoreError.sqliteError` instead of returning the rows read so far.

### Types

```swift
public struct Conversation: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    var title: String
    let model: String          // Model.rawValue
    let createdAt: Date
    var updatedAt: Date
    var turnCount: Int
}

public struct Turn: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let conversationID: UUID
    let role: Role          // .user / .assistant / .system
    let content: String
    let createdAt: Date
    let tokenEstimate: Int

    init(id: UUID = UUID(), conversationID: UUID, role: Role, content: String,
         createdAt: Date = Date(), tokenEstimate: Int? = nil)   // nil = about 4 characters per token, more in Korean and Chinese

    public enum Role: String, Codable, Sendable { case system, user, assistant }
}
```

---

## TonamoxSession

A conversation that can switch `TonamoxProfile`s mid-session; the engine is rebuilt for the new
profile. `TonamoxSession` keeps no history: each `stream` call is a single turn with no earlier
messages. `conversationID` stays the same across switches, as a key for you to store turns under
(for example in `ConversationStore`).

```swift
@MainActor
public final class TonamoxSession
init(conversationID: UUID = UUID(),
     profile: TonamoxProfile,
     makeEngine: @escaping @MainActor (TonamoxProfile) async throws -> any TonamoxProfileEngine = TonamoxSession.liveEngine) async throws

let conversationID: UUID
private(set) var profile: TonamoxProfile
var maxRepairAttempts: Int = 2     // re-prompts after a reply that breaks profile.outputSchema
var usesSchemaGrammar: Bool = true // GGUF in full, no tools: decode under a grammar built from outputSchema

func switchProfile(to newProfile: TonamoxProfile) async throws
func stream(_ prompt: String, maxTokens: Int? = nil) -> AsyncThrowingStream<String, Error>
func cancel()
var onToolEvent: (@MainActor (ToolEvent) -> Void)?    // handed to the engine when a profile with tools streams
private(set) var lastToolTurn: ToolTurnSummary?       // the last generation's; with an outputSchema, its last attempt
```

`stream` sends `profile.instructions` as the system prompt and defaults `maxTokens` to
`profile.sampling.maxTokens`. The default `makeEngine`, `TonamoxSession.liveEngine`, loads the model through
`ModelManager` with the profile's tools and `sampling.temperature` and `sampling.topP`. `init` and
`switchProfile` throw `ModelConfigurationError` for tools on an MLX vision or document model (or any MLX model in
the iOS Simulator) or an out-of-range temperature or top-p before building or tearing down an engine, whatever
`makeEngine` is. One generation runs at a time: a new
`stream` or a `switchProfile` cancels the previous one and waits for it to stop, also after `cancel()`, which returns without
waiting. A `stream` or `switchProfile` called while a switch is rebuilding the engine waits for it,
so that stream runs on the new profile. After a switch fails to build its engine, `stream` throws
`TonamoxError.modelNotLoaded` until a later `switchProfile` succeeds.

With tools, each stream gives the engine `profile.toolLoop` and `onToolEvent` (see
[Tool calling](#tool-calling-gguf-and-mlx)); a `switchProfile` to a profile that differs only in `toolLoop` applies it
without rebuilding the engine.

### TonamoxProfile

```swift
public struct TonamoxProfile: Sendable, Identifiable, Equatable {
    let id: String
    var displayName: String
    var instructions: String            // the system prompt
    var model: Model
    var sampling: SamplingParams        // temperature + topP at load, maxTokens per turn; topK, contextOverride unused
    var tools: [any LLMTool]            // GGUF or MLX text; an MLX vision/document model throws ModelConfigurationError
    var outputSchema: OutputSchema?
    var escalation: EscalationPolicy    // default .off
    var toolLoop: ToolLoopOptions       // default: 1 round; tool errors reported to the model
}

public enum OutputSchema: Sendable, Equatable, Codable {
    case json(String)                   // a JSON Schema document
}
```

`TonamoxProfileCatalog.chat(model:)`, `.agent(model:tools:)` and `.securityReview(model:)` build the
common profiles.

### Structured output

With `outputSchema` set, `TonamoxSession` enforces the schema by **validation and repair** on every
backend. On a GGUF model loaded in full (`LlamaCppBackend`), and for a profile without tools, it also
**constrains decoding** with a GBNF grammar that Tonamox builds from the compiled schema (see
[Schema grammars](#schema-grammars) below). Elsewhere the model can write anything, and the session
checks what comes back.

1. `init` and `switchProfile` compile the schema before building an engine. A schema that does not
   compile throws `OutputSchemaError` and leaves the current profile and engine untouched. A
   `switchProfile` that fails to build the new engine has already torn the old one down; the
   session recovers on the next successful `switchProfile`.
2. `stream` appends the schema to the system prompt with an instruction to reply with a single
   JSON value, decodes under the schema grammar when it applies, buffers the whole reply, and looks
   for a conforming JSON value in it (see below).
3. A reply that breaks the schema is sent back with the original prompt and the list of
   violations, up to `maxRepairAttempts` times. Each repair is a full extra generation, under the
   grammar too.
4. The stream yields **one** element, the conforming JSON text, or finishes throwing
   `OutputSchemaError.violations(output:violations:)` for the last reply.

Without a schema, `stream` yields deltas as they are generated.

```swift
let profile = TonamoxProfile(
    id: "extract", displayName: "Extract",
    instructions: "Extract the person mentioned in the text.",
    model: .qwen35_2b_slim_text,
    sampling: .precise,
    outputSchema: .json(#"""
        {"type": "object",
         "properties": {"name": {"type": "string"}, "age": {"type": "integer", "minimum": 0}},
         "required": ["name", "age"], "additionalProperties": false}
        """#))

let session = try await TonamoxSession(profile: profile)
for try await json in session.stream("Ana turned 30 last week.") {
    print(json)   // e.g. {"name": "Ana", "age": 30}
}
```

`Tonamox.chat` and `Tonamox.stream` do not read profiles. To check their output, use the
validator directly:

```swift
public struct OutputSchemaValidator: Sendable {
    init(_ schema: OutputSchema) throws(OutputSchemaError)
    func validate(_ json: String) -> [OutputSchemaViolation]                     // empty = conforms
    func conformingJSON(in output: String) throws(OutputSchemaError) -> String  // first candidate that conforms
    static func extractJSON(from output: String) -> String?                      // first candidate that parses
}

public struct OutputSchemaViolation: Sendable, Equatable, CustomStringConvertible {
    let path: String       // JSON pointer (RFC 6901); "" is the whole value
    let message: String
}

public enum OutputSchemaError: Error, LocalizedError, Sendable, Equatable {
    case invalidSchema(String)            // not JSON (a GBNF grammar, say), or a malformed keyword value
    case unsupportedKeywords([String])    // JSON pointers into the schema
    case violations(output: String, violations: [OutputSchemaViolation])
}
```

Supported keywords:

| Keywords | Notes |
|----------|-------|
| `type` | A name or an array of names. `integer` accepts whole numbers, including `3.0` |
| `properties`, `required`, `additionalProperties` | `additionalProperties` is a boolean or a schema |
| `items`, `minItems`, `maxItems` | `items` is one schema; the tuple (array) form is rejected |
| `enum`, `const` | |
| `minLength`, `maxLength` | Counted in Unicode scalars |
| `minimum`, `maximum`, `exclusiveMinimum`, `exclusiveMaximum` | The exclusive bounds are numbers, not booleans |
| `anyOf`, `oneOf`, `allOf` | |
| `description`, `title`, `$schema`, `examples`, `default`, `$comment` | Accepted and ignored |

Any other keyword (`$ref`, `$defs`, `pattern`, `format`, `patternProperties`, `if`/`then`/`else`,
`not`, …) makes compilation throw `unsupportedKeywords`, so no constraint is skipped silently.
`true` and `false` work as schemas anywhere a schema does.

Candidates, in order: the whole reply; then, with reasoning removed (`<think>…</think>` and
`<thought>…</thought>` spans anywhere, tag names in any case, a leading block closed by a lone closing
tag, an unclosed opening tag to the end), the whole reply again,
each ```` ```json ```` (or unlabelled) fenced block, and each top-level balanced `{…}` or `[…]`.
Brackets inside strings are skipped, and values nested in one that parsed are not candidates.
`extractJSON` returns the first candidate that parses. `conformingJSON` and `TonamoxSession` take the
first that conforms and, when none does, report the violations of the first that parsed, so a
citation such as `[1]` or a draft inside a reasoning block does not hide the answer.

Parsing is strict RFC 8259: trailing commas, comments, single quotes, `NaN` and duplicate member
names make a candidate not JSON, so the text `conformingJSON` returns reads the same in any
conforming parser. Nesting deeper than 512 levels is rejected. Numbers compare as exact decimals:
`9007199254740993` does not equal `9007199254740992`, and `1e400` is a valid number.

#### Reasoning and answer

`ReasoningSplitter` separates the reasoning a model writes before its answer, for a UI that shows it
apart (TonamoxTerminal folds it into a collapsible block). It is a pure value type: feed it chunks as
they stream, or split a finished string.

```swift
public struct ReasoningSplitter: Sendable {
    enum Piece: Sendable, Equatable {
        case reasoning(String)
        case answer(String)
        case answerRetracted          // the answer so far was reasoning; it follows as .reasoning
    }
    init()
    static func split(_ text: String) -> ReasoningSplitter   // consume(text) + finish()
    mutating func consume(_ chunk: String) -> [Piece]
    mutating func finish() -> [Piece]                         // releases held bytes
    private(set) var reasoning: String                        // blocks joined by a blank line
    private(set) var answer: String
    private(set) var blockCount: Int
    private(set) var isReasoningUnterminated: Bool            // the stream ended inside a block
    private(set) var isFinished: Bool
    var hasReasoning: Bool { get }
    var isInsideReasoning: Bool { get }                       // a block is open right now
}

var splitter = ReasoningSplitter()
for try await chunk in stream { _ = splitter.consume(chunk); show(splitter.reasoning, splitter.answer) }
_ = splitter.finish()
```

Rules:

- Blocks are `<think>…</think>` and `<thought>…</thought>`; tag names ignore ASCII case, and a block
  closes only with its own name. `<thinking>`, `<thoughtful>` and `<think >` are not tags.
- Only leading blocks count: optional whitespace, then one or more blocks with optional whitespace
  between them. The first other character starts the answer, and from there no tag is special: a tag
  later in the answer or inside a code fence is answer text.
- Inside a block, an opening tag of the same name nests, and the block ends at the closing tag that
  balances it. A reasoning that mentions only `<think>` therefore never closes (fail-safe: no answer,
  rather than reasoning in the answer).
- In output that does not start with a block, the first closing tag ends a block the chat template
  opened in the prompt: the text before it becomes reasoning. Streaming has already yielded that text
  as answer, so `consume` returns `.answerRetracted` and then the text as `.reasoning`. This holds
  wherever the tag appears, inside a code fence too and after an opening tag, so an answer that merely
  mentions a closing tag loses the text before it to the reasoning.
- When the prompt itself ends with the opening tag, feed that tag before the output so it starts inside
  the block: `Tonamox.promptOpenedReasoningTag` (`String?`, `"<think>"` or `"<thought>"`) reports it
  for a loaded GGUF whose chat template does this. It is `nil` before a load and for MLX and remote
  models, which are not inspected; for those, reasoning cut off by the token limit before its closing
  tag reads as answer.
- A block that never closes makes the rest reasoning: after `finish()`, `isReasoningUnterminated` is
  true and `answer` is empty.
- Whitespace before and between blocks and before the answer is dropped (ASCII whitespace, U+00A0,
  U+200B, U+3000 and a byte order mark); block text and the end of the answer are kept as written, so
  trim the reasoning for display.
- Channel format (Inkling, Thinking Machines): a turn is a run of
  `<|message_model|><|content_thinking|>…<|end_message|>` and `<|message_model|><|content_text|>…<|end_message|>`
  parts. Leading `<|message_model|>` and `<|end_message|>` markers are skipped like whitespace;
  `<|content_thinking|>` opens a block that `<|end_message|>`, `<|content_text|>` or `<|message_model|>` ends,
  and `<|content_text|>` starts the answer. Once a reply uses these markers the answer never contains
  `<|message_model|>`, `<|content_text|>` or `<|end_message|>`; text after the last `<|end_message|>` stays
  answer (as text after any answer does), and a later `<|content_thinking|>` part is reasoning. A thinking part
  that never ends is unterminated reasoning (an answer part before it is kept, `isReasoningUnterminated` is still
  set), and a reasoning budget closes it with `<|end_message|><|message_model|><|content_text|>`. The splitter
  sees text, not tokens: markers the model copies from a quoted page split the reply the same way.
- Harmony (gpt-oss): a turn is a run of `<|channel|>NAME<|message|>…<|end|>` messages, each optionally after
  `<|start|>ROLE`. Channel `final` is the answer; any other channel (`analysis`, `commentary`, a tool call's header
  included) is reasoning, ended by `<|end|>`, `<|return|>`, `<|call|>` or the next `<|start|>`/`<|channel|>`. A
  `<|start|>` header without a channel is answer. Once a reply uses these markers the answer drops every Harmony
  marker and header; a later non-final message is reasoning again.
- Muse (Glimmer, Spark): Harmony's markers with a recipient instead of a channel,
  `<|start|>assistant to=NAME<|message|>…<|eom|>`, the turn ending in `<|eot|>`. A `<|start|>` header that reaches
  `<|message|>` without a channel and names `to=self` is reasoning; `to=commentary`, `to=user` and any other
  recipient are answer. The template's generation prompt is `<|start|>assistant`, so a reply that starts with
  whitespace and then a lowercase `to=` (llama.cpp's parser expects ` to=self`) is read as that header; one that
  never reaches `<|message|>` (` to=do list`) is answer text. Without the whitespace, or as `To=`, it is plain
  answer, so an answer that starts with "t" is never held back. Only synthetic strings are tested.
- Gemma: a leading `<|channel>` opens a block that `<channel|>` closes; the channel name `thought` right after the
  opening is not reasoning text. Text after it is a plain answer.
- A reasoning budget cannot close a Harmony, Muse or Gemma block: their markers are special tokens, and decoding them as
  text may not reproduce them, so `closingTagsOfOpenBlock` is `nil` there and such a block runs to the token limit.
  Only synthetic strings are tested; whether llama.cpp emits these markers as text is not verified.
- While streaming it holds back at most nineteen bytes, the longest proper prefix of `<|content_thinking|>`, so
  a tag or marker split across chunks never shows up as text; `finish()` releases them (a final `<` becomes
  answer). A Harmony header is held whole until its `<|message|>` names the channel, and dropped if the stream ends
  first. Any chunking gives the same result as `split`.

#### Reasoning control

GGUF instances (llama.cpp and layer streaming) and MLX text instances can switch thinking off or on, pass a
`reasoning_effort`, and cap the reasoning separately from the answer. MLX vision instances apply the switch and the
effort through the chat template and widen the reply's token limit by the budget instead of enforcing it (below). Apple Intelligence and remote
instances ignore these options (`reasoningSupport` is `.unsupported`); remote reasoning travels on
`RemoteRequest.reasoning` (`RemoteReasoning`, under Providers & targets).

```swift
public struct ReasoningOptions: Sendable, Hashable, Codable {
    enum ThinkingMode: String { case automatic, disabled, enabled }
    var thinking: ThinkingMode
    var budget: Int?                       // reasoning tokens before the block is closed; nil: no own budget
    var effort: String?                    // `reasoning_effort`; only a value in effortValues is rendered
    init(thinking: ThinkingMode = .automatic, budget: Int? = nil, effort: String? = nil)  // negative budget: 0
    static let automatic                   // template default, no budget: the behaviour before this API
    static let disabled
    static let enabled
    static func budgeted(_ tokens: Int) -> ReasoningOptions
}
public struct ReasoningCapabilities: Sendable, Hashable {
    let canDisableThinking: Bool           // rendering `enable_thinking = false` changes the prompt
    let enforcesBudget: Bool               // the backend closes a block at its budget (GGUF and MLX text models)
    let canEnableThinking: Bool            // rendering `enable_thinking = true` changes the prompt (Gemma 4)
    let effortValues: [String]             // ChatTemplateReasoning.effortValues; [] without an effort control
    let effortDefault: String?             // the value the template renders with no effort; nil when unknown
    init(canDisableThinking: Bool, enforcesBudget: Bool, canEnableThinking: Bool = false,
         effortValues: [String] = [], effortDefault: String? = nil)
    static let unsupported
}
public struct ReasoningTurn: Sendable, Hashable {
    let renderedWithoutThinking: Bool      // the template got enable_thinking = false
    let budget: Int?                       // 0 when thinking was disabled without a budget
    let reasoningTokens: Int               // pieces inside the leading block; the forced close is not counted
    let answerTokens: Int
    let wasCut: Bool                       // the budget closed the block for the model; false for budget 0
}

// On Tonamox:
var reasoning: ReasoningOptions            // default for calls without options; read when a turn starts
var reasoningSupport: ReasoningCapabilities
var lastReasoningTurn: ReasoningTurn?      // nil before a generation, after one that threw, a constrained call
func promptOpenedReasoningTag(for options: ReasoningOptions) -> String?
func generate(_ prompt: String, systemPrompt: String? = nil, maxTokens: Int = 1024,
              reasoning: ReasoningOptions? = nil, onPiece: @escaping @MainActor (String) -> Void) async throws
```

- **Thinking off.** `.disabled` renders the GGUF's chat template with `enable_thinking = false` when that changes
  the prompt (Qwen3, LFM2.5, LFM3 and others; `reasoningSupport.canDisableThinking`). The check renders one user turn
  both ways when the model loads, so a template that only names the variable, or whose default is already off, does
  not count. Nothing is added to the user's message. Without a budget of its own, any reasoning block the model
  still opens (or the prompt opens, on a template without the switch) is closed at once, as with a budget of 0, and
  `lastReasoningTurn.budget` is 0. A budget of 0 is not a cut: `wasCut` stays `false`.
- **Budget.** With `budget` set, `maxTokens` is the answer's: the reasoning may take up to `budget` tokens on top.
  When the reasoning reaches the budget still inside its block, the engine decodes
  `"\n\nConsidering the limited time by the user, I have to give the solution based on the thinking directly now.\n</think>\n\n"`
  (the block's own closing tag, one per nesting level) into the context as if the model had written it, and keeps
  decoding the answer. The sentence is the one Qwen's thinking-budget guide uses: with a bare closing tag LFM3-1.7B
  went on reasoning in the answer. The stream gets the close without the sentence (`"\n</think>\n\n"`) as one more
  piece, so a reader never sees it as the model's words. Budget 0 decodes and streams `"</think>\n\n"` alone, which
  leaves the block empty, as a template renders thinking off. The close waits for a piece that is not empty (the
  sampler holding part of a UTF-8 character) and for a half-written tag to resolve. A block the model reopens after
  the close is closed once more with the bare tag; a third block ends the reply. In a tool loop every round shares
  the one budget. The turn produces at most `maxTokens + budget + 1` pieces (`Int.max` when that overflows). Without
  a budget nothing changes: reasoning counts against `maxTokens`.
- History is trimmed to keep `maxTokens` free for the reply, plus the budget only when the prompt itself opens a
  reasoning block; a model that opens one on its own may then fill the window, which ends its reply. Under memory
  pressure layer streaming caps the answer at 256 tokens and the budget at a quarter of that cap.
- The forced close happens in Tonamox's own turn engine, token by token on the `Context`. llama.cpp b13580's
  `common/reasoning-budget` sampler is C++ in `common/` and LocalLLMClient's sampler chain does not include it, so it
  is not reachable without changing the fork. A GGUF loaded with tools whose calls are not in `<tool_call>` tags decodes
  through LocalLLMClient's `LlamaClient`, which cannot be interrupted mid-reply: there the budget is ignored, the
  whole reply is capped at `maxTokens` and reasoning is only counted (`enforcesBudget == false`). The forced decode
  does not wait for LocalLLMClient's background pause, which the fork keeps internal.
- `promptOpenedReasoningTag` follows `reasoning`; pass the call's options to `promptOpenedReasoningTag(for:)`
  before feeding a `ReasoningSplitter`: a template rendered without thinking usually closes the block itself
  (LFM3 ends the prompt with `<think></think>`).
- **Thinking on and effort.** `.enabled` renders `enable_thinking = true` when that changes the prompt
  (`canEnableThinking`; Gemma 4, whose default is off); otherwise it is the template's default. `effort` is
  rendered as `reasoning_effort` only when it is one of `effortValues`, so a value the template rejects (Inkling 2
  Mini raises on `xhigh`) never reaches it. On a template whose effort acts only with thinking on (DeepSeek-V4,
  `ChatTemplateReasoning.effortRequiresThinking`) the effort is rendered only together with `.enabled`.
- **MLX.** `reasoningSupport` reports the snapshot's template as probed at load (the `tool_use` entry of a
  list-shaped `chat_template` on an instance with tools, as swift-transformers renders it). `enable_thinking` and
  `reasoning_effort` go into `UserInput.additionalContext` under the same rules as GGUF. A text model (category
  `.text`) gets the budget enforced as on GGUF: `MLXDecodeLoop` counts pieces with the same meter, encodes the
  closing text and feeds it on the same KV cache through a new `TokenIterator`, so the prompt cache stays exact;
  thinking off on a template without the switch closes any block at once. `reasoningSupport.enforcesBudget` is
  `true` and `lastReasoningTurn` reports the turn (tool rounds share one budget). At load the generation prompt is
  rendered with the tokenizer's own template for every switch and effort the probe allows, with and without a tool,
  and `promptOpenedReasoningTag(for:)` reports the tag it ends with. A vision model (`.vision`,
  `.visionSpecialized`) closes no block: `enforcesBudget` is `false` and `budget` is added to the reply's
  limit (`maxTokens + budget + 1`) instead, only when the template can reason and the turn does not render thinking
  off (`.disabled`, or `.automatic` on an off-by-default template with no effort).
- **Source compatibility.** `ThinkingMode.enabled` is a new case on a public, non-frozen enum: an exhaustive
  `switch` over `ThinkingMode` written against the earlier two cases no longer compiles.

#### Chat template reasoning probe

`ChatTemplateReasoningProbe` reads what a chat template does with the reasoning variables without loading weights,
by rendering one user turn under each setting and comparing the prompts. Substring checks only pick the renders; a
variable named only in a `{# #}` comment yields nothing. Renders use a fixed date for `strftime_now`.

```swift
public struct ChatTemplateReasoning: Sendable, Hashable, Codable {
    enum DefaultThinking: String { case on, off, modelDecides }
    let canDisableThinking: Bool
    let canEnableThinking: Bool
    let thinkingDefault: DefaultThinking?  // nil when neither value changes the prompt
    let effortValues: [String]             // accepted values that render apart, in the order none, minimal, low,
                                           // medium, high, xhigh, max, then the template's own literals
    let effortDefault: String?             // the value whose prompt equals the one with no effort
    let effortIsFreeForm: Bool             // any string reaches the prompt (gpt-oss); values are low/medium/high
    let effortRequiresThinking: Bool       // the effort acts only with enable_thinking = true (DeepSeek-V4)
    let effortIgnoredWithTools: Bool       // every effort renders the same once a tool is listed (Hy3)
    let openedTag: String?                 // "<think>" or "<thought>" when the default prompt ends with it
    let unsupportedVariables: [String]     // thinking_budget, thinking_mode, reasoning_mode, … : reported, not driven
    static let probeVersion: Int           // 2; bumped when the rules change, so stored results are probed again
    static let none
}
public enum ChatTemplateReasoningProbe {
    static func probe(template: String, specialTokens: [String: String] = [:]) -> ChatTemplateReasoning
    static func probe(ggufAt url: URL) throws -> ChatTemplateReasoning?     // header only; nil without a template
    static func probe(mlxSnapshotAt directory: URL) -> ChatTemplateReasoning?
    static func probe(downloaded model: Model) -> ChatTemplateReasoning?    // nil when the weights are not on disk
    static func templateFile(of model: Model) -> URL?   // the GGUF, or the MLX snapshot's completion marker
    static func template(inSnapshot directory: URL) -> String?
        // chat_template.jinja, then chat_template.json, then tokenizer_config.json; a list's "default" entry
}
```

- Effort candidates that raise (`raise_exception`) are not accepted. Candidates that render the same prompt are
  folded into the first. When several candidates render like no effort at all, the template ignores them: that
  group is left out of `effortValues` and `effortDefault` is `nil`, unless the template compares
  `reasoning_effort` with one of them, which then names it (DeepSeek-V4 gives `["max"]` and no default, not
  `none`). Probe version 1 published such a group under its first candidate.
- The effort is tried with thinking undefined, then with `enable_thinking = true`; an effort that acts only under a
  variable `ReasoningOptions` does not drive (`thinking`) is reported in `unsupportedVariables`.

#### Boxed answers

`BoxedAnswer` unwraps the LaTeX `\boxed{…}` that math-tuned models write in plain chat:

```swift
public enum BoxedAnswer {
    static func display(_ text: String) -> String   // each box's content as **bold**, its own marks escaped
    static func plain(_ text: String) -> String     // the content alone, for copying
    static func containsBox(_ text: String) -> Bool
}
```

Fenced code blocks and inline code spans are untouched. Braces nest and `\{`, `\}` are literal; an unclosed box
stays as written. Inside a box `\text{}`, `\textbf{}`, `\mathrm{}` and nested boxes keep only their content. A math
wrapper holding nothing but the box (`$…$`, `$$…$$`, `\(…\)`, `\[…\]`, with spaces, tabs or line breaks around the
box) goes too; `$x = \boxed{5}$` keeps its `$`. `display` escapes `*`, `_` and backticks in the content and adds no
bold when the box already sits between the same `*` or `_` (`**\boxed{754}**` gives `**754**`). The content is trimmed
of the characters JavaScript's `\s` matches. A backtick fence line with a backtick after its marks is prose, as in
CommonMark.
The browser page's `AnswerFormat` follows the same rules, checked on the shared fixtures in
`Tests/SharedFixtures/boxed-answers.json`.

The reasoning removal in `OutputSchemaValidator`'s extraction is broader on purpose: it drops blocks
anywhere, because JSON never sits inside one. When the stripped text yields no candidate, a balanced
value of the unstripped text that itself contains a tag (`{"tag":"</think>"}`) still counts.

#### Schema grammars

For a profile with an `outputSchema` and no tools, every generation, repairs included, runs under the
schema's grammar on the dedicated client described in [Constrained Generation](#constrained-generation).
The grammar applies when the session's engine is an `Tonamox` (the default `liveEngine` returns one);
an engine of your own keeps validation only. It does not apply, and the session validates and repairs
only, when:

- the model runs on MLX or layer-streaming. Their `GenerationConstraintError.unsupportedBackend` is not
  an error here: the same attempt runs unconstrained, and the session stops asking for the grammar until
  a `switchProfile` rebuilds the engine. A grammar llama.cpp rejects (`invalidGrammar`) is handled the same
  way;
- the profile has tools, because the constrained client runs without them;
- `usesSchemaGrammar` is `false`;
- the schema admits no value (`false`, `minLength` above `maxLength`, …), so there is no grammar.

The grammar admits only JSON syntax and narrows it by what GBNF can express:

| Enforced by the grammar | Left to validation |
|-------------------------|--------------------|
| `type`, including arrays of types; `enum`, `const` | `maximum`, `exclusiveMaximum` |
| `properties`, `required`, `additionalProperties`, `items` | Any other part of `minimum` and `exclusiveMinimum` |
| `minItems`, `maxItems`, `minLength`, `maxLength` up to 64 | Those bounds above 64 |
| No minus sign under a `minimum` or `exclusiveMinimum` of 0 or more; for an integer, no `0` under an `exclusiveMinimum` of 0 or more or a `minimum` of 1 or more | `oneOf` exclusivity, `allOf` with several branches |
| `anyOf` or `oneOf` as alternatives, and a one-branch `allOf`, in a schema with no other keywords | Combinators next to other keywords |

Objects carry only their declared properties, even when `additionalProperties` allows more: required
ones first, in `required` order, then the optional ones sorted by name. That order can differ from the
one the model would write unprompted, which may cost answer quality. An object admits any members
instead when it has more than 16 properties and none required, or when its combinators name a
property it does not declare (unless `additionalProperties` is `false`). A property, `items` or
`additionalProperties` schema that a combinator next to it also constrains admits any value. A free-form
object can repeat a member name, which validation then rejects. A grammar of more than 512 rules or 64 KiB
admits any JSON value.

Numbers have no digit limit. A string admits no `\u` escape of a UTF-16 surrogate, so each character
it admits is one Unicode scalar, as `minLength` and `maxLength` count them; a character outside the
Basic Multilingual Plane is written as UTF-8.

Each constrained generation builds a dedicated llama.cpp client and samples the grammar over the whole
vocabulary; [Schema grammars]({{ '/guide/backends' | relative_url }}#schema-grammars) in the backends guide
has measured costs. A reasoning model cannot open a `<think>` block under the grammar; set
`usesSchemaGrammar = false` for one that needs it.

{: .warning }
> Validation checks shape, not truth: a conforming reply can still hold wrong values. A small model
> that keeps breaking the schema costs up to `1 + maxRepairAttempts` generations per `stream` call.

---

## HardwareAnalyzer

Assesses whether a catalog `Model` fits this device's memory. All methods are synchronous.
Guide: [Hardware Compatibility Check]({{ '/guide/models' | relative_url }}#hardware-compatibility-check).
For an arbitrary Hugging Face repo, use [`ModelCompatibilityChecker`](#modelcompatibilitychecker).

```swift
public enum HardwareAnalyzer   // namespace for static assessment methods
```

### Assessment

```swift
// Assess a model against the current device
static func assess(
    _ model: Model,
    profile: HardwareProfile = .current()
) -> ModelCompatibility

public struct HardwareProfile: Sendable {
    let totalMemoryGB: Double
    let availableMemoryGB: Double        // what a model may fill; from current(): iOS = memoryLimitBytes(),
                                         // macOS = reclaimable memory; 60% of RAM when the OS cannot tell
    let deviceName: String
    let memoryBandwidthGBs: Double?      // nil on iOS and for unrecognised chips
    let runsGGUF: Bool                   // false on an iPhone or iPad chip before the A13; the init's default is true

    static func current() -> HardwareProfile

    /// Bytes the process may still allocate, or nil when the OS cannot tell.
    /// iOS returns nil exactly when the process is at or over its jetsam limit —
    /// safety-critical callers must treat nil as danger, never as "plenty free".
    static func availableMemoryBytes() -> Int?

    /// iOS: the app's memory limit, os_proc_available_memory() + phys_footprint, capped at 74% of RAM.
    /// Does not shrink while a model is loaded. nil when iOS reports unknown, and on macOS.
    static func memoryLimitBytes() -> Int?
}

// One reading; a figure the system does not give is nil. wiredBytes and freeBytes are the whole device's.
public struct SystemMemoryReading: Sendable, Equatable {
    let footprintBytes: Int?             // the app's phys_footprint
    let availableBytes: Int?             // HardwareProfile.availableMemoryBytes()
    let wiredBytes: Int?
    let freeBytes: Int?
    static func current() -> SystemMemoryReading
}

// This process since it started. Subtract two readings.
public struct ProcessUsage: Sendable, Equatable {
    let cpuSeconds: Double
    let mappedPageIns: Int?              // pages of mapped files read from storage; nil while the count is 0.
                                         // Uncached reads (StorageReadMethod.uncached, direct expert reads) are left out
    static func current() -> ProcessUsage?
}

public enum FilePages {                  // the file is only opened for reading
    static func residentBytes(of file: URL) -> Int?       // how much of it is in memory; nil when unknown
    static func drop(_ file: URL) -> Bool                 // asks the system to let go; read residentBytes afterwards
}

public enum StorageReadMethod: String { case fault, readAhead, uncached }
public enum StorageReader {
    // Reads each piece once. nil: the file cannot be read, a piece is outside it or not page-aligned, or cancelled.
    static func read(_ file: URL, offsets: [Int], pieceBytes: Int, method: StorageReadMethod,
                     threads: Int) async -> Pass?
    struct Pass { let bytes: Int; let seconds: Double; let cpuSeconds: Double?; let pageInsCounted: Int?
                  let residentBytesBefore: Int?; let failedPieces: Int; let checksum: Int }
}

public struct ModelCompatibility: Sendable {
    let model: Model
    let fitLevel: ModelFitLevel
    let requiredMemoryGB: Double
    let availableMemoryGB: Double
    let estimatedDecodeTokensPerSecond: Double?  // nil when chip bandwidth is unknown; see Benchmarks › Speed estimate.
                                                 // For a mixture of experts, the low end of the range below
    let estimatedDecodeTokensPerSecondRange: ClosedRange<Double>?  // mixture of experts only; nil for dense
    let expertOffload: ExpertOffloadPlan?        // GGUF MoE that fits only with expert offload; fitLevel is .marginal
    var needsNewerChip: Bool                     // read-only; a GGUF and runsGGUF is false: fitLevel is .tooLarge
                                                 // whatever its size, and verdict says "Needs a newer chip"
    var utilizationPercent: Double               // % of available memory consumed
    var speedLevel: SpeedLevel
}

public struct ExpertOffloadPlan: Sendable, Equatable {
    let residentGB: Double            // residentWeightsGB + cacheGB + 0.5 GB of buffers, plus the expert cache and
                                      // its staging buffer; = requiredMemoryGB
    let residentWeightsGB: Double     // every tensor but the routed experts and token_embd
    let mappedExpertsGB: Double       // routed experts, mapped from the file and read per token
    let cacheGB: Double               // KV cache and state at contextLength
    let contextLength: Int            // 1,024–4,096 tokens
    var expertCacheGB: Double         // read-only; Model.expertCache without its staging buffer, 0 when off
}

// Bytes per part of a mixture of experts, from its tensor sizes
public struct ExpertFootprint: Sendable, Equatable {
    let expertBytes: Int64            // routed experts (expertTensorPattern)
    let inputEmbeddingBytes: Int64    // token_embd.weight, always mapped on the CPU
    let residentBytes: Int64          // everything else
    let lookupTableBytes: Int64       // per-layer table read from storage; in none of the other figures
    var totalBytes: Int64             // the first three
    init(expertBytes: Int64, inputEmbeddingBytes: Int64, residentBytes: Int64, lookupTableBytes: Int64 = 0)
    static let expertTensorPattern: String
    static func measure(tensorBytes: [String: Int64], lookupTableBytes: Int64 = 0) -> ExpertFootprint?  // nil: no experts
}

// HardwareAnalyzer
static func expertOffloadPlan(for model: Model, availableGB: Double) -> ExpertOffloadPlan?
static func offloadContextWindow(for model: Model, availableGB: Double? = nil) -> Int
static func automaticContextWindow(for model: Model, profile: HardwareProfile = .current(),
                                   availableGB: Double? = nil) -> Int  // what llama.cpp picks with no chosen window
static let platformContextCeiling: Int                                  // 32768 on macOS, 8192 elsewhere
static func contextWindowCeiling(for model: Model) -> Int               // platform ceiling, capped by maxContextLength
static func chosenContextWindow(_ tokens: Int, for model: Model) -> Int // a chosen window within 512...ceiling
static func chosenContextWindowFits(_ model: Model, profile: HardwareProfile) -> Bool // false when the chosen window alone breaks the fit
static func expertCacheFits(_ model: Model, placement: GGUFExpertPlacement = .automatic,
                            profile: HardwareProfile) -> Bool   // true without a cache, or when the load would ignore it

// The estimated memory footprints are properties on `Model`, not on ModelCompatibility:
//   model.estimatedRuntimeMemoryGB    // full-load (monolithic) footprint in GB
//   model.estimatedStreamingMemoryGB  // layer-streaming footprint in GB
```

### Compatible Models

```swift
// Every model passed in is assessed, none filtered out; the default leaves uncensored models out.
// Order: .tooLarge last; otherwise downloaded first, then better fit, then lower memory utilization.
static func compatibleModels(
    from models: [Model] = Model.listedModels,
    profile: HardwareProfile = .current()
) -> [ModelCompatibility]
```

What to offer as a suggestion, and what to leave out:

```swift
public enum SuggestionEligibility: String {
    case suggested         // more than 20 % memory headroom
    case tight             // runs, but barely: under 20 %, expert offload, or Mac layer streaming
    case manualDownload    // the GGUF sits in a repo subfolder; never suggested
    case tooLarge
}
extension Model {
    func suggestionEligibility(profile: HardwareProfile, platform: TargetOS) -> SuggestionEligibility
}
extension Array where Element == Model {
    // Text models, uncensored ones last and only when asked for; keeping: entries that stay whatever the rest says
    func textCandidates(includeUncensored: Bool, keeping: (Model) -> Bool = { _ in false }) -> [Model]
    func suggestions(profile: HardwareProfile, platform: TargetOS, includeTight: Bool,
                     keeping: (Model) -> Bool = { _ in false }) -> [Model]
    // One group per Model.baseName, in the place of its first entry; leading: entries that go first in theirs,
    // after the running one.
    // Models without a baseName (fine-tunes) and uncensored ones keep their own group.
    func groupedByBase(leading: (Model) -> Bool = { _ in false },
                       running: (Model) -> Bool = { _ in false }) -> [SuggestionGroup]
    // For a report that only memory blocks: same base, else family, else domain, else the first general model.
    // Only .suggested text models on report.target, never from the same repo; nil otherwise. No network.
    func alternative(to report: CompatibilityReport, includeUncensored: Bool = false,
                     allowsMLX: Bool = true) -> FittingAlternative?
}
public struct SuggestionGroup: Sendable, Equatable, Identifiable {
    let id: String                 // the base name, or the file of a model on its own
    let entries: [Model]           // never empty
    let runningID: String?         // the version that downloads now
    let leadingIDs: [String]       // the versions in front, the running one first
    var leadingID: String?         // the first of them
    var versions: [Model]          // one entry per download: two entries of one file are one version
    func entries(sharingDownloadWith version: Model) -> [Model]
    func domain(of version: Model) -> Model.Domain?   // its own, else the one of another entry of the same file
    func pick(_ version: Model) -> VersionPick        // lapses when another version starts a download or appears in front
    func pickFollowingDownload(_ current: VersionPick?) -> VersionPick?  // stays on the running version once it stops
    func pick(_ current: VersionPick?, afterFilteringBy matching: (Model) -> Bool) -> VersionPick?  // nil when only others match
    func shownVersion(picked: VersionPick?, matching: (Model) -> Bool = { _ in true }) -> Model
}
public struct FittingAlternative: Sendable, Equatable {
    let entry: Model
    let likeness: Likeness         // .base .family .domain .general, read from names: a hint
    var isSimilar: Bool            // .base or .family
}
```

### ModelFitLevel

```swift
public enum ModelFitLevel: Comparable, Sendable {
    case excellent          // >40% RAM headroom
    case good               // 20–40% headroom
    case marginal           // <20% headroom
    case streamingRequired  // GGUF only — layer-streaming viable; on(_:) turns it into .tooLarge off macOS
    case tooLarge           // not runnable on this device

    var isRunnable: Bool    // false only for .tooLarge
    var label: String       // "Excellent", "Good", etc.
    var systemImage: String // SF Symbol name
}
```

---

## ModelCompatibilityChecker

Answers whether Tonamox's pinned runtimes (`PinnedRuntimes.mlxSwiftLMVersion` and
`PinnedRuntimes.llamaCppBuild`) can load and run a Hugging Face repo on a given device, and if not,
why. It reads the repo listing, `config.json`, the safetensors weight map and the first bytes of
GGUF or safetensors files through HTTP range requests; nothing is downloaded in full. It never
throws: fetch failures (network errors, 401/403, 404) become findings. Unless a blocker was found,
the verdict is `.unknown` when the repo listing, an MLX repo's `config.json` or the GGUF
architecture could not be read.

This is not `ModelCompatibility`, the RAM-fit result `HardwareAnalyzer.assess` returns for catalog
models. Guide: [Finding compatible models]({{ '/guide/models' | relative_url }}#finding-compatible-models).
CLI: `tonamox models search`, `tonamox models check`, `tonamox models devices`.

```swift
let checker = ModelCompatibilityChecker()
let report = await checker.check("mlx-community/Qwen3.5-27B-4bit", on: .mac32GB)
print(report.status.label, report.headline)
```

### Checking

```swift
public struct ModelCompatibilityChecker: Sendable {
    init(transport: URLSession = .shared,
         authorizer: any DownloadAuthorizing = KeychainDownloadAuth(),   // HF token: Keychain account "download.huggingface"
         ggufHeaderBytes: Int = ModelCompatibilityChecker.defaultGGUFHeaderBytes,
         expertTableBytes: Int = ModelCompatibilityChecker.defaultExpertTableBytes,
         requestTimeout: TimeInterval = 60)
    static let defaultGGUFHeaderBytes: Int   // 4 MiB; also read from a local GGUF that llama.cpp failed to load
    static let defaultExpertTableBytes: Int  // 48 MiB; the most read of a mixture of experts' header to reach its
                                             // tensor table, 0 to never read past ggufHeaderBytes

    // ggufFile: the GGUF whose header is read when the repo lists it; else the smallest whole top-level quant
    func check(_ repo: String, on target: DevicePreset = .thisDevice(), ggufFile: String? = nil) async -> CompatibilityReport
    func snapshot(of repo: String, ggufFile: String? = nil) async -> RepoSnapshot      // fetch once…
    static func repoID(from input: String) -> String?         // "owner/repo" from an id or a huggingface.co / hf.co URL
}

public enum CompatibilityEvaluator {
    // …then judge any number of devices without refetching. Pure, no network.
    static func evaluate(_ snapshot: RepoSnapshot, on target: DevicePreset) -> CompatibilityReport
}
```

### Report

```swift
public struct CompatibilityReport: Sendable {
    let repoID: String
    let target: DevicePreset
    let weightFormat: DetectedFormat         // .mlx .gguf .imageGeneration .unconvertedSafetensors .noWeights .unknown
    let modelCategory: Model.Category?       // how Tonamox would load it; nil when it cannot
    let status: CompatibilityVerdict         // .runnable .runnableWithCaveats .notRunnable .unknown
    let findings: [CompatibilityFinding]     // blockers first, then caveats, then info
    let overview: ArchitectureFacts          // family, layers, trainedContext, kvHeads, headDim, hasVision, quantization,
                                             // kvLayers (cache per layer type), experts (MoE routing)
    let weightsBytes: Int64?                 // non-GGUF weights
    let weightsFit: FitEstimate?
    let quantFits: [QuantFit]                // every GGUF model quant, smallest first, each with its fit;
                                             // adapters and auxiliary files (artifact.excludedFiles) never count
    let suggestedEntry: CatalogEntry?        // the models.json entry when it can run: entry.jsonText()
    let licenseID: String?
    let licenseName: String?
    let gatedMode: String?
    let artifact: ArtifactClassification     // standalone model, adapter (LoRA) or auxiliary files, and the signal
    let baseModels: [String]                 // the models its card says it derives from; empty when it lists none

    var isBlockedOnlyByMemory: Bool          // it would load, but no version fits target
    var blockers: [CompatibilityFinding]
    var caveats: [CompatibilityFinding]
    var headline: String                     // first blocker or caveat, else how it fits
    var bestFit: FitEstimate?                // weightsFit, or the recommended GGUF quant's fit
    var recommendedQuant: QuantFit?          // the quant suggestedEntry downloads; nil when nothing runs
    var smallestQuant: QuantFit?             // smallest usable quant, for "nothing fits" answers
    var rateLimitProblem: FetchProblem?      // set when any read got HTTP 429: ask again later, do not keep the report
    // QuantFit.downloadChoices(in:): top-level usable quants not rated too large; withoutSidecars(_:) drops
    // unlabelled files far smaller than every labelled quant
    // QuantFit.recommended(in:): largest of 3+ bits with 20 % headroom, else a tight one of 3+ bits, else 1-2 bits
    // (caveat .lowBitVersion, rule CompatibilityEvaluator.lowBitRuleID); prefers top-level quants (isTopLevel)
    // QuantFit.isUsable: one file, or a split with every part
    var huggingFaceURL: URL?
}

// Why a "compatible only" list hides results: each .notRunnable report counted once, under its main reason.
public struct HiddenResultReasons: Sendable, Equatable {
    init(_ reports: some Sequence<CompatibilityReport>)
    let notChatModels: Int                   // adapters, drafts, image and other non-chat models; wins over the next two
    let unsupported: Int                     // a format, model type or layout Tonamox cannot load
    let tooLarge: Int                        // blocked by memory alone
    let shortfall: MemoryShortfall?          // the smallest need among tooLarge: requiredGB, budgetGB, rounded
    var total: Int
}

// Search results grouped by verdict for a list: runs, runs with caveats, still being checked (nil), unknown, won't run.
CompatibilityVerdict.sections(of: results, verdict: { ... })   // [(status: CompatibilityVerdict?, matches: [Match])]
public struct ArtifactClassification: Sendable, Equatable {
    let kind: ModelArtifactKind              // .standaloneModel, .adapter(base: String?), .auxiliary(AuxiliaryArtifact)
                                             // AuxiliaryArtifact: .visionProjector, .importanceMatrix, .draftHead
    let signal: ArtifactSignal?              // the strongest signal that decided; nil for a plain model
    let evidence: String?                    // the key, tag, file or word behind it
    let excludedFiles: [ExcludedArtifactFile]  // GGUF files not offered as versions (path, kind, sizeBytes)
    let isCertain: Bool                      // false for a name, or a tag/file no header could check
    var isSuspectedAdapter: Bool             // a model, but some signal says it might be an adapter
}

public struct CompatibilityFinding: Sendable, Equatable, Identifiable {
    let rule: String                         // the CompatibilityRule id
    let level: FindingSeverity               // .blocker / .caveat / .info
    let title: String                        // English, rendered from fact
    let detail: String                       // English, rendered from fact
    let fit: FitVerdict?                     // what a `fit` title says; nil for other rules
    let fact: FindingFact?                   // the typed values; nil for findings built from text only
    var detailWithoutLayerStreamingNote: String  // detail without the note added to .layerStreamingOff
}

public enum FitVerdict: Sendable, Equatable {
    case sizeAsShipped                       // unconverted weights, sized before any conversion
    case tooLarge, layerStreamingOff, layerStreamingOnly, tight, fits, fitsWithExpertOffload
    case versionsFit(fitting: Int, total: Int)
}

public enum FindingFact: Sendable, Equatable {
    case repositoryUnreadable(FetchProblem?)
    case fit(FitSubject, FitEstimate, tally: VersionTally?)
    case ggufNeedsNewerChip                  // rule gguf.chip: the target's runsGGUF is false
    case lowBitVersion(bits: Int)            // the recommended GGUF version has 1 or 2 bits per weight
    case noVersionFits(SmallestVersion)
    case unmappedWeightPrefixes([TensorPrefixCount], modelType: String, evidence: String)
    case license(id: String)
    // … one case per checker finding (≈60), see FindingFact.swift
    var fitVerdict: FitVerdict?
    func englishTitle(on target: DevicePreset) -> String
    func englishDetail(on target: DevicePreset) -> String
}

public struct FitEstimate: Sendable, Equatable {
    let rating: ModelFitLevel
    let requiredGB: Double
    let budgetGB: Double
    let tokensPerSecond: Double?             // nil when the device's bandwidth is unknown; MoE: the range's low end
    let tokensPerSecondRange: ClosedRange<Double>?  // mixture of experts only; nil for dense
    let expertOffload: ExpertOffloadPlan?    // set when it fits only with expert offload
    let needsLayerStreaming: Bool            // only layer streaming would run it and the target does not offer it
                                             // (TargetOS.allowsLayerStreaming: macOS only); rating is .tooLarge
    let lookupTableGB: Double?               // table read from storage, not in requiredGB; summary appends its size
    var summary: String                      // "Good · 12.0 of 20.0 GB", "Expert offload · 2.3 of 6.4 GB (+5.1 GB mapped)"
    var decodeText: String?                  // "~18 tok/s", or "~37–75 tok/s (uncalibrated MoE range)"
}
```

`CompatibilityRules.all` lists the rules (`CompatibilityRule` has an `id` and a `summary`).
Every finding the checker builds carries a `FindingFact`: the counts, sizes, paths, keys and pinned versions its
sentence needs. `title` and `detail` are `fact.englishTitle(on: target)` / `englishDetail(on: target)`, so English
stays the SDK's and the CLI's output, and an interface words the fact in its own language instead of parsing
English (TonamoxUI does, see [ui.md](ui.md#localization)). `FetchProblem.reason` (`FetchProblem.Reason`) names the
checker's own fetch failures (`noResponse`, `invalidRepositoryID`, `unexpectedListing`, `notSafetensorsHeader`,
`unreadableSafetensorsHeader`, `rateLimited(retryAfter:)`; `other` for another HTTP status or the system's text), and `message` keeps their English
rendering. A few associated values stay English by nature: a `FetchProblem.message` from the system, pinned evidence (`unmappedWeightPrefixes.evidence`,
`notChatArchitecture.reason`) and a llama.cpp milestone's `change`. `fact` is `nil` for findings built from text,
such as TonamoxImageGen's Core ML rules. New cases may be added, so a `switch` over `FindingFact` outside Core needs
a fallback to `title` / `detail`.
`RepoSnapshot.listing` is the parsed repo listing (`HFRepoInfo`); its `revision` is the commit sha the listing
describes, so later fetches can be pinned to it, as `CoreMLDiffusionInspector` does.
`ModelArtifactClassifier.classify(_:)` decides `ArtifactClassification` from a snapshot alone; the evaluator calls
it before judging any fit. Signals, strongest first (`ArtifactSignal`): `.ggufType` (`general.type` `adapter`),
`.ggufArchitecture` (`general.architecture` of a draft head; `RepoSnapshot.draftHeadPaths` lists those files),
`.ggufAdapterKeys` (`adapter.*`), `.loraTensorNames` (`.lora_a` / `.lora_b`), `.huggingFaceTags` (`lora`, `peft`,
`adapter`, `base_model:adapter:<repo>`), `.adapterFiles` (`adapter_config.json`, `adapter_model.safetensors`) and
`.nameToken` (a word-bounded `lora` / `adapter` in a file or repo name; `isCertain` is `false`). Apart from these,
`.configArchitecture` marks a safetensors repo whose `config.json` lists an architecture ending in `DraftModel` as
`.auxiliary(.draftHead)`, unless it also ships a whole GGUF model: the repo is then judged as GGUF (`weightFormat`).
Tags and names never decide that. A header that says
`general.type` `model`, or carries `<arch>.block_count`, or tensor names without LoRA deltas, outranks tags, files
and names. The first three describe the sampled GGUF only; with other model GGUFs in the repo, only that file is
excluded. Without a confirming header, `lora` / `peft` / `adapter` tags, PEFT files and a repo-name word next to
model files leave `kind` `.standaloneModel` with `isSuspectedAdapter` and an `artifact` caveat; only
`base_model:adapter:` decides on its own. An adapter report has no quants, no entry, no fit findings and an
`artifact` blocker that names the base when known
(header `general.base_model.0.*`, the tag, or the card's `base_model`, kept in `HFRepoInfo.baseModels`).
`QuantHint.text(for:)` gives a quant token's plain meaning (`Q4_K_M` → "balanced, common default").
`GGUFHeaderParser.parse(_:)` reads GGUF v2/v3 metadata from the first bytes of a file into a
`GGUFHeader` (`isComplete` is `false` when the bytes ran out; `generalType` is `general.type`; `tensorNames` keeps the
first 64 tensor names when the bytes reach past the metadata), and `SafetensorsHeader.parse(_:)`
does the same for a safetensors header.

```swift
public enum GGUFHeaderParser { static func parse(_ data: Data, readsTensorTable: Bool = false) throws -> GGUFHeader }
// GGUFHeader also has:
let tensors: GGUFTensorTable?      // only with readsTensorTable, when the bytes reach the end of the table
var expertCount: Int?; var expertUsedCount: Int?
var splitIndex: Int?; var splitCount: Int?; var splitTensorCount: Int?   // split.no, split.count, split.tensors.count
var isLookupTableOnly: Bool        // the only tensor is the per-layer embedding table
var loopSlotBlocks: [Int]?         // looped architectures (inkling2_loop)
func lookupTableBytes(fileSize: UInt64) -> Int64?   // what llama.cpp reads from storage instead of loading
public struct GGUFTensorTable { let records: [GGUFTensorRecord]; let dataStart: UInt64
                                func tensorBytes(fileSize: UInt64) -> [String: Int64]? }
public struct GGUFTensorRecord { let name: String; let offset: UInt64 }

public struct GGUFQuantGroup {     // one version in a repo: a file, or every listed part of a split
    let paths: [String]; let label: String?; let totalBytes: Int64
    let areSizesKnown: Bool        // false when some part has no listed size
    let lookupTableBytes: Int64?
    var variant: String?           // label plus what follows it in a split's name ("IQ2_XS-PLE")
    var isSplit: Bool; var partCount: Int?; var firstPath: String
    var isComplete: Bool           // a single file, or a split with every part listed with its size
}
```

`PinnedRuntimes` names what the checker judges against: `llamaCppBuild`, `llamaCppCommit`, `mlxSwiftLMVersion`,
`mlxSwiftVersion`, `localLLMClientVersion`, `llamaCppArchitectures`, `mlxLLMModelTypes` and `mlxVLMModelTypes`.

### Checking a local GGUF

`GGUFImportCheck` reads the header of a file, or of the parts of a split, before an app copies it in. It says whether
the file can be a chat model, not whether it fits in memory.

```swift
public struct GGUFSplitName: Sendable, Equatable {   // "model-00001-of-00003.gguf"
    init?(_ filename: String)                        // nil for any other name, and for more than 256 parts
    let prefix: String; let index: Int; let total: Int   // index is 1-based
    var firstPart: String; var allParts: [String]
}
public enum GGUFImportCheck {
    static let headerReadLimit: Int                  // 8 MiB
    static let splitHeaderReadLimit: Int             // more, since split.* keys follow the tokenizer
    static func rejection(forFileName fileName: String) -> GGUFImportRejection?      // by name alone
    static func inspect(fileName: String, headerBytes: Data) -> Result<GGUFImportCandidate, GGUFImportRejection>
    static func inspect(fileAt fileURL: URL) -> Result<GGUFImportCandidate, GGUFImportRejection>
    static func inspectSet(files: [URL]) -> Result<GGUFImportCandidate, GGUFSetRejection>   // a file, or all the parts
    static func inspectSplit(_ split: GGUFSplitName, read: (String) throws -> (header: GGUFHeader, fileBytes: Int64))
        -> Result<GGUFImportCandidate, GGUFSetRejection>
}
public struct GGUFImportCandidate {
    let header: GGUFHeader; let architecture: String
    var lookupTableBytes: Int64?                     // read-only; set by inspectSet(files:) only
    var isKnownArchitecture: Bool                    // false: it imports, but the pinned llama.cpp will not load it
    static var llamaCppBuild: String
}
public enum GGUFImportRejection: Error {
    case notGGUFExtension, splitPart(index: Int, total: Int), notGGUF, unsupportedVersion(UInt32), unreadable
    case visionProjector, importanceMatrix, adapter, draftHead, missingArchitecture, notAChatModel(architecture: String)
}
public enum GGUFSetRejection: Error {
    case file(GGUFImportRejection), missingPart(name: String, total: Int), mismatchedPart(name: String)
    case renamedPart(name: String), unrelatedFiles
}
```

Hugging Face answers HTTP 429 after 500 API requests in 5 minutes from one address. After the first one a snapshot
makes no further request and carries `rateLimitProblem`; its report is `.unknown`, whatever was read before. The
listings and `HuggingFaceSearch` throw `HuggingFaceRepo.RepoError.rateLimited(retryAfter:)`. The wait, in seconds, comes
from `HuggingFaceRateLimit.retryAfter(in:now:)`: `Retry-After`, else the `t=` of `RateLimit`, at most 300; `nil` when
neither is usable. `HuggingFaceRequestPause` decides when a search may ask again: it waits for that time (300 s without
one), allows one automatic retry (`resume(now:)`) and, if that is limited too, stops until `restart()`.

To find repos to check, `HuggingFaceSearch.search(_:limit:sort:tag:session:)` queries the Hugging
Face model search; `tag:` (`"mlx"`, `"gguf"`, …) filters on the server. `HFPipelineFilter` keeps the hits
whose declared `pipelineTag` it admits (`admits(_:)`); `HFPipelineFilter.chat` admits `text-generation`,
`image-text-to-text` and `any-to-any`, plus repos that declare none (`admitsUndeclared`, `true` by default),
since many GGUF uploads declare none. It reads only the tag: whether the weights load is still the checker's call.

### DevicePreset

A device to judge against: this one, measured now, or a fixed class of iPhone or Mac. `budgetGB`
is the memory an app may fill with weights and KV cache. Only `thisDevice()` and `mac32GB` are
measured (on iOS, `thisDevice()` falls back to an estimate of 60% of RAM when iOS reports its memory
limit as unknown); every other budget is an estimate and says so in `source`.

```swift
public struct DevicePreset: Sendable, Hashable, Identifiable {
    let id: String                           // "this-device", "iphone-4gb", "mac-32gb", …
    let displayName: String
    let platform: TargetOS                   // .iOS / .macOS
    let totalMemoryGB: Double
    let budgetGB: Double
    let isMeasured: Bool
    let source: String                       // where budgetGB comes from (English)
    let bandwidthGBs: Double?
    let basis: BudgetBasis                   // source as a value: .availableMemory, .metalWorkingSet,
                                             // .appMemoryLimit, .assumedShareOfRAM, .fixedClass(DeviceClass),
                                             // .unspecified (the init's default, for your own presets)
    let runsGGUF: Bool                       // HardwareProfile.runsGGUF; true in every fixed preset and by default
    var memoryProfile: HardwareProfile       // what HardwareAnalyzer consumes
    var budgetText: String                   // "20.0 GB (measured)" / "≈3.0 GB (estimate)"
    var measuredFamily: AppleDeviceFamily?   // .iPhone / .iPad / .mac for thisDevice(); nil for the fixed presets

    // Without a profile, a Mac is judged by Metal's recommendedMaxWorkingSetSize and an
    // iPhone by the app's memory limit (HardwareProfile.memoryLimitBytes()), the figure
    // ModelManager.load checks too. A given profile is used as is.
    static func thisDevice(profile: HardwareProfile? = nil) -> DevicePreset

    static let iPhone4GB: DevicePreset
    static let iPhone6GB: DevicePreset
    static let iPhone8GB: DevicePreset
    static let iPhone17Pro: DevicePreset
    static let mac16GB: DevicePreset
    static let mac32GB: DevicePreset
    static let mac64GB: DevicePreset
    static let classes: [DevicePreset]                                     // the fixed presets, phones first
    static func all(profile: HardwareProfile? = nil) -> [DevicePreset]     // thisDevice + classes
    static func named(_ id: String, profile: HardwareProfile? = nil) -> DevicePreset?
}
```

---

## Model

`Model` is a value type backed by a JSON model registry (not a `String` enum — there is
no `rawValue` initializer). Named models like `.qwen35_2b_slim_text` are static factory properties.

```swift
public struct Model: Sendable, Identifiable, Codable, CustomStringConvertible

// Collections. allModels has every registered model; the others draw from listedModels, which
// leaves uncensored models out: only uncensoredModels lists those.
static var allModels: [Model]
static var listedModels: [Model]
static var textModels: [Model]
static var visionModels: [Model]
static var specializedModels: [Model]
static var mlxModels: [Model]
static var ggufModels: [Model]
static var runnableModels: [Model]     // those a load would not refuse for size or chip: on iOS, none that only streams
static var uncensoredModels: [Model]
static func models(in domain: Domain) -> [Model]   // .code .security .finance .medicine .agents .ocr .networking .sql

// Unavailable (a compile error that gives the reason): the catalog was checked against Hugging Face
// and these repos hold no loadable weights or do not exist:
// graniteVision_3_3, granite4_compact, gemma4_1b, gemma4_4b, lfm25_3_2b, ministral_3b
// The constants of the models removed from the bundled catalog on 2026-11-26 (qwen3_1_7b, llama3_1_8b_gguf,
// fastVLM_0_5b_fp16, …) are unavailable too, each renamed to its nearest replacement.

// Metadata
var displayName: String
var baseName: String?                  // the general model it is a version of ("Qwen3.5 4B"), the same for its MLX and
                                       // GGUF entries; nil = fine-tune or not recorded. CatalogEntry.baseName too
var approximateSizeMB: Int
var lookupTableSizeMB: Int?            // the part of it llama.cpp reads from storage row by row; nil = none.
                                       // CatalogEntry.lookupTableSizeMB carries it too
var weightsInMemoryMB: Int             // approximateSizeMB without that table: what memory estimates count
var purpose: Purpose
var format: ModelFormat                // .mlx or .gguf
var ggufFilename: String?              // nil for MLX models
var isUncensored: Bool
var license: String?                   // the card's license, or its license_name when "other"; nil = not recorded
var hasPermissiveLicense: Bool         // license is apache-2.0 or mit (Model.permissiveLicenses); false when nil
var isMacOSRecommended: Bool          // true for models ≥15 GB
var isDownloaded: Bool                 // in ModelStorage.rootDirectory, or a copy an earlier version left in Caches
var cacheDirectory: URL                // GGUF download folder: <root>/models/<repoID> (not in Caches, despite the name)
var resolvedFileURL: URL?              // GGUF: local file, else the finished download (root, then Caches), else its destination
var kvLayers: KVCacheLayout?           // cache per layer type (sliding, recurrent); nil = all full attention
var experts: ExpertRouting?            // mixture of experts: routedExperts, expertsPerToken, activeSizeMB, and for a
                                       // GGUF expertSizeMB / offloadResidentSizeMB (expert offload); nil = dense
var maxContextLength: Int?             // a ceiling the weights impose below the memory budget; nil = none
var recommendedTemperature: Double?    // the model card's chat temperature; nil = not recorded
var recommendedTopP: Double?           // the model card's chat top_p; nil = not recorded
var thinkingByDefault: Bool?           // the chat template reasons (<think>) unless told not to; nil = not recorded
var contextWindowOverride: Int?        // GGUF window chosen with withContextWindow(_:); nil = computed at load
func withContextWindow(_ tokens: Int?) -> Model   // nil or <= 0 clears it; ModelManager caches each window apart
func loadedInPlace(from entry: Model) -> Model    // an in-place file with its catalogue entry's size, KV shape,
                                                  // experts and maxContextLength; id and file stay the file's
func withLocalHeaderMetadata() -> Model?          // a GGUF on disk with size, KV shape and context_length from its
                                                  // header (8 MB probe); nil when nothing changes or it cannot read
func estimatedKVCacheMB(contextLength: Int) -> Int?  // KV cache and state in MiB; nil without KV metadata
var capabilities: ModelCapabilities    // see below
```

### ModelCapabilities

`model.capabilities` is an `OptionSet` saying what a model takes and does, read from its catalog category, its
`defaultDocumentPrompt` and the backend `BackendRouter` picks for it. TonamoxExample's Chat tab shows it as badges and
offers image input and document extraction only where they work.

| Capability | Set when | Enables |
|------------|----------|---------|
| `.text` | category `.text` or `.vision` | a conversation from text alone (`chat`, `stream`, `stream(_:in:)`) |
| `.vision` | category `.vision` or `.visionSpecialized`, MLX format (the llama.cpp backends drop the image) | an image with the prompt (`analyze`, `streamVision`) |
| `.documentExtraction` | an image model with a `defaultDocumentPrompt` | `extractDocument(_:)` |
| `.tools` | a GGUF model, or an MLX text model outside the iOS Simulator | `ModelManager.shared.load(_:tools:…)`; an MLX vision or document model throws `ModelConfigurationError.toolsUnsupported(.mlx)` |

### ModelRegistry

The collections above read `ModelRegistry.shared.models`: the bundled catalog, any remote catalog, and models
added at runtime.

```swift
public final class ModelRegistry: @unchecked Sendable
static let shared: ModelRegistry
var models: [Model]                                   // read under the registry's lock
func model(id: String) -> Model?
func model(repoID: String) -> Model?
func register(_ model: Model)                         // adds, or replaces the model with the same id
@discardableResult func unregister(id: String) -> Bool  // only ids register(_:) added; catalog ids stay
func refreshFromRemote(url: URL) async throws
func loadCachedRemote(maxAge: TimeInterval = 86_400)
```

### ModelStorage

Where downloaded weights live: `<Application Support>/AuraLocal/Models`, excluded from backup. Inside the app
container on iOS and in a sandboxed Mac app, or inside the App Group's container once
`TonamoxSharedStorage.configure(appGroup:)` applied one; `~/Library/Application Support/AuraLocal/Models`, shared, for a
non-sandboxed macOS process (the `tonamox` CLI, an app without App Sandbox), configured or not. In an App Group the
app's private root is merged in at `configure` (renames only) and stays a read fallback. Guides:
[Where models are stored]({{ '/guide/models' | relative_url }}#where-models-are-stored),
[Sharing storage between apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group).

```swift
public enum ModelStorage {
    static var rootDirectory: URL     // first access creates it, excludes it from backup, migrates Caches when sandboxed
                                      // (and, in an App Group, the app's private root)
    // Renames Tonamox's downloads out of Caches (never copies, never overwrites); idempotent
    @discardableResult static func migrateLegacyDownloads() -> ModelStorageMigration
}

public struct ModelStorageMigration: Sendable, Equatable {
    let moved: [String]               // paths relative to the roots, now in the storage root
    let conflicts: [String]           // left in Caches: the storage root already has that path
    let failures: [String]            // left in Caches: the rename failed; still read from there
    let duplicatesRemoved: [String]   // App Group merge only: source copies deleted because the group holds an
                                      // identical finished copy; always empty from migrateLegacyDownloads()
    init(moved: [String], conflicts: [String], failures: [String], duplicatesRemoved: [String] = [])
    var isEmpty: Bool
}
```

### ModelDownloads

Downloads a model to the exact path its backend loads from, under `ModelStorage.rootDirectory`, without loading
it. Each file arrives in `Range` chunks appended to `<file>.partial`, which survives a cancel, a network cut or a
relaunch; a partial whose ETag no longer matches restarts from zero, and a file moves into place only when its
size matches and, for an LFS file, when its SHA-256 matches the one Hugging Face publishes. A finished model an
earlier version left in Caches is used from there; a GGUF `.partial` left there moves into the storage root and is
resumed. Downloads of the same file or snapshot run one at a time, also with `GGUFModelDownloader`, the MLX load
path, `ChunkedDownloader` and other processes sharing the storage root; a later call returns the finished model
without a transfer. A GGUF on a chip that cannot run it throws `UnsupportedGGUFChipError` first. Guides:
[Downloading without loading]({{ '/guide/models' | relative_url }}#downloading-without-loading),
[Concurrent downloads]({{ '/guide/models' | relative_url }}#concurrent-downloads).

```swift
public enum ModelDownloads {
    static func plan(for model: Model, auth: any DownloadAuthorizing = KeychainDownloadAuth()) async throws -> DownloadPlan
    // Resumes <file>.partial, verifies SHA-256; returns the GGUF file or the MLX snapshot folder.
    // progress: (bytes on disk, total)
    static func download(_ model: Model, auth: any DownloadAuthorizing = KeychainDownloadAuth(),
                         progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL
    // Finished and partial files: storage root, the app's private root in an App Group, Caches. Evict first.
    // Throws ModelFilesInUseError, deleting nothing, while a download (any process) holds the model's lock.
    static func delete(_ model: Model) throws
    static func bytesOnDisk(for model: Model) -> Int64      // every root models are read from
    static func availableDiskBytes() -> Int64?              // download needs the remaining bytes + 20%
    static func verifiedSHA256(of file: URL) -> String?     // what a download verified the file against; nil = unverified

    // One folder of a repo at a pinned revision (e.g. a Core ML pipeline); sends no token by default
    static func downloadFolder(repoID: String, revision: String, folder: String, include: [String],
                               auth: any DownloadAuthorizing = NoDownloadAuth(),
                               progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL
    // Adds optional files to a folder downloadFolder already finished at that revision; the folder stays complete
    // meanwhile. Resumes and verifies like downloadFolder. Throws .unsupported when the folder is not finished.
    static func downloadExtraComponents(repoID: String, revision: String, folder: String, include: [String],
                                        auth: any DownloadAuthorizing = NoDownloadAuth(),
                                        progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL
    static func planFolder(repoID: String, revision: String, folder: String, include: [String],
                           auth: any DownloadAuthorizing = NoDownloadAuth()) async throws -> DownloadPlan
    static func localFolder(repoID: String, folder: String) -> URL   // where downloadFolder writes
    static func completedFolder(repoID: String, folder: String, revision: String) -> URL?  // root, else Caches
    static func isFolderComplete(repoID: String, folder: String, revision: String) -> Bool
    static func deleteRepo(_ repoID: String) throws                   // models--org--repo: every folder, finished and partial
    static func deleteFolder(repoID: String, folder: String) throws   // one folder with its partials and markers, then the
                                                                      // parents it leaves empty; other folders stay
    // deleteRepo and deleteFolder throw ModelFilesInUseError while a download holds the repo's snapshot lock

    // Opt-in background URLSession transfers for GGUF downloads and MLX snapshots (one task per file,
    // .complete after the last one) through TonamoxUI's ModelDownloadCenter.
    // Call once at launch, before any view; one identifier per app ("<bundle id>.model-downloads").
    static func enableBackgroundTransfers(sessionIdentifier: String)
    // From application(_:handleEventsForBackgroundURLSession:completionHandler:); false (not called) for another session
    @discardableResult
    static func handleBackgroundEvents(forSession identifier: String,
                                       completion: @escaping @Sendable () -> Void) -> Bool
}

public struct DownloadPlan: Sendable, Equatable {
    let repoID: String
    let files: [PlannedFile]          // path, sizeBytes
    let totalBytes: Int64
    let bytesOnDisk: Int64            // finished files plus .partial bytes
    var remainingBytes: Int64
}

public enum ModelDownloadError: LocalizedError, Equatable, Sendable {
    case unauthorized(repoID: String), notFound(repoID: String, path: String), notFoundOrPrivate(repoID: String)
    case insufficientSpace(neededBytes: Int64, availableBytes: Int64), http(status: Int)
    case incompleteRepo(repoID: String), sizeMismatch(path: String, expected: Int64, actual: Int64), unsupported(String)
}

// Separate from ModelDownloadError so exhaustive switches over it keep compiling. The file is already deleted.
public enum ModelIntegrityError: LocalizedError, Equatable, Sendable {
    case checksumMismatch(path: String, expected: String, actual: String)   // lowercase hex SHA-256
}

// Separate from ModelDownloadError for the same reason. Nothing was moved into place; download again.
public enum DownloadConflictError: LocalizedError, Equatable, Sendable {
    case partialChanged(path: String)   // the finished .partial was gone or resized by another writer
}

// A delete refused because a download, in this process or another one sharing the storage root, holds the lock.
public struct ModelFilesInUseError: LocalizedError, Equatable, Sendable {
    init(name: String)
    let name: String                    // the file or snapshot folder, by name
}
```

A GGUF download is one file or a whole split, addressed by part 1 (`Model.ggufPartFilenames`); a later part, a part
name llama.cpp does not use, or a model backed by a local file, throws `.unsupported`. `DownloadedModels.scan()`, `scanSnapshots()` and
`partialFiles()` list the GGUF files, MLX snapshots and `.partial` files on disk, in the storage root and in
Caches; `DownloadedModels.modelsDirectory` is the shared GGUF root and `modelsDirectories` every GGUF root that is
read. `DownloadedModels.useAppDownloadsFolder(_:)` sends one app's new GGUF downloads to its own folder
(`appDownloadsFolder`; `downloadsDirectory` is where new downloads and copies land), see
[Per-app downloads folder]({{ '/guide/models' | relative_url }}#per-app-downloads-folder).
`ModelDownloads.deleteFile(at:extraFolders:)` deletes one installed GGUF and returns the bytes freed (throws
`ModelFilesInUseError` or `ModelFileOutsideStorageError`); `ModelDownloadStatus` describes a download for a card
(`resolve(active:failure:isDownloaded:partialBytes:savedTotal:pausedTransferBytes:)`; the last argument, default
`nil`, is what a paused background transfer holds, so it reads paused even before its partial has a byte). With
background transfers enabled, a file a transfer's ticket names counts as held, and so does an MLX snapshot folder
with a file in transfer: deletes throw `ModelFilesInUseError` until the download finishes or is cancelled, also after
a relaunch. A snapshot folder another app's background transfer marked is held for every app of the group, and
`ModelDownloads.download(_:auth:progress:)` refuses that snapshot with the same error, its `name` being the repo id. See
[Background downloads]({{ '/guide/models' | relative_url }}#background-downloads-ios). `GGUFModelDownloader` (the GGUF path of `ModelManager.load`) and
`ChunkedDownloader.download(from:to:fileName:expectedSHA256:onProgress:)` throw `ModelIntegrityError` too; the
latter checks only a hash you pass. `GGUFModelDownloader` and the MLX load path throw `DownloadConflictError` too.
`ChunkedDownloader` waits for another download to the same destination. It returns the file there without a
transfer when that download ran in the same process and fetched the same URL and hash, or when the file hashes to
the `expectedSHA256` passed; otherwise it downloads again and replaces the file.

```swift
extension Model { var ggufPartFilenames: [String] }   // part 1 first; one name for a single file, [] for MLX

public struct DownloadedGGUF: Sendable, Identifiable, Equatable {   // one row per model: a split counts once
    init(repoID: String, filename: String, fileURL: URL, sizeBytes: Int64,
         missingParts: [String] = [], partials: [URL] = [])
    let repoID: String; let filename: String; let fileURL: URL   // part 1, or the first part present
    let sizeBytes: Int64                                         // every part on disk, plus partials
    let missingParts: [String]; let partials: [URL]              // [] for a model that loads
    var isComplete: Bool
    var firstMissingPart: (index: Int, total: Int)?
    var modelFilename: String?                                   // what its Model carries (part 1); nil for a whole
                                                                 // model named as a later part
}
extension DownloadedModels {
    static func incompleteSplits(in folder: URL, fileManager: FileManager = .default) -> [DownloadedGGUF]
    static func loadableFile(for file: URL) -> URL               // part 1 of the split a part or .partial belongs to
    static func isInstalled(at file: URL) -> Bool                // the file, or every part of its split
    static func isLoadable(at file: URL) -> Bool                 // installed, and file is the one to load (part 1)
    static func sizeOnDisk(at file: URL) -> Int64?               // finished files only; nil when there are none
    static func attachPartials(_ partials: [URL], to files: [DownloadedGGUF])
        -> (files: [DownloadedGGUF], others: [[URL]])
    static func recordedRepoID(of file: URL) -> String?          // for a file in the app's downloads folder
}

// ModelDownloadStatus: .notDownloaded, .downloading(done:total:), .paused(done:total:),
// .failed(message:partialBytes:), .downloaded
var fraction: Double?                 // 0 to 1; nil while the size is unknown
var isTransferring: Bool
var canResume: Bool                   // paused, or failed with bytes on disk
var canCancel: Bool                   // transferring or resumable
var canRetry: Bool                    // failed with nothing on disk

public enum DownloadAutoResume {      // when a download iOS paused in the background may start again by itself
    static func shouldResume(pausedByBackgroundExpiry: Bool, appIsActive: Bool, anotherDownloadRuns: Bool,
                             isDownloaded: Bool) -> Bool
    static func remembersExpiryPause(transferRuns: Bool, userStopped: Bool) -> Bool
}
```

### DownloadRecords

The sized `Model` behind each download from a search result, stored in `UserDefaults` under
`dev.auralocal.downloadRecords`, so the model can be registered again after a relaunch. Files on disk stay the
source of truth. See [Keeping downloads across launches]({{ '/guide/models' | relative_url }}#keeping-downloads-across-launches).

```swift
public struct DownloadRecords: @unchecked Sendable
// UserDefaults.standard; or, once TonamoxSharedStorage.configure(appGroup:) applied a scope, the shared file
// AuraLocal/download-records.json, into which the first access copies this app's UserDefaults records once.
static var standard: DownloadRecords { get }
init(defaults: UserDefaults = .standard)
static func key(for model: Model) -> String            // "gguf:<repo>/<file>" or "mlx:<repo>"
func remember(_ model: Model)                           // replaces any record for the same file
func forget(_ model: Model)
var models: [Model]
func model(repoID: String, ggufFilename: String?) -> Model?   // nil filename = the MLX snapshot
func contains(_ model: Model) -> Bool                   // by id
@discardableResult func registerDownloaded() -> [Model] // at launch; drops records with nothing on disk
@discardableResult func registerIfDownloaded(_ model: Model) -> Bool
func remove(_ model: Model)                             // forget + ModelRegistry.shared.unregister(id:)
```

A record whose file a registry entry already points at is not registered, so one file never shows twice in the
pickers. Each read-modify-write of the stored dictionary holds a lock, so calls from several threads don't drop
records; the shared file is also held under a `flock` (`AuraLocal/records.lock`) across processes and replaced
atomically. With the shared file, `registerDownloaded()` drops no records. A write that changes the records posts
`TonamoxSharedStorage.didChangeNotification` with `.models` (in this process only when no group is configured).

### Download on demand

`ModelManager.load`, `Tonamox.text`/`vision`/`specialized` and the one-liners download a missing model before
they load it. A screen that should ask first shows `ModelDownloadPlaceholder` while a model it needs is not on
disk, and loads once the placeholder reports it ready. When a missing model could not load here, because of the chip or
because only layer streaming would run it on an iPhone or iPad, the placeholder says why and shows no **Download**. The
SDK's own tabs (`DocsTab`, `TextChatTab`, `VisionTab`, `OCRTab`) do this by default.

```swift
public struct RequiredModel: Identifiable, Hashable, Sendable {
    init(_ entry: Model, purpose: String)   // purpose: what the feature uses it for
    let entry: Model
    let purpose: String
}
extension [RequiredModel] { var notDownloaded: [RequiredModel] }   // reads the disk

public struct ModelDownloadPlaceholder: View {
    init(_ title: String, message: String, models: [RequiredModel],
         onReady: @escaping @MainActor () -> Void = {})              // once every model is on disk
}

@MainActor @Observable
public final class OnDemandDownloads {
    static let shared: OnDemandDownloads
    var revision: Int { get }                        // bumped when a download finishes, fails or is cancelled
    func phase(of model: Model) -> Phase             // .idle, .waiting, .downloading(done:total:), .failed(String)
    func isDownloading(_ model: Model) -> Bool       // waiting or transferring
    func download(_ models: [Model])                 // queues the ones not on disk, in order
    func cancel(_ models: [Model])                   // keeps the .partial, so the next download resumes
}

extension Model { var approximateSizeBytes: Int64 }  // approximateSizeMB × 1,000,000
```

```swift
struct LibraryScreen: View {
    let needed = [RequiredModel(.qwen35_2b_slim_text, purpose: "Answers questions about your documents")]
    @State private var isReady = false

    var body: some View {
        if isReady || needed.notDownloaded.isEmpty {
            LibraryView()   // loads with ModelManager.shared.load, from disk
        } else {
            ModelDownloadPlaceholder("Download the Library model",
                                     message: "Answers come from a model that runs on this device.",
                                     models: needed) { isReady = true }
        }
    }
}
```

The placeholder lists each model with its purpose, its approximate size (`approximateSizeMB`) and what a cancelled
download left on disk, the total still to download (less those `.partial` bytes), the free space from `ModelDownloads.availableDiskBytes()`
and, when the download plus the 20 % margin `ModelDownloads` requires may not fit, a warning; a model rated
*Too Large* for the device's free memory gets a warning too, and so does an MLX model in the Simulator, where it
downloads but cannot load. Nothing touches the network until the user taps
**Download**. While it runs each row shows bytes and percent and the button becomes **Cancel download**; a failed
model shows its error and the button becomes **Retry download**. Leaving the screen does not stop a download.
It centers in the space it is given and scrolls at large Dynamic Type sizes, so it works as a whole screen or in
place of one control.

`OnDemandDownloads` runs one transfer at a time through `ModelDownloads.download`, so files land where the
backends load them from, and tracks models by file (`DownloadRecords.key(for:)`). TonamoxUI's
`ModelDownloadCenter` counts its downloads as busy (a catalog row or the Hugging Face browser does not start the
same file, Delete refuses it) and folds its `revision` into its own. The reverse is not checked: a placeholder
can start a file that `ModelDownloadCenter` or a `ModelManager.load` is already downloading.

---

## TonamoxSharedStorage

Opt-in sharing of models, download and image-model records, conversations, the document index, the e5 bundle and
(iOS, visionOS) keychain items between the apps of one App Group. Without `configure(appGroup:)` every path stays
as it was. Guides: [Sharing storage between apps]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group),
[Installation › App Groups]({{ '/guide/installation' | relative_url }}#app-groups-sharing-storage-between-apps).

```swift
public enum TonamoxSharedStorage {
    // Call first in App.init. The first storage access (ModelStorage, DownloadRecords.standard,
    // CoreMLDiffusionModelStore.standard, KeychainStore, ConversationStore.shared, DocumentLibrary.shared,
    // AutoEmbeddingProvider.defaultModelBundleURL, scope) fixes the configuration; a later call changes nothing.
    @MainActor @discardableResult
    static func configure(appGroup identifier: String) -> SharedStorageConfiguration
    static var scope: SharedStorageScope { get }        // reading it fixes the configuration too
    static let didChangeNotification: Notification.Name // "dev.auralocal.sharedStorage.didChange", main queue
    static func change(of notification: Notification) -> SharedStorageChange?
    static func postChange(_ change: SharedStorageChange)  // Darwin post to the group, or in-process without one
}

public enum SharedStorageScope: Sendable, Equatable {
    case standard                                         // not configured, or the group did not resolve
    case appGroup(identifier: String, container: URL)     // iOS/visionOS, or a sandboxed Mac app with the entitlement
    case userWide(identifier: String)                     // a Mac process without App Sandbox
}

public enum SharedStorageConfiguration: Sendable, Equatable {
    case applied(SharedStorageScope)
    case unavailable(appGroup: String)                    // no entitlement or no container; scope stays .standard
    case ignored(current: SharedStorageScope, firstUse: String)  // storage already used, or another group configured
}

public enum SharedStorageChange: String, Sendable, CaseIterable {
    case models, conversations, documents
}
```

- **Idempotent.** The same identifier again returns the first result; another identifier returns `.ignored`, with
  `firstUse` set to `"configure(appGroup: <first>)"`. A call after storage was used returns `.ignored` with the name
  of what used it, and logs a fault (`dev.auralocal`, category `SharedStorage`).
- **At `configure`** (`.appGroup`): the app's private models and e5 bundles are renamed into the group (on the main
  thread; renames, attribute reads and the removal of identical private copies only), the keychain items are copied
  into the group's access group (iOS, visionOS), the Darwin observers are registered, and on iOS the background
  observer is installed. Records, conversations and the document index are copied on their first access.
  `.userWide` registers the observers and copies the records only.
- **Change signal.** With a group, `postChange` sends the Darwin notification `<identifier>.<change>`, which
  every running process of the group, this one included, re-posts as `didChangeNotification` on the main queue.
  Without one it posts `didChangeNotification` in this process only. Tonamox posts `.models` after downloads,
  deletes and record changes, `.conversations` after every `ConversationStore` write, and `.documents` after
  `DocumentLibrary` adds, removes or re-embeds. A suspended app misses Darwin notifications.
- **Background** (iOS and iPadOS, `.appGroup`): entering the background closes the shared SQLite stores'
  idle connections inside a background task, which is kept while a download holds a lock; the locks are released
  when the time runs out. Until the app returns, every `ConversationStore` and document-index call opens, runs in its
  own background task and closes. macOS and visionOS have no background hooks.

---

## BackgroundLifecycle (iOS)

When the app enters the background it cancels every generation running through `Tonamox` or
`CoreMLDiffusionEngine`, and until the app returns new ones throw at once. Both throw
`GenerationInterrupted`. With `aggressiveMemorySaving`, it also evicts every loaded model except the
most recently used one. The observers are installed when a model loads or an image generation starts.
Guide: [Background Lifecycle]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios).

```swift
@MainActor
public final class BackgroundLifecycle
static let shared: BackgroundLifecycle

@Published private(set) var isPaused: Bool     // true while the app is backgrounded; generations are refused
var aggressiveMemorySaving: Bool = false       // evicts all but the most recently used model on background
```

Nothing is cancelled on macOS.

### GenerationInterrupted

Thrown when Tonamox stops a generation itself. A stream yields the text first, then finishes with it.

```swift
public struct GenerationInterrupted: Error, LocalizedError, Sendable, Equatable {
    enum Trigger: Sendable, Equatable {
        case appBackgrounded
        case deviceConditions(DeviceConditions.Assessment)
        case memoryPressure      // ModelManager's .releaseLastModel policy, on a critical signal
    }
    let reason: Trigger
    let partialText: String      // what was produced; always truncated, always "" for images
}
```

### DeviceConditions

Opt-in guard: assessed before a generation and every `checkInterval` tokens or denoising steps. At warn
the generation continues and `onWarning` runs; at block it throws `GenerationInterrupted`. The battery is
read only when the app has enabled `UIDevice.isBatteryMonitoringEnabled` (process-wide; Tonamox never
sets it). Guide: [Device conditions]({{ '/guide/memory' | relative_url }}#device-conditions).

```swift
public struct DeviceConditions: Sendable {
    enum Level: Int, Comparable { case normal, warn, block }
    enum Cause: Equatable { case thermal(ProcessInfo.ThermalState), lowPowerMode, lowBattery(Float) }

    struct Reading: Sendable, Equatable {
        var thermalPressure: ProcessInfo.ThermalState
        var isLowPowerModeEnabled: Bool
        var batteryLevel: Float?             // nil unless battery monitoring is on
        var isCharging: Bool?
        static func system() -> Reading                  // any thread; no battery
        @MainActor static func current() -> Reading      // plus battery when monitoring is on (iOS)
    }

    struct Assessment: Sendable, Equatable {
        let severity: Level
        let causes: [Cause]                  // every cause at warn or block
        let snapshot: Reading
    }

    var warnAtThermalState: ProcessInfo.ThermalState?   // .serious
    var blockAtThermalState: ProcessInfo.ThermalState?  // .critical
    var lowPowerMode: Level                             // .warn
    var warnBelowBatteryLevel: Float?                   // nil: battery ignored
    var blockBelowBatteryLevel: Float?                  // nil
    var checkInterval: Int                              // 8
    var onWarning: (@Sendable (Assessment) -> Void)?    // once per transition into warn

    func assess(_ reading: Reading) -> Assessment
}
```

### ContextWindowOverflow

```swift
public struct ContextWindowOverflow: Sendable, Equatable {
    let promptTokens: Int
    let generatedTokens: Int
    let windowSize: Int
    var droppedTokens: Int { get }   // promptTokens + generatedTokens - windowSize
}
```

---

## Web search

Rules for a task that may search the web, independent of any provider (`Sources/TonamoxCore/WebSearch/`). Two sources
conform to `WebSearchSource`: `BraveWebSearchSource` (Brave Search API, your own key) and the deterministic
`ScriptedWebSearchSource`. Web search is not a `SystemTool` and is not listed in `SystemToolRegistry`.

```swift
public protocol WebSearchSource: Sendable {
    var info: WebSearchSourceInfo { get }        // name, egress (what leaves the device), retentionNote
    func page(query: String, cursor: WebSearchCursor?) async throws -> WebSearchPage   // one request per call
}

@MainActor public protocol WebSearchApprover: Sendable {
    func approve(_ request: WebSearchApprovalRequest) async -> WebSearchApproval?      // nil denies
}
public struct DenyingWebSearchApprover: WebSearchApprover    // fail-closed default

public struct WebSearchConfiguration: Sendable {
    init(source: any WebSearchSource, approver: any WebSearchApprover, limits: WebSearchLimits = .agentDefault)
}

public actor WebSearchSession {
    init(taskTitle: String, configuration: WebSearchConfiguration,
         logSink: (@Sendable (WebSearchLogEntry) async -> Void)? = nil)
    func search(_ query: String) async -> WebSearchOutcome   // .results(WebSearchDigest), .notApproved, .emptyQuery, .failed
    var state: WebSearchBudgetState { get }                  // .unapproved, .active(remaining:), .needsApproval, .declined
    var log: [WebSearchLogEntry] { get }
}

public enum WebSearchTurn {                                      // one chat turn: a new session per call
    static func run(enabled: Bool, query: String, title: String,
                    configuration: WebSearchConfiguration?) async -> WebSearchTurnResult   // .skipped, .searched(outcome, logEntry)
}
```

One `WebSearchSession` per task:

- **Approval.** The first search asks the approver with a `WebSearchApprovalRequest` (task title, source info, search
  limit, pages per search, reason `.taskStart`, and `queryDisclosure`: the session's own note that the model writes
  the queries and they can carry text from documents, past tasks or earlier results), plus `query`: the search that
  opened the prompt, exactly as it will be sent (redacted and capped). A task that never searches never asks. Concurrent searches share
  one prompt. A denial, an approval naming another source, or a `searchLimit` below 1 holds for the rest of the task.
- **Limit.** When the allowance is spent the next search asks again with `.limitReached(searchesSoFar:)`; a new
  approval opens a new allowance. A search is counted before its first request, and counts even if it fails.
- **Pages.** Each search fetches `pagesPerSearch` pages (at least 2; a lower value is raised) and counts as one
  search. A source with one page continues and the log entry says `singlePageSource`. When a later page fails the
  earlier pages are kept and the error is logged. Cancelling the caller also cancels the approval prompt, so an
  approver that checks cancellation can decline even before it shows anything; cancellation is checked again after
  the approval returns (a search cancelled while the prompt was open returns `.failed("Cancelled")`, sends
  nothing, is not counted and is not logged) and between pages.
- **Query.** Escapes and invisible characters removed, line breaks flattened, `PIIRedactor` applied, then capped at
  `maxQueryScalars`. The log records the query as sent.
- **Results.** Non-http(s) URLs are dropped; duplicates (scheme and host case, default port, fragment and one
  trailing `/` ignored) are removed, first wins. `WebSearchDigest.rendered` is a trusted header (source, pages,
  result count, single-page note, searches left) followed by an untrusted block: each field flattened to one line,
  boundary look-alikes replaced with `[marker removed]`, at most `maxRenderedResults` entries, each with an equal
  share of `maxOutputScalars`. Within a share the title gets at most a quarter, the host an eighth and the URL a
  quarter, so the snippet keeps the rest; the `Query:` line gets at most a quarter of `maxOutputScalars`.
  `WebSearchDigest.shownResults` is the part of `results` that `rendered` lists; label what the model saw with it.
- **Log.** One `WebSearchLogEntry` per search that left the device (`logLine` gives one line), also passed to
  `logSink`.

`WebSearchLimits.agentDefault`: 5 searches per approval, 2 pages, 10 results per page, 8 rendered, 1,600 scalars of
output, 256-scalar queries. These values are provisional and not yet reviewed. `WebSearchLimits.chatTurn`: 1 search
per approval, 2 pages, 10 results per page, 6 rendered, 1,600 scalars, 256-scalar queries.

`WebSearchTurn.run(enabled:query:title:configuration:)` is the chat's per-turn entry point. With `enabled` false or a
nil configuration it returns `.skipped` without building a session, so neither the approver nor the source is called.
Otherwise it builds one `WebSearchSession` for the call, so with `.chatTurn` every turn asks again, and returns the
outcome with the log entry of the search (nil when nothing left the device).

```swift
public struct BraveWebSearchSource: WebSearchSource {
    init(apiKey: @escaping @Sendable () async -> String?,        // called once per request
         session: URLSession = BraveWebSearchSource.defaultSession, resultsPerPage: Int = 10,
         timeout: TimeInterval = 15, endpoint: URL = BraveWebSearchSource.defaultEndpoint)
    static let maxPageIndex: Int                                 // 9
    static let maxQueryCharacters: Int                           // 600
    static let maxQueryWords: Int                                // 75
    static let resultsPerPageRange: ClosedRange<Int>             // 1...20
    static let sourceInfo: WebSearchSourceInfo
    static let defaultSession: URLSession                        // no URLCache, no cookies
    static let defaultEndpoint: URL
}
public enum BraveWebSearchError: Error, Equatable {              // description is in Spanish
    case missingKey, emptyQuery, queryTooLong, invalidCursor, invalidKey, noSubscription, billing, rateLimited
    case quotaExhausted, redirected(Int), server(Int), http(Int), malformedResponse, network(code: Int)
}
```

The key travels only in the `X-Subscription-Token` header and redirects are refused. Tested with stubs only; no real
request was made. See [Web Search (Brave)]({{ '/guide/web-search' | relative_url }}).

`ScriptedWebSearchSource(info:script:generatedPageCount:)` replies from a `[query: [Reply]]` script (`.results`,
`.failure`) or generates three results per page on `example.test`, and records every call in `sentRequests`. It has
no network code.

---

## System tools

On-device Apple frameworks (Vision, Natural Language, Sound Analysis, Core ML, Create ML) wrapped as
`SystemTool`s. Each tool's own API is in the
[On-device ML tools]({{ '/guide/ml-tools' | relative_url }}) guide.

```swift
public protocol SystemTool: Sendable {
    var id: String { get }
    var displayName: String { get }
    var summary: String { get }
    var category: SystemToolCategory { get }                // default .customModel
    func availability() async -> SystemToolAvailability     // .available / .unavailable(reason:); never throws
}

public enum SystemToolRegistry {
    static let all: [any SystemTool]                        // the built-in tools that need no file
    static func discover() async -> [ToolInfo]
    static func availableTools() async -> [ToolInfo]
    static func tool(id: String) -> (any SystemTool)?
}
```

### Text embeddings (Core ML)

`CoreMLTextEmbeddingTool` runs a sentence-embedding bundle such as multilingual-e5-small on-device.
A bundle is a directory holding `embedding-model.json` (`TextEmbeddingManifest`), the `.mlpackage`
or `.mlmodelc`, and the Hugging Face `tokenizer.json` and `tokenizer_config.json`. The tool is not
in `SystemToolRegistry.all`; create it with the bundle's URL. TonamoxDocs wraps it in
[`CoreMLEmbeddingProvider`]({{ '/api/rag' | relative_url }}#coremlembeddingprovider).
Guide: [Using the model without TonamoxDocs]({{ '/guide/rag' | relative_url }}#using-the-model-without-tonamoxdocs).

```swift
public struct CoreMLTextEmbeddingTool: SystemTool {
    // compiledModelsDirectory nil = Caches/AuraLocal/CompiledModels
    init(bundleAt url: URL, computeUnits: MLComputeUnits = .cpuAndNeuralEngine, compiledModelsDirectory: URL? = nil)

    // Checks the manifest, the model file and the tokenizer files without loading the model.
    @discardableResult
    static func validateBundle(at url: URL) throws -> TextEmbeddingManifest

    let manifest: TextEmbeddingManifest?     // nil when missing or invalid; availability() says why
    var dimensions: Int                      // 0 without a manifest
    var identifier: String                   // "model_id@revision"; the tool id without a manifest

    func embed(_ text: String, role: TextEmbeddingRole = .passage) async throws -> TextEmbedding
    func embed(_ texts: [String], role: TextEmbeddingRole = .passage) async throws -> [TextEmbedding]
    func tokenize(_ text: String, role: TextEmbeddingRole = .passage) async throws -> TextEmbeddingTokens
    @discardableResult
    func warmUp() async throws -> Duration   // the first Neural Engine load compiles on-device
    func truncatedInputCount() async -> Int  // inputs cut at max_tokens so far
    func unload() async
}

public enum TextEmbeddingRole: String, Sendable, CaseIterable {
    case query     // prefixed with the manifest's query_prefix
    case passage   // prefixed with passage_prefix
    case raw       // used as given
}

public struct TextEmbedding: Sendable, Equatable {
    let vector: [Float]
    let tokenCount: Int                      // <s> and </s> included
    let isTruncated: Bool                    // the text exceeded max_tokens and its tail was dropped
}

public struct TextEmbeddingTokens: Sendable, Equatable {
    let ids: [Int]
    let originalCount: Int                   // length before truncation
    var isTruncated: Bool
}

public struct TextEmbeddingManifest: Codable, Sendable, Equatable {
    static let schemaName: String            // "tonamox.text-embedding/1"
    static let fileName: String              // "embedding-model.json"
    let modelID: String                      // JSON: model_id
    let revision: String
    let dimensions: Int
    let maxTokens: Int                       // JSON: max_tokens
    let queryPrefix: String                  // JSON: query_prefix
    let passagePrefix: String                // JSON: passage_prefix
    // also schema, modelFile, inputName, outputName, buckets, padTokenID, pooling, normalize, license
    var identifier: String                   // "model_id@revision"
    static func load(fromBundle bundleURL: URL) throws -> TextEmbeddingManifest
}
```

### EmbeddingIndexIdentity

Which embedding model produced the vectors in a stored index. `DocumentLibrary` records it and
re-embeds when the configured provider no longer matches.

```swift
public struct EmbeddingIndexIdentity: Sendable, Equatable {
    let identifier: String
    let dimensions: Int
    init(identifier: String, dimensions: Int)

    static let preTrackingIdentifier: String      // "tonamox.tfidf-hash/4096"

    enum Reconciliation { case upToDate, adopt, reembed }
    static func reconciliation(
        stored: EmbeddingIndexIdentity?,          // nil for an index written before identities were recorded
        configured: EmbeddingIndexIdentity,
        storedVectorLengths: Set<Int>,
        storedVectorCount: Int
    ) -> Reconciliation
}
```

---

## Hybrid Inference

Optional, **consent-gated** escalation to a bigger local or cloud model. Off by default.
See the [Hybrid Inference guide]({{ '/guide/hybrid' | relative_url }}) for the full flow.

### Local provider detection

```swift
public enum LocalProviderKind: String, Sendable, Codable {
    case ollama, llamaServer, magnitude
    var displayName: String              // "Ollama", "llama-server", "Magnitude"
}

public struct LocalProviderEndpoint: Sendable, Hashable {
    static let ollamaDefault             // http://localhost:11434
    static let llamaDefault              // http://127.0.0.1:8080/v1
    static let magnitudeDefault          // http://127.0.0.1:10100/inference/v1
    static let defaults: [LocalProviderEndpoint]   // all three, probed concurrently
}

@MainActor
public enum LocalProviderDetector {
    // By default probes Ollama, llama-server and Magnitude on this machine (llama-server and
    // Magnitude via GET {base}/models); pass LocalProviderEndpoint(kind:baseURL:) for another host.
    // Never throws.
    static func detectAll(
        endpoints: [LocalProviderEndpoint] = LocalProviderEndpoint.defaults,
        timeout: TimeInterval = 2.0
    ) async -> [LocalProviderStatus]
}

public struct LocalProviderModel: Sendable, Codable, Identifiable, Hashable {
    let name: String
    let sizeBytes: Int64?                // Ollama: size; llama-server: meta.size
    let quantization: String?            // Ollama only
    let contextLength: Int?              // llama-server: meta.n_ctx_train; Magnitude: context_length
    let remoteHost: String?              // Ollama cloud models: "https://ollama.com:443"
    var runsLocally: Bool                // false with a remoteHost or a ":cloud" / "-cloud" tag
}
```

### HybridEscalator

```swift
@MainActor
public final class HybridEscalator {
    init(ledger: CostLedger = .shared)   // prices and session spend come from this ledger

    // Route by policy: stays local, escalates, or asks consent per rules R1–R7. Builds one payload
    // (policy.keepRatio, redaction per policy.piiRedaction), shows it to the gate on an offer, and
    // sends exactly it.
    func routeAndEscalate(
        policy: EscalationPolicy,
        systemPrompt: String? = nil,
        context: String,
        question: String,
        domain: Model.Domain? = nil,
        localContextWindow: Int = 8192,
        localAnswer: String? = nil,        // enables the low-confidence trigger
        tainted: Bool = false,             // untrusted context: offers instead of sending, even to the LAN
        consent: any ConsentGate = DenyingConsentGate(),   // asked via requestConsent(target:preview:offer:)
        maxTokens: Int = 1024,
        targets: [RemoteTarget]? = nil,    // nil = candidateTargets(policy:)
        temperature: Float? = nil,         // as in escalate(_:to:temperature:reasoning:usesResponseCache:onToken:)
        reasoning: RemoteReasoning? = nil, // as in escalate(_:to:temperature:reasoning:usesResponseCache:onToken:)
        usesResponseCache: Bool = true,    // as in escalate(_:to:temperature:reasoning:usesResponseCache:onToken:)
        onToken: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> Result?              // nil = the router kept it local
                                           // throws TonamoxError.escalationDeclined when the gate declines

    // Direct escalation to a chosen target: preparePayload(keepRatio: 0.5, redactPII:), then
    // escalate(_:to:). Checks no policy, consent or cost cap.
    func escalate(
        to target: RemoteTarget,
        systemPrompt: String? = nil,
        context: String,
        question: String,
        maxTokens: Int = 1024,
        redactPII: Bool = false,           // PIIRedactor on the context and the question
        temperature: Float? = nil,         // as in escalate(_:to:temperature:reasoning:usesResponseCache:onToken:)
        reasoning: RemoteReasoning? = nil, // as in escalate(_:to:temperature:reasoning:usesResponseCache:onToken:)
        onToken: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> Result

    // The exact request, not sent: with redactPII, redacts the context and the question, then compresses
    // the context to keepRatio × the target's context window (8192 when unknown) − maxTokens, at least 256.
    func preparePayload(
        for target: RemoteTarget,
        systemPrompt: String? = nil,
        context: String,
        question: String,
        maxTokens: Int = 1024,
        keepRatio: Double = 0.5,
        redactPII: Bool = false,
        image: RemoteImage? = nil          // sent with the user message unchanged; such a payload is never cached
    ) -> EscalationPayload
    // Sends a payload exactly as built, without recompressing or redacting; an earlier request with the same
    // provider cacheIdentity, model, messages, maxTokens, temperature and reasoning is answered from
    // ResponseCache.shared (reasoning keys only when the bundled provider's body differs from the one sent
    // without it).
    // An answer that is blank once its reasoning is removed is returned but not cached. Records cost; a stream stopped after
    // output without usage (cancel, dropped connection) is recorded at estimatedInputTokens + maxTokens,
    // flagged Record.isEstimated, and a cancelled call throws CancellationError. Checks no policy, consent or cap.
    func escalate(
        _ payload: EscalationPayload,
        to target: RemoteTarget,
        temperature: Float? = nil,         // the request's sampling temperature; nil sends 0.7
        reasoning: RemoteReasoning? = nil, // on RemoteRequest.reasoning; nil sends none. Does not change
                                           // maxTokens: add reasoning.outputAllowance to it before preparePayload
        usesResponseCache: Bool = true,    // false neither answers from nor stores into ResponseCache;
                                           // the cost is still recorded
        onToken: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> Result

    // A llama-server (preferred), Ollama or Magnitude on this machine (LocalProviderEndpoint.defaults), with its
    // largest-context model; nil if none runs. Nothing scans the network.
    // Skips models with runsLocally == false (Ollama cloud models forward prompts off the machine).
    static func bestLocalTarget() async -> RemoteTarget?
    // BYOK targets from the Keychain: "cloud.anthropic", then "cloud.openai", then "cloud.gemini" (unpriced),
    // each only when its key is stored. [] when !allowCloud.
    static func cloudTargets(
        allowCloud: Bool,
        anthropicModel: String = RemoteTarget.defaultAnthropicModel,   // "claude-sonnet-5-5"
        openAIModel: String = RemoteTarget.defaultOpenAIModel,         // "gpt-4o"
        geminiModel: String = RemoteTarget.defaultGeminiModel          // "gemini-3.5-flash-lite"
    ) -> [RemoteTarget]
    // bestLocalTarget() first, then cloudTargets(allowCloud: policy.allowCloud).
    static func candidateTargets(policy: EscalationPolicy) async -> [RemoteTarget]

    public struct Result: Sendable {
        let answer: String
        let compression: CompressionResult
        let usage: TokenUsage?
        let providerName: String
        let redactedPIICount: Int
        let fromCache: Bool
        let costRecord: CostLedger.Record?     // the ledger record of this call; nil for a response-cache hit
        var responseInfo: RemoteResponseInfo?  // usage?.responseInfo: status + allow-listed headers
    }

    // The record of this escalator's last remote call, also after escalate threw (nil after a cache hit or a
    // failure before anything was billed). Read it right after the call, on an escalator no other task shares.
    private(set) var lastRecord: CostLedger.Record?
}

public struct EscalationPayload: Sendable, Equatable {
    let systemPrompt: String?            // sent verbatim: never compressed or redacted
    let userMessage: String              // "Context:\n<context>\n\nQuestion: <question>", or the question alone
    let maxTokens: Int
    let redactionEnabled: Bool           // PIIRedactor ran on the context and the question
    let redactedPIICount: Int            // in the question and the whole context, before compression
    let compression: CompressionResult   // keptText is the context as sent
    var messages: [[String: String]]     // role/content, system first; Anthropic sends it as top-level "system"
    var estimatedInputTokens: Int        // system prompt + user message, see "Token estimates"; what routeAndEscalate prices
}
```

### EscalationPolicy

```swift
public struct EscalationPolicy: Sendable, Equatable, Codable {
    var mode: Mode                     // .off / .askEachTime / .autoWithConsentMemory
    var allowCloud: Bool
    // Default 1.0. Rule R7: when the request's projection is above $0 (a LAN target never trips it)
    // and CostLedger.sessionCostUSD plus that projection exceeds the cap, the router offers
    // .costCapped, which the default ConsentGate.requestConsent(target:preview:offer:) declines.
    // An unpriced cloud model, or a session with unpriced calls, is offered as .costUnknown.
    var costCapUSDPerSession: Decimal
    // Default 0.5. routeAndEscalate compresses the context to keepRatio × the target's context window
    // minus maxTokens; escalate(to:) always uses 0.5.
    var keepRatio: Double
    // Default .cloudOnly. Where routeAndEscalate redacts the context and the question.
    // A policy saved without this key decodes as .cloudOnly.
    var piiRedaction: RedactionScope

    enum RedactionScope: String, Sendable, Codable {
        case cloudOnly                 // cloud targets; your own LAN box gets the text verbatim
        case allTargets
        case never
    }

    init(mode: Mode = .off, allowCloud: Bool = false, costCapUSDPerSession: Decimal = 1.0, keepRatio: Double = 0.5,
         piiRedaction: RedactionScope = .cloudOnly)
    static let off: EscalationPolicy   // the default — never leaves the device
    func redactsPII(for target: RemoteTarget) -> Bool
}
```

### EscalationRouter

The pure decision behind `routeAndEscalate`, which fills `RoutingInput` from its target and its
`CostLedger`. Call it yourself to test a policy.

```swift
public enum EscalationRouter {
    static func decide(_ input: RoutingInput) -> RoutingDecision   // rules R1–R7, no I/O
    // A send the user asked for, to a target the user chose: no trigger needed, allowCloud checked here,
    // the cost cap refuses instead of offering.
    static func decideUserRequested(_ input: RoutingInput) -> UserRequestedDecision
}

public struct RoutingInput: Sendable {
    init(policy: EscalationPolicy, hasCandidateTarget: Bool, candidateIsCloud: Bool,
         online: Bool = true, promptTokens: Int = 0, localContextWindow: Int = 8192,
         localAnswer: String? = nil, domain: Model.Domain? = nil,
         projectedCostUSD: Decimal? = nil,   // nil = unknown; a cloud target is then offered, never free
         sessionSpentUSD: Decimal = 0,       // priced spend already recorded this session
         unpricedRecordCount: Int = 0,       // session calls of unknown cost; > 0 makes the spend a lower bound
         isTainted: Bool = false)            // untrusted content: .autoWithConsentMemory asks even for the LAN
}

public enum RoutingDecision: Sendable, Equatable {
    case stayLocal
    case escalate(reason: EscalationReason)
    case offer(reason: EscalationReason)
}

public enum UserRequestedDecision: Sendable, Equatable {
    case refuse(UserRequestRefusal)          // nothing is sent
    case ask(reason: EscalationReason)       // .userRequested, or .costUnknown for an unpriced cloud target/session
    case send                                // only an untainted request to a LAN target under .autoWithConsentMemory
}

public enum UserRequestRefusal: Sendable, Equatable {
    case policyOff, cloudNotAllowed, offline, overCostCap
}

public enum EscalationReason: String, Sendable, Equatable {
    case sizeOverflow, lowConfidence, domainSensitive, userRequested
    case costCapped    // a trigger fired, but sessionSpentUSD + a non-zero projection exceeds the cap
    case costUnknown   // a trigger fired for a cloud target whose projection is nil, or with a
                       // non-zero projection under the cap while unpricedRecordCount > 0
}
```

### Providers & targets

```swift
public protocol RemoteLLMProvider: Sendable {
    /* id, displayName, retentionNote, stream(_:) */
    // ResponseCache key; defaults to id. OpenAICompatibleProvider and AnthropicProvider return
    // "<id>@<scheme>://<host>:<port><path>" of their base URL (no user, password, query or key).
    var cacheIdentity: String { get }
}

// Status and the allow-listed response headers of a remote call. The list is enumerated (no wildcards): Venice
// x-venice-balance-usd/-diem, x-ratelimit-{limit,remaining,reset}-{requests,tokens}, x-ratelimit-remaining,
// x-ratelimit-resets, cf-ray; Anthropic anthropic-ratelimit-{requests,tokens,input-tokens,output-tokens}-
// {limit,remaining,reset}, retry-after, request-id. Every other header and nothing of the request is kept.
// It rides on TokenUsage, so a call that ends without usage (an HTTP error, a cancel) carries none.
public struct RemoteResponseInfo: Sendable, Hashable {
    init(statusCode: Int, headers: [String: String])   // filters to allowedHeaders, lower-cased
    init(_ response: HTTPURLResponse)
    let statusCode: Int
    let headers: [String: String]
    static let allowedHeaders: Set<String>
    func value(_ name: String) -> String?              // any case
}

// A cost the provider reported in the body (Venice's top-level `cost {usd, diem}`); a negative part discards it.
public struct ReportedCost: Sendable, Hashable {
    init(usd: Decimal, diem: Decimal = 0)
    let usd: Decimal          // bundled credits included as USD
    let diem: Decimal
}

public struct TokenUsage: Sendable, Hashable {
    init(inputTokens: Int, outputTokens: Int, cachedInputTokens: Int? = nil, cacheWriteInputTokens: Int? = nil,
         reasoningTokens: Int? = nil, providerCost: ReportedCost? = nil, responseInfo: RemoteResponseInfo? = nil)
    let inputTokens: Int               // Anthropic: input_tokens + cache_creation + cache_read
    let outputTokens: Int              // thinking/reasoning included
    let cachedInputTokens: Int?        // OpenAI prompt_tokens_details.cached_tokens, Anthropic cache_read_input_tokens
    let cacheWriteInputTokens: Int?    // Anthropic cache_creation_input_tokens
    let reasoningTokens: Int?          // completion_tokens_details.reasoning_tokens / output_tokens_details.thinking_tokens
    let providerCost: ReportedCost?
    let responseInfo: RemoteResponseInfo?   // metadata: left out of == and hash
    var totalTokens: Int
}

public enum RemoteEvent: Sendable {
    case token(String)       // an answer delta
    case reasoning(String)   // a reasoning delta streamed apart from the answer (OpenAICompatibleProvider reads
                             // `reasoning_content` or `reasoning`); escalation leaves it out of the answer but
                             // records the call's cost if the stream then fails
    case usage(TokenUsage)
}

// What a request asks for; nil fields keep the model's default. Each bundled provider encodes it in its
// dialect and sends nothing for a model or server without a documented mapping.
public struct RemoteReasoning: Sendable, Hashable {
    init(thinking: Bool? = nil, effort: String? = nil)
    var thinking: Bool?                // true on, false off
    var effort: String?                // sent as given: "low", "medium", "high", …
    // Output tokens to add to maxTokens: 0 when thinking == false or effort "none"; 1024 minimal/low;
    // 4096 medium; 8192 for high and above, unknown values and nil.
    var outputAllowance: Int
}

// An encoded image for the last user message (`RemoteRequest.image`, init parameter `image: RemoteImage? = nil`).
// The bytes are sent as given: strip metadata first.
public struct RemoteImage: Sendable, Hashable {
    init(data: Data, mediaType: String = "image/jpeg")
    let data: Data; let mediaType: String
    static let estimatedInputTokens: Int   // 1600; what the cost cap counts per image
    var dataURL: String                    // "data:<mediaType>;base64,<data>"
}

// RemoteRequest gains `let reasoning: RemoteReasoning?` (init parameter `reasoning: RemoteReasoning? = nil`).
// AnthropicProvider writes it as `thinking` and `output_config.effort` for the Claude 5 family and the 4.5–4.8
// models (exact id or a -YYYYMMDD snapshot, trimmed and lowercased; Fable 5 and Mythos 5 with any version suffix,
// e.g. claude-fable-5-2): off as `disabled` (Sonnet 5.5 `between_tools`; never on Opus 5.5,
// Fable 5 or Mythos 5); on as an explicit `adaptive` on 4.6–4.8 and `enabled` + `budget_tokens`
// (outputAllowance, below maxTokens, at least 1024 or no thinking) on 4.5; no effort field on Sonnet / Haiku 4.5.
// No `temperature` on the 5 family and Opus 4.7 / 4.8, nor on 4.5 / 4.6 while thinking is on.

public struct OpenAICompatibleProvider: RemoteLLMProvider {
    init(id: String, displayName: String, baseURL: URL, apiKey: String? = nil,
         streaming: Bool = true, sendsTemperature: Bool = true, extraBodyFields: [String: String] = [:],
         reasoningDialect: ReasoningWire = .omitted, defaultReasoning: RemoteReasoning? = nil,
         retentionNote: String = "Sent to an OpenAI-compatible endpoint.")
    enum ReasoningWire: String, Sendable, Hashable {
        case omitted                            // never sends a reasoning field
        case venice                             // reasoning_effort; off without effort: venice_parameters.disable_thinking
        case reasoningEffortWithThinkingObject  // DeepSeek: thinking {type: enabled|disabled}, reasoning_effort unless off
        case reasoningEffort                    // reasoning_effort only, for servers whose models always reason;
                                                // nothing is sent when thinking is off
    }
    let reasoningDialect: ReasoningWire
    // Sent when a request has no reasoning (DeepSeek: thinking off); always nil with .omitted. A non-.omitted wire
    // and this default are appended to cacheIdentity as "#<wire>[/<default>]". When the wire writes fields, an
    // extraBodyFields entry for one of its keys (reasoning_effort, reasoning, thinking, venice_parameters) is dropped.
    let defaultReasoning: RemoteReasoning?
    // false leaves `temperature` out of the body (Gemini's preset sets it); the cache then ignores temperature.
    internal(set) var sendsTemperature: Bool
    // Extra top-level string fields, e.g. ["reasoning_effort": "none"]. Keys in reservedBodyFields are dropped at
    // init, so they never override model, messages, max_tokens, stream, stream_options or temperature. A
    // non-empty set is appended to cacheIdentity as "+key=value&…" (sorted).
    let extraBodyFields: [String: String]
    static let reservedBodyFields: Set<String>
    // Build from a detected local llama-server / Ollama / Magnitude endpoint, named "<kind> (local)"
    // (Ollama requests go to <root>/v1; the others use the detected base URL as is).
    static func from(_ status: LocalProviderStatus) -> OpenAICompatibleProvider
    // Unavailable: GitHub retired GitHub Models on 2026-07-30. Calling it is a compile error.
    @available(*, unavailable, message: "GitHub retired GitHub Models on 2026-07-30. …")
    static func gitHubModels(apiKey: String) -> OpenAICompatibleProvider
}

public struct RemoteTarget: Sendable {
    let provider: any RemoteLLMProvider
    let modelID: String
    let contextLength: Int?
    let origin: Origin                 // .cloud / .localNetwork(LocalProviderKind)
    init(provider: any RemoteLLMProvider, modelID: String, contextLength: Int? = nil, origin: Origin)
    var isLocalNetwork: Bool

    static let defaultOpenAIModel: String      // "gpt-4o"
    static let defaultAnthropicModel: String   // "claude-sonnet-5-5" (was the retired "claude-sonnet-4-5")
    static let defaultGeminiModel: String      // "gemini-3.5-flash-lite"

    // Google's OpenAI-compatible endpoint (https://generativelanguage.googleapis.com/v1beta/openai/, beta),
    // Bearer key, provider id "cloud.gemini", origin .cloud, contextLength nil, unpriced. Sends no temperature
    // (deprecated by Google on 2026-07-21). retentionNote names the free tier's terms and the EEA/UK/CH rule.
    static func gemini(apiKey: String, model: String) -> RemoteTarget
}
```

{: .note }
> GitHub retired GitHub Models on 2026-07-30. `OpenAICompatibleProvider.gitHubModels(apiKey:)` and
> `HybridEscalator.cloudTargets(allowCloud:anthropicModel:openAIModel:gitHubModelsModel:)` are
> `unavailable`, so old callers get a compile error with the migration path. A key stored under
> `"cloud.github-models"` is no longer read and stays in the Keychain until you delete it.

### AskTargetResolver

The provider choice behind `tonamox ask`, as a pure function: no network, no Keychain access of its own.
Without a `baseURL`, `.auto` / `.local` never return a cloud target; a prompt leaves the machine
only when the caller names `.openAI` / `.anthropic` / `.gemini` or passes a base URL. A `baseURL` is
classified by its host alone: loopback or private network is `.localNetwork(.llamaServer)`,
anything else `.cloud` (also under `.auto`).

```swift
public enum AskTargetResolver {
    enum Choice: String, Sendable, CaseIterable {
        case auto, local                 // llama-server, else Ollama, else Magnitude (bestLocalTarget order)
        case openAI = "openai"           // key: OPENAI_API_KEY, else Keychain "cloud.openai"
        case anthropic                   // key: ANTHROPIC_API_KEY, else Keychain "cloud.anthropic"
        case gemini                      // key: GOOGLE_API_KEY, else GEMINI_API_KEY, else Keychain "cloud.gemini"
    }

    enum Failure: Error, Equatable, LocalizedError {
        case noLocalProvider
        case modelNotServedLocally(model: String, available: [String])
        case missingAPIKey(provider: Choice, environmentVariable: String, keychainAccount: String)
                                         // environmentVariable: "GOOGLE_API_KEY or GEMINI_API_KEY" for .gemini
        case conflictingOptions(String)  // baseURL with .openAI/.anthropic/.gemini, or .local with a public host
        case modelRequired               // baseURL without a model
        case invalidBaseURL(String)
        var isUsageError: Bool           // true for the last three (tonamox exits 2; otherwise 1)
    }

    static func resolve(
        _ choice: Choice,
        model: String? = nil,             // nil: the provider's default (local: largest context window)
        baseURL: String? = nil,           // any OpenAI-compatible server; key from AURA_API_KEY
        environment: [String: String],
        readKey: (String) -> String?,     // e.g. KeychainStore.read(for:); called only for .openAI/.anthropic/.gemini
        localProviders: [LocalProviderStatus]   // from LocalProviderDetector.detectAll()
    ) throws(Failure) -> RemoteTarget
}
```

A `baseURL` host that is loopback, private (RFC 1918, IPv6 ULA), link-local, `localhost`, `*.local` or
`*.home.arpa` gets the origin `.localNetwork(.llamaServer)`; any other host is `.cloud`.

### Keys, cost & privacy

```swift
// BYOK API keys — Keychain only (WhenUnlockedThisDeviceOnly, never iCloud-synced).
// Accounts read by Tonamox: "cloud.anthropic" · "cloud.openai" · "cloud.gemini" · "download.huggingface"
// (Hugging Face token for gated repos, KeychainDownloadAuth.huggingFaceAccount; also used by
// ModelCompatibilityChecker) · "download.<host>" (bearer token for any other download host).
// "cloud.github-models" is no longer read (GitHub Models was retired).
// iOS/visionOS with an App Group configured: save writes to the group's access group; the app's existing items
// are copied into the group once, ever (the private copies stay); until that copy finished read and hasKey fall
// back to any group the app has, afterwards they read the group only; delete removes every copy the app can
// reach. macOS: unchanged (login keychain, no access groups).
public enum KeychainStore {
    static func save(_ key: String, for account: String) throws
    static func read(for account: String) -> String?
    static func delete(for account: String)                 // every copy in the access groups the app has
    static func hasKey(for account: String) -> Bool         // attributes only; never reads the secret
}
// KeychainDownloadAuth.saveHuggingFaceToken(_:) (trims; throws on empty), .deleteHuggingFaceToken(),
// .hasHuggingFaceToken

// USD per 1M tokens.
public struct TokenPrice: Sendable, Hashable {
    var inputUSDPerMillion: Decimal
    var outputUSDPerMillion: Decimal
    init(inputUSDPerMillion: Decimal, outputUSDPerMillion: Decimal)
}

@MainActor
public final class CostLedger: ObservableObject {
    static let shared: CostLedger      // HybridEscalator's default ledger
    init()                             // starts with the built-in prices

    @Published private(set) var records: [Record]   // per-escalation token + $ accounting, all sessions
    // The totals below cover the records since the last startNewSession().
    var sessionTokens: Int
    var sessionCostUSD: Decimal        // priced records only, estimated ones included
    func sessionCostUSD(provider: String) -> Decimal   // the same for one provider id
    @Published private(set) var sessionID: UUID        // new on every startNewSession()
    var unpricedRecordCount: Int       // records whose costUSD is nil
    var estimatedRecordCount: Int      // records priced from estimatedUsage
    var sessionRecordCount: Int        // priced and unpriced
    func startNewSession()             // keeps records, restarts the totals

    // model nil = every model of the provider; a nil price removes the entry.
    func setPrice(_ price: TokenPrice?, provider: String, model: String? = nil)
    // The model-specific price, else the provider-wide one, else nil.
    func price(provider: String, model: String? = nil) -> TokenPrice?
    // 0 for local-network targets, nil for an unpriced cloud model.
    func projectedCost(target: RemoteTarget, inputTokens: Int, maxOutput: Int) -> Decimal?
    // Deprecated: the static form reads CostLedger.shared's prices.
    static func projectedCost(target: RemoteTarget, inputTokens: Int, maxOutput: Int) -> Decimal?

    // estimatedUsage is priced only when usage is nil. A usage.providerCost (cloud only) becomes costUSD and wins
    // over the price table.
    @discardableResult
    func record(provider: String, model: String? = nil, usage: TokenUsage?, estimatedUsage: TokenUsage? = nil,
                origin: RemoteTarget.Origin, compressionRatio: Double?) -> Record

    struct Record: Identifiable, Sendable {
        let id: UUID
        let provider: String
        let model: String?
        let isLocalNetwork: Bool
        let usage: TokenUsage?         // reported by the provider
        let estimatedUsage: TokenUsage? // conservative estimate used when usage is nil; not in sessionTokens
        let costUSD: Decimal?          // nil: a cloud call with no price, or with neither usage nor estimate
        let compressionRatio: Double?
        let reportedCostUSD: Decimal?  // the provider's own figure; equals costUSD when set
        let reportedCostDiem: Decimal? // Venice DIEM; not part of costUSD
        var isEstimated: Bool          // costUSD came from estimatedUsage
        var costOrigin: CostSource     // derived from the fields above
    }

    enum CostSource: Sendable, Hashable { case reported, priceTable, estimate, localNetwork, unknown }
}

@MainActor
public protocol ConsentGate: Sendable {
    // projectedCostUSD is nil when the target's price is unknown. From routeAndEscalate, preview is the
    // payload's compression: its keptText is the context as sent, without the question or system prompt.
    func requestConsent(target: RemoteTarget, preview: CompressionResult,
                        projectedCostUSD: Decimal?) async -> Bool
    // What routeAndEscalate calls. Default: declines .costCapped, passes any other offer to the method above.
    func requestConsent(target: RemoteTarget, preview: CompressionResult,
                        offer: EscalationOffer) async -> Bool
}

public struct EscalationOffer: Sendable, Equatable {
    init(reason: EscalationReason, projectedCostUSD: Decimal?, sessionSpentUSD: Decimal,
         unpricedRecordCount: Int, costCapUSD: Decimal, payload: EscalationPayload? = nil)
    let reason: EscalationReason
    let projectedCostUSD: Decimal?     // payload's estimated tokens + maxTokens; nil when the target is unpriced
    let sessionSpentUSD: Decimal       // CostLedger.sessionCostUSD; a lower bound while unpricedRecordCount > 0
    let unpricedRecordCount: Int
    let costCapUSD: Decimal            // policy.costCapUSDPerSession
    let payload: EscalationPayload?    // what approval sends; routeAndEscalate always sets it
}
```

A call that throws after it streamed text (a cancel, a dropped stream) is still recorded, with the
usage the provider reported before failing, if any; a cloud call recorded without usage has an
unknown cost. A call that fails before any output is not recorded. A provider response that carries
only one of the two token counts is treated as no usage.

Built-in prices, approximate list prices to override with your plan's: `claude-sonnet-5-5` on
`"cloud.anthropic"` ($2 in / $10 out per 1M tokens, checked 2026-12-01) and `gpt-4o` on `"cloud.openai"` ($2.50 / $10).
One input rate per model: cache reads are over-priced and cache writes under-priced.
No provider-wide defaults exist, so any other model starts unpriced.

```swift
let ledger = CostLedger.shared
ledger.setPrice(TokenPrice(inputUSDPerMillion: 0.5, outputUSDPerMillion: 1.5), provider: "my-gateway")
let projected = ledger.projectedCost(target: target, inputTokens: 2_000, maxOutput: 1_024)   // Decimal?
```

Also available: `ContextCompressor` (token-saving compression), `PIIRedactor`,
`ResponseCache`, and `NetworkMonitor`.

### Token estimates

Prices, `estimatedInputTokens`, the compressor, `EngineBudget`, the size rule and a `Turn`'s `tokenEstimate` use the same
estimate, without a tokenizer: 4 characters per token, 4 tokens per 5 Korean syllables and 2 tokens per 3 Chinese
characters. Kana and full-width punctuation count as Chinese. It was set with one paragraph per language and the
Qwen3.5, Gemma 4 and Llama 3 tokenizers; an old vocabulary can need twice as many tokens for Chinese. Generation
statistics, `TonamoxDocs` and the server keep their own estimates.

`ContextCompressor` splits sentences at `.`, `!`, `?`, `。`, `！`, `？` and line breaks. Kept sentences are joined with
`". "`, or with nothing after a full-width sign, which stays. To find those about the question it compares words of four
letters or more, the first two syllables of a Korean word (the particle comes after them) and every pair of Chinese
characters.

### Limitations

- `CostLedger` prices only the two default cloud models out of the box. Any other cloud model is
  unknown (`nil`), not free, until you call `setPrice`, and until then the router offers each
  escalation to it with `.costUnknown` rather than checking the cap. Unpriced records add nothing to
  `sessionCostUSD`, so while `unpricedRecordCount > 0` a priced request under the cap is offered as
  `.costUnknown` too.
- Only `routeAndEscalate` applies the cap. `escalate(to:)` sends without checking it.
- `ResponseCache.shared` is in memory only (64 entries by default, cleared on relaunch). `HybridEscalator`
  keys it on the provider's `cacheIdentity` (id plus endpoint for the bundled providers), the model, the
  whole payload: system prompt, user message (compressed context plus question) and `maxTokens`, and a
  temperature other than the default 0.7, and does not cache an answer that is blank once its reasoning is removed.
  `lookup`/`insert` with `payload:` take an optional `temperature:` (nil keys as before).
  `lookup`/`insert` with `prompt:` key on that string alone.
- `PIIRedactor` is pattern-based and covers the context and the question only. The system prompt is sent verbatim on
  every path. It replaces:
  - emails;
  - keys and tokens with a known prefix: `sk-`/`pk_`/`rk_` (also `sk-ant-`, `sk-proj-`, `sk-or-`, `sk_live_`,
    `rk_live_`), `AIza`, `xai-`, `gsk_`, `hf_`, `tnx_`, `AKIA`, `ASIA`, Slack `xox*-`, GitHub `gh*_` and
    `github_pat_`, GitLab `glpat-` and `npm_`;
  - `Bearer` tokens and JWTs;
  - private key blocks (PEM, OpenSSH, PGP), also when the BEGIN or the END line was cut off or every line starts with
    the same line number, file name, log service, time, diff sign or comment mark;
  - the password in `scheme://user:password@host`, unless it is a variable or a placeholder such as `%s` or `{password}`;
  - the AWS CLI's `aws_secret_access_key` / `SecretAccessKey` and session token;
  - long literal values assigned to an upper-case name that ends in `SECRET`, `TOKEN`, `PASSWORD`, `KEY` or
    `SECRET_KEY_BASE`. After `NAME=` without spaces (a shell or a `.env` file) the value runs to the next space
    or full-width punctuation mark. Between full-width marks (`「…」`, `（…）`) it is what they hold. When the part before
    a mark is no secret alone, the value is read again up to the next space: always for a password, and for another
    secret unless the rest reads as a sentence. A full-width `：` or `＝` after the name counts as `=`, but a value that
    starts with a Korean or Chinese word is then left alone. Variables, constants such as `Config.DB_PASSWORD_V2`,
    calls, paths, ARNs, templates and names such as `CACHE_KEY` and `PUBLIC_KEY` are left alone.

  A key or an assignment is also found right after an escaped line break (`\n` in JSON), a terminal colour code or a
  Korean or Chinese character. Korean or Chinese words right after a secret are kept (`API_KEY=…입니다`), except after an
  unquoted password, which could end in them: there they are masked up to the next space or full-width mark. After `=` or an
  ASCII `:`, a sentence with no space that starts right after the name can be masked as a value
  (`API_KEY: 请在2024年之前登录控制台申请新的API密钥`). A password that goes on in Korean or Chinese after a full-width mark
  keeps that end in clear when its start is long enough alone (`DB_PASSWORD=Passw0rd！비밀`).

  The last rule guesses, so it can fail both ways. In source code it can mask a constant that is no secret, such as an
  error code with a digit in `WRONG_PASSWORD = "…"`. It leaves a secret made of words where code would hold a name
  (`JWT_SECRET = my_secret_key_2024` with spaces and no quotes, `SETTINGS_KEY = "my-secret-value-2024"`), and any value
  with only letters (`DB_PASSWORD=SuperSecretPass`): a secret needs a digit, a password a digit or a symbol.

  A private key with a prefix on its lines can leave a piece in clear when it was cut: a last line under 16 characters
  or without a digit when no other line of the key is left, or a first line that lost its prefix and has under 40.
  A last line under 16 characters followed by other text stays too, with or without a prefix, unless that text is
  Korean or Chinese and touches it.

  A count of zero means that no known pattern was found, not that the text holds no secret: a password with spaces, a
  lower-case `password=…`, a URL password that starts with one to five digits and `#` or `?` (it reads as a port) or a
  key in another format is sent as it is. In a web address without a port or path after its host
  (`https://john.doe:2024密码abc@example.com`), digits before Korean or Chinese also read as a port when the user name has
  a dot or is `localhost`; then only the email rule applies. A URL password with an `@` and, after it, a full-width
  mark is cut there when no port or path follows the host (`redis://:pa@ss，密码a1@example.com`).

## Orchestration (preview)

In `Sources/TonamoxCore/Orchestration/`. The Tonamox Remote example app uses them for its «Tarea» mode; they have run
against fakes and a scripted remote in the Simulator, not a real model or provider. The guide is [Orchestration (preview)]({{ '/guide/hybrid' | relative_url }}#orchestration-preview).

### Task context and labels

```swift
public enum Provenance: Sendable, Hashable, Codable {
    case user, local(engine: String), remote(provider: String, model: String), tool(name: String), web(source: String)
    static func tool(_ kind: ToolClass) -> Provenance
    var minimumLabels: EntryLabels           // .web and unknown tools: untrusted; .documents/.recall: private
}
public enum Trust: String { case trusted, untrusted }
public enum Sensitivity: String { case shareable, `private` }
public struct EntryLabels: Sendable, Hashable, Codable {
    init(trustLevel: Trust = .trusted, sensitivityLevel: Sensitivity = .shareable)
    static let trustedShareable: EntryLabels
    var isUntrusted: Bool; var isPrivate: Bool
    func joined(with other: EntryLabels) -> EntryLabels          // labels only rise
    static func propagated(from inputs: [EntryLabels], floor: EntryLabels = .trustedShareable) -> EntryLabels
}
public struct TaskStepID: ExpressibleByStringLiteral { let rawValue: String }
public struct TaskEntryID: Comparable { let rawValue: Int }
public struct EgressDestination { init(target: RemoteTarget); let providerName, providerIdentity, modelID: String; let isLocalNetwork: Bool }
public struct EgressRecord { init(destination: EgressDestination, stepID: TaskStepID?, date: Date) }
public struct TaskEntry: Identifiable, Codable {
    let id: TaskEntryID; let origin: Provenance; let labels: EntryLabels; let text: String
    let estimatedTokens: Int; let stepID: TaskStepID?; let derivedFrom: [TaskEntryID]
    internal(set) var egress: [EgressRecord]
}

public actor TaskContextStore {
    enum StoreError: Error { case unknownEntry(TaskEntryID) }
    init(taskID: UUID = UUID())
    var entries: [TaskEntry]                                     // oldest first
    func entry(_ id: TaskEntryID) -> TaskEntry?
    func entries(_ ids: [TaskEntryID]) throws -> [TaskEntry]
    // Labels are raised to origin.minimumLabels whatever is passed.
    @discardableResult func add(_ text: String, from origin: Provenance, labels: EntryLabels = .trustedShareable) -> TaskEntry
    // Labels = join of the inputs and floor; throws, adding nothing, on an unknown input.
    @discardableResult func addOutput(_ text: String, from origin: Provenance, stepID: TaskStepID,
                                      readFrom inputs: [TaskEntryID], floor: EntryLabels = .trustedShareable) throws -> TaskEntry
    func checkStep(_ stepID: TaskStepID, inputs: [TaskEntryID], channels: Set<EgressChannel>) throws
    func entries(fitting budget: EngineBudget, among ids: [TaskEntryID]) throws -> [TaskEntry]  // newest first; skips, never cuts
    func recordEgress(_ plan: EgressPlan, stepID: TaskStepID?, at date: Date = Date())       // only entries not omitted
}
```

### TrifectaGuard

```swift
public enum EgressChannel: String, CaseIterable { case remoteEngine, webSearch, writeChannel }

public enum TrifectaGuard {                     // no override argument anywhere
    enum Violation: Error { case trifecta(step: TaskStepID, channels: Set<EgressChannel>)
                            case unresolvedInput(step: TaskStepID, input: TaskStepID) }
    enum PlannedInput { case source(EntryLabels), output(of: TaskStepID) }
    struct PlannedStep { init(id: TaskStepID, inputs: [PlannedInput], channels: Set<EgressChannel>) }
    static func check(step: TaskStepID, inputs: [EntryLabels], channels: Set<EgressChannel>) throws
    static func check(step: TaskStepID, entries: [TaskEntry], channels: Set<EgressChannel>) throws
    @discardableResult static func check(plan: [PlannedStep]) throws -> [TaskStepID: EntryLabels]
}
```

A step is refused when its inputs are untrusted and private together and `channels` is not empty.

### EngineBudget and EgressPlan

The builder shares the budget among the entries as 4 characters per token and counts a Korean or Chinese character as 4,
more than its [estimate](#token-estimates), so the plan always fits: a shortened Korean context uses up to about 80 % of
the budget and a Chinese one about 67 %.

```swift
public struct EngineBudget: Sendable, Hashable, Codable {
    static let minimumContextTokens = 256
    static let defaultContextWindow = 8192   // a target without contextLength, as in preparePayload
    init(contextWindow: Int, answerTokens: Int = 1024, keepRatio: Double = 0.5)
    init(target: RemoteTarget, answerTokens: Int = 1024, keepRatio: Double = 0.5)
    var contextTokens: Int                   // max(256, Int(contextWindow × keepRatio) − answerTokens)
}

public struct EgressPlanBuilder: Sendable {
    init()
    func build(entries: [TaskEntry], question: String, systemPrompt: String? = nil, target: RemoteTarget,
               policy: EscalationPolicy, maxTokens: Int = 1024) throws -> EgressPlan
}
public enum EgressPlanError: Error {
    case mixesUntrustedAndPrivate(untrusted: [TaskEntryID], privateEntries: [TaskEntryID])
    case overBudget(tokens: Int, budget: Int)
}
public struct EgressPlan: Sendable, Equatable {
    let context: String                      // pass as routeAndEscalate's context; already fits, sent unchanged
    let payload: EscalationPayload; let manifest: [EgressManifestEntry]
    let destination: EgressDestination; let budget: EngineBudget
    var includesWeb: Bool; var includesUntrusted: Bool
}
public struct EgressManifestEntry: Sendable, Hashable {
    enum Inclusion: String { case whole, shortened, omitted }
    let entryID: TaskEntryID; let origin: Provenance; let labels: EntryLabels
    let originalTokens: Int; let sentTokens: Int; let redactedCount: Int; let isFramed: Bool; let disposition: Inclusion
}
extension EscalationPolicy {
    var forTaskEgress: EscalationPolicy      // piiRedaction = .allTargets; pass the same value to routeAndEscalate
}
```

### CircuitBreaker

```swift
public struct CircuitBreakerKey: Hashable { init(providerIdentity: String, modelID: String); init(_ target: RemoteTarget) }

public struct CircuitBreaker: Sendable, Equatable {        // pure value; every transition takes now:
    struct Thresholds { init(failureThreshold: Int = 3, failureWindow: TimeInterval = 60,
                             openDuration: TimeInterval = 120, maxOpenDuration: TimeInterval = 600) }
    enum Phase { case closed, open(until: Date), probing }
    struct Ticket: Hashable { let isProbe: Bool }
    enum Admission { case allowed(Ticket), probe(Ticket), refused(until: Date?); var ticket: Ticket? }
    enum Verdict { case success, failure, neutral }
    init(settings: Thresholds = Thresholds())
    private(set) var current: Phase; private(set) var nextOpenDuration: TimeInterval
    mutating func admit(now: Date) -> Admission
    mutating func record(_ verdict: Verdict, ticket: Ticket, now: Date)
    // failure: transport URLErrors (offline, timeout, host not found/unreachable, connection lost, DNS),
    // remoteUnreachable, remoteFailed(-1 | 429 | 5xx). Everything else (cancel, 401/402/403) is neutral.
    static func verdict(for error: any Error) -> Verdict
}
public struct CircuitOpenError: Error { let until: Date? }   // nil while a probe is in flight

public actor CircuitBreakerRegistry {                       // memory only; share one instance
    init(settings: CircuitBreaker.Thresholds = .init(), clock: @escaping @Sendable () -> Date = { Date() })
    func admit(_ key: CircuitBreakerKey) -> CircuitBreaker.Admission
    func record(_ verdict: CircuitBreaker.Verdict, ticket: CircuitBreaker.Ticket, for key: CircuitBreakerKey)
    func record(error: any Error, ticket: CircuitBreaker.Ticket, for key: CircuitBreakerKey)
    func state(for key: CircuitBreakerKey) -> CircuitBreaker
    nonisolated func perform<T: Sendable>(_ key: CircuitBreakerKey,
                                          _ operation: @Sendable () async throws -> T) async throws -> T
}
```

### Plans, routing and TaskOrchestrator

```swift
public enum StepRole: String, Codable { case extract, draft, summarize, review, answer }
public enum EngineChoice: String, Codable { case local, localWithHandoff }
public enum ToolClass: String, Codable, CaseIterable {
    case documents, recall, webSearch, pastedOutput
    var impliedLabels: EntryLabels
}
public enum InputSelector: Codable { case userRequest, sources, output(of: TaskStepID) }
public struct PlanStep: Codable, Identifiable {
    init(id: TaskStepID, role: StepRole, engine: EngineChoice = .local, inputs: [InputSelector],
         allowedTools: Set<ToolClass> = [], allowsEgress: Bool = false)
    var channels: Set<EgressChannel>; var toolLabels: EntryLabels
}
public struct OrchestrationPlan: Codable {
    enum PlanError: Error { case empty, duplicateStep(TaskStepID), handoffWithoutEgress(TaskStepID),
                            missingOutput(step: TaskStepID, of: TaskStepID) }
    init(steps: [PlanStep])
    func validate(sources: [TaskEntry]) throws            // ids, handoff needs egress, TrifectaGuard per step
    func guardSteps(sources: [TaskEntry]) -> [TrifectaGuard.PlannedStep]
}

public struct StepRoutingInput: Equatable {
    init(engine: EngineChoice, hasImage: Bool = false, isTainted: Bool = false, promptTokens: Int = 0,
         localContextWindow: Int = 8192, localDraft: String? = nil, modelDomain: Model.Domain? = nil,
         progress: TaskProgress? = nil)
    var trigger: EscalationReason?                         // size overflow before the draft, low confidence after
}
public enum StepRoute: Equatable { case local, offerRemote(EscalationReason), handoff(EscalationReason) }
public struct RoutingRule {
    init(name: String, _ decision: @escaping @Sendable (StepRoutingInput) -> StepRoute?)
    init(trigger: EscalationTrigger)                       // .handoff(.lowConfidence); .offerRemote when tainted
    let checkedTrigger: EscalationTrigger?
}
public struct RoutingVerdict: Equatable { let ruleName: String?; let route: StepRoute; let firedTrigger: EscalationTrigger? }
public enum EscalationTrigger: Hashable {                  // checked after the local draft
    case firstStep, noProgress(Int), reviewEvery(Int), repeatedState(Int), suspiciousDone
    static let standard: [EscalationTrigger]               // suspiciousDone, repeatedState(3), noProgress(4), reviewEvery(10)
    var ruleName: String
    func fires(on input: StepRoutingInput) -> Bool
}
public struct TaskProgress: Hashable {
    init(entries: [TaskEntry])                             // as if checked after every earlier step
    init(entries: [TaskEntry], checkedThrough: TaskEntryID?)
    init(stepCount: Int, stepsWithoutNewText: Int, latestTextCount: Int, stepsSinceCheck: Int = 1,
         repeatsSinceCheck: Int = 1)
    let stepCount, stepsWithoutNewText, latestTextCount, stepsSinceCheck, repeatsSinceCheck: Int
}
public struct RoutingRuleTable {
    init(rules: [RoutingRule])
    func evaluate(_ input: StepRoutingInput) -> RoutingVerdict   // first match; none = .local
    // imageLocalOnly, localOnlyStep, taintedNeverAuto, sizeOverflow, lowConfidenceHandoff,
    // then one row per EscalationTrigger.standard
    static let standard: RoutingRuleTable
}

public protocol StepExecutor: Sendable {                   // your on-device engines; remote never goes through it
    func run(_ step: PlanStep, inputs: [TaskEntry], question: String) async throws -> StepExecution
}
public struct StepExecution: Equatable {                   // inputs are raw: the executor fits them to its window
    init(text: String, engine: String, usage: TokenUsage? = nil, isCut: Bool = false)
}
public struct TaskRunSettings {
    init(policy: EscalationPolicy, handoffTarget: RemoteTarget?, localBudget: EngineBudget, maxTokens: Int = 1024,
         systemPrompt: String? = nil, modelDomain: Model.Domain? = nil, temperature: Float? = nil,
         reasoning: RemoteReasoning? = nil, usesResponseCache: Bool = true)
}
public struct StepOutcome {
    enum KeptLocalReason: Equatable { case noTarget, policyStayedLocal, declined, breakerOpen(until: Date?),
                                      remoteFailed, egressNotAllowed, refused(UserRequestRefusal), emptyAnswer,
                                      consentUnavailable }
    enum Placement: Equatable { case local, remote(fromCache: Bool), keptLocal(KeptLocalReason) }
    static let failurePhrases: [String]                    // what .suspiciousDone looks for
    let stepID: TaskStepID; let verdict: RoutingVerdict; let disposition: Placement
    let output: TaskEntry; let egress: EgressPlan?
    let localUsage: TokenUsage?; let isCut: Bool           // isCut: a local text that ends at the answer limit
}
public struct TaskTally {
    struct Call { let stepID: TaskStepID; let destination: EgressDestination; let fromCache: Bool
                  let ledgerRecord: CostLedger.Record?             // nil for an offerStep call that left none
                  var costUSD: Decimal? }                          // 0 for a cache hit, nil when unknown
    private(set) var calls: [Call]
    var knownCostUSD: Decimal; var unknownCostCount: Int; var cachedCount: Int
}

@MainActor
public final class TaskOrchestrator {
    // escalator must not be shared with another task (a failed call's cost is read from lastRecord).
    init(store: TaskContextStore, executor: any StepExecutor, escalator: HybridEscalator,
         breakers: CircuitBreakerRegistry? = nil, rules: RoutingRuleTable = .standard,
         builder: EgressPlanBuilder = EgressPlanBuilder())
    let store: TaskContextStore
    private(set) var tally: TaskTally
    func run(_ plan: OrchestrationPlan, question: String, settings: TaskRunSettings, consent: any ConsentGate,
             imageSteps: Set<TaskStepID> = []) async throws -> [StepOutcome]
    func runStep(_ step: PlanStep, question: String, hasImage: Bool = false, settings: TaskRunSettings,
                 consent: any ConsentGate) async throws -> StepOutcome
    // A step planned to be remote: always asks, runs nothing on the device, returns a cancel as .stopped.
    func offerStep(_ step: PlanStep, question: String, settings: TaskRunSettings,
                   consent: any TaskConsentGate) async throws -> RemoteStepResult
}
public struct RemoteStepResult {
    enum Placement: Equatable { case sent(output: TaskEntry, fromCache: Bool), kept(StepOutcome.KeptLocalReason), stopped }
    let disposition: Placement; let egress: EgressPlan?; let consent: EgressConsentResult
    let failure: (any Error)?                              // only with .kept(.remoteFailed)
    let costRecord: CostLedger.Record?                     // also for a failed or stopped call that was billed
    var responseInfo: RemoteResponseInfo?; var wasCalled: Bool; var isFromCache: Bool
}
```

A handoff sends the step's `EgressPlan` context with `policy.forTaskEgress`; a size overflow before any local draft
is always asked, even for the LAN under `.autoWithConsentMemory`. A declined offer, an open breaker or a failed call
keeps the local draft, and so does an answer that is blank without its reasoning (`.emptyAnswer`; the call is still
tallied). A stored remote answer never includes its reasoning. `usesResponseCache: false` covers every remote call.

### Task consent

```swift
@MainActor public protocol TaskConsentGate: Sendable {
    // .approved sends; .notRequired sends only an untainted call; .declined and .notAsked keep it on the device.
    func requestConsent(_ request: TaskConsentRequest) async -> EgressConsentResult
}
public struct TaskConsentRequest: Sendable {
    init(target: RemoteTarget, stepID: TaskStepID, egress: EgressPlan, offer: EscalationOffer, isTainted: Bool,
         allowance: TaskAllowance? = nil, isLimitReached: Bool = false)
    let target: RemoteTarget; let stepID: TaskStepID; let egress: EgressPlan; let offer: EscalationOffer
    let isTainted: Bool; var allowance: TaskAllowance?; var isLimitReached: Bool
}
public struct TaskAllowance: Sendable, Equatable {
    init(key: CircuitBreakerKey, approvedTokens: Int, usedTokens: Int = 0, approvedCostUSD: Decimal?,
         usedCostUSD: Decimal = 0)                         // approvedCostUSD nil: only tokens count
    let key: CircuitBreakerKey
    internal(set) var approvedTokens: Int; internal(set) var usedTokens: Int
    internal(set) var approvedCostUSD: Decimal?; internal(set) var usedCostUSD: Decimal
}
@MainActor public final class AllowanceConsentGate: TaskConsentGate {   // one per task
    init(presenter: any TaskConsentGate, plannedRemoteCalls: Int)
    private(set) var allowance: TaskAllowance?
}
```

The first untainted call asks for its size and cost times `plannedRemoteCalls`. A later one to the same target that
fits gets `.notRequired`; one that does not fit asks with `isLimitReached`, and approval adds that call only. A tainted
call always asks and leaves the allowance as it was. A call counts when it is let through, even if it then fails.

### TaskRun and TaskTemplate

```swift
public struct TaskTemplate: Sendable, Hashable {
    enum Fallback { case keepPrevious(TaskStepID), runOnDevice }
    init(plan: OrchestrationPlan, fallbacks: [TaskStepID: Fallback] = [:])   // missing = .runOnDevice
    let plan: OrchestrationPlan
    func fallback(for stepID: TaskStepID) -> Fallback
    static let draftAndReview: TaskTemplate                // borrador (local) → revision (remote)
    static let diagnoseOutput: TaskTemplate                // extracto (local, reads .sources) → respuesta (remote)
}
extension PlanStep { var keptOnDevice: PlanStep }          // same step, .local and no egress
extension RemoteTarget {                                   // about contextTokens of context, whatever the window
    func cappedForTask(contextTokens: Int = 2000, answerTokens: Int, keepRatio: Double) -> RemoteTarget
}

@MainActor public final class TaskRun {                    // call run once per instance
    // instructions: system prompt per step. settings: read again right before each step.
    init(template: TaskTemplate, orchestrator: TaskOrchestrator, instructions: [TaskStepID: String] = [:],
         settings: @escaping @MainActor () -> TaskRunSettings, gate: any TaskConsentGate)
    func run(question: String, onEvent: @escaping @MainActor (TaskRunEvent) -> Void = { _ in }) async -> TaskRunResult
}
public enum TaskRunEvent { case started(TaskStepID, isRemote: Bool), finished(TaskStepRecord) }
public struct TaskRunResult {
    enum Completion { case finished, stopped, failed(any Error) }
    let ending: Completion; let answer: TaskEntry?         // last completed output, also when stopped or failed
    let isReviewed: Bool; let steps: [TaskStepRecord]; let tally: TaskTally; let trace: RunTrace
}
public struct TaskStepRecord {
    let stepID: TaskStepID; let role: StepRole; let output: TaskEntry?; let remoteAttempt: RemoteStepResult?
    let localUsage: TokenUsage?; let isCut: Bool; let isStopped: Bool; let failure: (any Error)?
    var origin: Provenance?; var labels: EntryLabels?; var text: String?; var usage: TokenUsage?
    var costState: TaskStepCostState?; var keptReason: StepOutcome.KeptLocalReason?; var manifest: [EgressManifestEntry]
}
public enum TaskStepCostState: Equatable { case onDevice, cached, known(Decimal), unknown }   // unknown: also a call with no record
```

Put only outside content, such as a paste, in the store before `run`; the request is the `question` of every step, not
an entry. A cancel, `CancellationError` or `GenerationInterrupted` ends the run as `.stopped` and starts no fallback.
Both built-in templates make at most one remote call.

### RunTrace

```swift
public struct RunTrace: Sendable, Equatable, Codable {     // in memory; written only by RunTraceExporter
    init(taskID: UUID = UUID())
    let taskID: UUID
    private(set) var lines: [RunTraceLine]; private(set) var verdicts: [StepVerdict]
    mutating func recordTask(goal: String, at date: Date = Date())
    mutating func recordStep(_ stepID: TaskStepID?, origin: Provenance, text: String, entryID: TaskEntryID? = nil,
                             at date: Date = Date())
    mutating func recordStep(_ entry: TaskEntry, at date: Date = Date())
    @discardableResult mutating func recordLLMCall(stepID: TaskStepID?, engine: String, systemPrompt: String?,
                                                   source: LLMCallSource, at date: Date = Date()) -> UUID
    mutating func recordEgress(stepID: TaskStepID?, plan: EgressPlan, consent: EgressConsentResult, at date: Date = Date())
    mutating func recordVerdict(stepID: TaskStepID, rating: StepVerdict.Rating, note: String? = nil, at date: Date = Date())
}
public enum LLMCallSource { case cache, engine(ledgerRecordID: UUID?, usage: TokenUsage?) }  // nil usage is left out
public enum EgressConsentResult: String, Codable { case approved, declined, notRequired, notAsked }
public struct RunTraceLine: Codable {                       // one steps.jsonl line: {n, t, kind, …}
    enum LineKind: String { case task, step, llm, egress, verdict }
    enum LineEvent { case task(TaskEvent), step(StepEvent), llm(LLMEvent), egress(EgressEvent), verdict(StepVerdict) }
    let n: Int; let t: Date; let event: LineEvent; var kind: LineKind
}
// Event payloads: TaskEvent, StepEvent, LLMEvent, TraceUsage, EgressEvent, TraceManifestEntry.
public struct StepVerdict: Codable { enum Rating: String { case good, partial, bad }
                                     let stepID: String; let outcome: Rating; let note: String?; let date: Date }

public struct RunTraceExporter: Sendable {
    static let stepsFileName = "steps.jsonl"; static let reviewFileName = "review.json"
    struct Export: Equatable { let folder, stepsFile, reviewFile: URL; let maskedCount: Int }
    init()
    @discardableResult func export(_ trace: RunTrace, to folder: URL) throws -> Export
    func mask(_ text: String) -> (text: String, count: Int)
    static func decodeLines(_ data: Data) throws -> [RunTraceLine]
}
```

Masking is best-effort: escapes and invisible characters are removed, then `PIIRedactor` patterns and IPv4
addresses are replaced. Usernames, paths, hostnames, IPv6 addresses and keys that match no known pattern are written as
they are.

## iPhone workers (Mac assistant)

Types under `Sources/TonamoxCore/Remote/Workers/` behind the TonamoxExample **iPhones** tab
([guide](../guide/distributed.md#iphone-workers-the-mac-assistant-example-app)). Not run against a real iPhone yet.
Keys are never part of any `description`, mirror or error.

### WorkerHTTPClient and WorkerAPI

```swift
public struct WorkerHTTPClient: Sendable {           // non-streaming HTTP/1.1 over a ready NWConnection
    static let defaultTimeout: Duration              // 60 s
    static let maxHeadBytes: Int; static let maxBodyBytes: Int
    init(hostPort: UInt16 = 47830, timeout: Duration = defaultTimeout)
    func send(_ request: WorkerHTTPRequest, over connection: NWConnection) async throws -> WorkerHTTPResponse
    func send(_ request: WorkerHTTPRequest,          // connects and sends within one timeout
              connect: @escaping @Sendable () async throws -> NWConnection) async throws -> WorkerHTTPResponse
}
public struct WorkerHTTPRequest { init(method: String, path: String, body: Data? = nil, apiKey: String? = nil) }
public struct WorkerHTTPResponse { let status: Int; let headers: [String: String]; let body: Data
                                   var retryAfter: Int? { get }; var errorCode: String? { get } }
public enum WorkerHTTPError: Error { /* closedBeforeResponse, timedOut, truncatedBody, … */ var message: String }

public struct WorkerAPI: Sendable {                  // one fresh connection per request
    init(http: WorkerHTTPClient = WorkerHTTPClient(), connect: @escaping @Sendable () async throws -> NWConnection)
    func checkKeyRequired() async throws             // keyless /v1/models must answer 401
    func models(apiKey: String) async throws -> [WorkerModel]
    func checkedModel(id: String? = nil, apiKey: String) async throws -> WorkerModel  // 401 probe, then on_device
    func complete(model: String, prompt: String, maxTokens: Int, apiKey: String) async throws -> WorkerCompletion
    func chatCompletion(body: Data, apiKey: String) async throws -> WorkerHTTPResponse  // a prepared body, any status
}
public struct WorkerModel { let id: String; let contextLength: Int?; let egressKind: String?; var isOnDevice: Bool }
public struct WorkerCompletion { let text: String; let reasoning: String?; let finishReason: String?
                                 let promptTokens: Int?; let completionTokens: Int?; let wallTime: Duration }
public enum WorkerFailure: Error {                   // 401, 421, 404 model_not_found, 429/503 codes, egress, …
    var message: String                              // worded for an iPhone
    static func from(_ response: WorkerHTTPResponse) -> WorkerFailure
}
```

### WorkerEndpoint and WorkerSmokeVerdict

```swift
public struct WorkerEndpoint: Codable, Identifiable {  // no secret in the value
    static let defaultPort: UInt16                     // 47830
    var name: String; let udid: String; let port: UInt16; let keychainAccount: String  // "worker.iphone.<udid>"
    var keyID: UUID?; var keyLabel: String?; var servedModelID: String?; var sideTag: String?
    private(set) var strayKeyIDs: [UUID]?
    init(name: String, udid: String, port: UInt16 = defaultPort)
    func storeKey(_ secret: String) throws; func readKey() -> String?; var hasKey: Bool; func forgetKey()
    mutating func recordLink(keyID: UUID, label: String); mutating func recordStrayKey(_ id: UUID)
    func modelChanged(to model: WorkerModel) -> Bool
}
public enum WorkerSmokeVerdict { case passed, thinkingActive, emptyReply
                                 init(_ completion: WorkerCompletion); var message: String; var blocks: Bool }
```

### WiredLimit and WiredLimitChange

```swift
public enum WiredLimit {
    static let sysctlName: String                      // "iogpu.wired_limit_mb"
    static let suggestedMegabytes: Int                 // 27648
    static func parse(_ output: String) -> Int?        // `sysctl` or `sysctl -n` output
    static func setCommand(megabytes: Int) -> String   // "sudo sysctl iogpu.wired_limit_mb=<MB>", shown, never run
    static func target(_ text: String, physicalMemoryMB: Int) -> Int?
    static func read() -> Int?                         // macOS: /usr/sbin/sysctl -n, no root
    static func bootSession() -> String?               // macOS: kern.bootsessionuuid
}
public struct WiredLimitChange: Codable {
    enum Stage { case awaitingChange, changed }
    enum Event { case none, changed(Int), restored, rebooted }
    let before: Int; let target: Int; private(set) var phase: Stage; let bootSession: String?
    init?(before: Int, target: Int, bootSession: String?)    // nil when target == before
    var setCommand: String; var restoreCommand: String; var needsRestore: Bool
    mutating func observe(_ current: Int?, bootSession now: String?) -> Event
}
```

`observe` returns `.rebooted` in either stage when both boot sessions are known and differ: the reboot already put the
boot value back, so the caller drops the change. Records saved without `bootSession` still decode and cannot detect
a reboot.

### LocalServe

```swift
public enum LocalServe {                               // a `tonamox serve` you started by hand
    static let command: String                         // "tonamox"
    static func parseListeners(_ output: String) -> [LocalServeListener]  // `lsof -F pcn`
    static func port(in listeners: [LocalServeListener]) -> Result<UInt16, LocalServeError>
    static func key(fromHeaderLine text: String) -> String?
    static var defaultKeyFile: URL
    static func readKey(at url: URL) throws(LocalServeError) -> String  // O_NOFOLLOW, this user, mode 600
    static func listeners() async -> [LocalServeListener]?  // macOS: lsof; cancel terminates it, 30 s deadline
    static func connect(port: UInt16, timeout: Duration = .seconds(5)) async throws -> NWConnection
    static func checkedServer(keyFile: URL = defaultKeyFile, timeout: Duration = .seconds(30),
                              listeners: @Sendable () async -> [LocalServeListener]?) async throws -> LocalServeTarget
    static func message(for error: any Error) -> String         // worded for the Mac's server
    static func message(for verdict: WorkerSmokeVerdict) -> String
}
public struct LocalServeListener { let pid: Int32; let command: String; let address: String }
public enum LocalServeError: Error { /* lookupFailed, notRunning, several, staleKey, … */ var message: String }
public struct LocalServeTarget {                       // key redacted in description and mirror
    let port: UInt16; let model: WorkerModel
    func complete(prompt: String, maxTokens: Int) async throws -> WorkerCompletion
    func chatCompletion(body: Data) async throws -> WorkerHTTPResponse   // a prepared body, any status
}
```

`checkedServer` throws `CancellationError` when cancelled during or after the lookup and never reads the key file
then.

### Labelled classification

Runs a set of labelled texts against a worker and, optionally, a reference server, and compares accuracy and time.
Error messages are in Spanish.

```swift
public struct ClassificationSet: Sendable, Equatable {      // JSON with `tasks` and `items`
    init(data: Data) throws(ClassificationSetError)
    static func load(from url: URL) throws(ClassificationSetError) -> ClassificationSet   // at most maxFileBytes (4 MiB)
    let tasks: [String: ClassificationTask]                 // definition, labels
    let items: [ClassificationItem]                         // task, text, gold
    let sha: String                                         // first 16 hex digits of the file's SHA-256
    static let registeredG1SHA: String; var isRegisteredG1: Bool
}
public enum ClassificationRunLabel: String { case g1, quickCheck }   // .g1 only with the registered set

public struct ClassificationRunner: Sendable {
    typealias Send = @Sendable (Data) async throws -> WorkerHTTPResponse     // e.g. WorkerAPI.chatCompletion
    typealias Sleep = @Sendable (Duration) async throws -> Void
    init(send: @escaping Send, sleep: @escaping Sleep = { try await Task.sleep(for: $0) })
    static func check(_ set: ClassificationSet, label: ClassificationRunLabel, runs: Int) throws(ClassificationRunError)
    // One warm-up request, then `runs` passes over every item in order; waits and repeats after 429 rate_limited
    func run(_ set: ClassificationSet, model: String, side: String, label: ClassificationRunLabel, runs: Int,
             progress: @Sendable (ClassificationProgress) async -> Void = { _ in }) async throws -> ClassificationSideLog
}
public enum ClassificationSpec {                            // the fixed prompt, body, limits and answer rules
    static let system: String; static let warmUp: ClassificationItem; static let maxTokens: Int   // 16
    static let timeout: Duration; static let attempts: Int  // 60 s; 4
    static let defaultRetryAfter: Double; static let maxRetryAfter: Double                         // 60 s; 3600 s
    static func prompt(for item: ClassificationItem, task: ClassificationTask) -> String
    static func body(model: String, item: ClassificationItem, task: ClassificationTask) throws -> Data
    static func normalise(_ answer: String) -> String
    static func isValid(reasoning: String?, finishReason: String?, label: String, labels: [String]) -> Bool
}

public struct ClassificationProgress { let run: Int; let runs: Int; let done: Int; let items: Int
                                       let waiting: Double? }   // seconds of a rate-limit wait in progress
// Each error has a `message`:
public enum ClassificationSetError: Error { case unreadable, malformed, empty, unknownTask(String) }
public enum ClassificationRunError: Error { case notRegisteredSet(String), noRuns }
public enum ClassificationReportError: Error { case malformedLog, noMeta, noCompleteRun
                                               case differentSet(reference: String, side: String) }

public enum ClassificationComparisonRun {                   // a measured side and, optionally, a reference
    struct Target { init(name: String, model: String, runner: ClassificationRunner) }
    typealias Progress = @Sendable (_ side: String, ClassificationProgress?) async -> Void
    static func run(_ set: ClassificationSet, label: ClassificationRunLabel, runs: Int, measured: Target,
                    reference: (@Sendable () async throws -> Target)?,
                    progress: @escaping Progress = { _, _ in }) async throws -> ClassificationOutcome
}
public struct ClassificationOutcome {
    let label: ClassificationRunLabel; let setSHA: String; let measured: ClassificationSideResult
    let reference: ClassificationSideResult?; let comparison: ClassificationComparison?
    let referenceProblem: String?                           // why the reference has no result; the measured side is kept
    var title: String
}
public struct ClassificationSideResult { let name: String; let log: ClassificationSideLog
                                         let summary: ClassificationSideSummary }
public struct ClassificationSideLog {                       // meta, warmUp, jobs, runEnds
    init(meta: ClassificationMeta? = nil)
    func jsonLines() throws -> String; static func parse(_ text: String) throws -> ClassificationSideLog
}
public struct ClassificationSideSummary {                   // medians over the finished runs, and perRun
    init(_ log: ClassificationSideLog) throws(ClassificationReportError)
    let wallMedian: Double; let accuracyMedian: Double; let accuracyCI95: [Double]
    let failedMedian: Double; let invalidMedian: Double; let perRun: [ClassificationRunStats]
}
public struct ClassificationComparison { let reference: ClassificationSideSummary; let side: ClassificationSideSummary
                                         let agreement: Double; let gate: ClassificationGate }
public struct ClassificationGate {                          // pass needs all four
    let timeAtMostHalf: Bool; let accuracyAtLeast80: Bool; let accuracyWithin5Points: Bool; let failedAtMost3: Bool
    var pass: Bool
}
public enum ClassificationReport {
    static func wilson(_ successes: Int, _ count: Int, z: Double = 1.96) -> (low: Double, high: Double)
    static func compare(side: ClassificationSideSummary, reference: ClassificationSideSummary)
        throws(ClassificationReportError) -> ClassificationComparison
    static func json(reference: ClassificationSideSummary, comparisons: [ClassificationComparison]) throws -> Data
}
public enum ClassificationExport {                          // one JSONL file per side, and report.json with a reference
    static let reportName: String
    static func files(for outcome: ClassificationOutcome) throws -> [(name: String, data: Data)]
    static func write(_ outcome: ClassificationOutcome, to directory: URL) throws   // never overwrites
}
public enum ClassificationSideName {                        // the side names files are exported under
    static let reference: String; static let fallback: String; static let maxLength: Int   // "mac", "iphone", 40
    static func problem(_ name: String) -> String?; static func usable(_ saved: String?) -> String
}
```
