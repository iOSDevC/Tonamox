import Foundation
import LocalLLMClientLlama
import Testing
@testable import TonamoxCore

/// Handles that share one loaded GGUF, on a fake engine: one load, turns in order, and what belongs to each handle.
@MainActor
struct GGUFSharedContextTests {
    private typealias Handle = any SamplingSiblingBackend & InferenceBackend
    enum Kind: CaseIterable { case llamaCpp, layerStreaming }

    private static let cold = SamplingSettings(temperature: 0.2, topP: 0.95)
    private static let hot = SamplingSettings(temperature: 0.9, topP: 0.5)

    private let folder: SparseGGUFFolder
    private let model: Model
    private let log = EngineLog()

    init() throws {
        folder = try SparseGGUFFolder()
        let file = folder.root.appendingPathComponent("shared.gguf")
        try Data("placeholder".utf8).write(to: file)
        model = try #require(Model.from(.localFile(file)))
    }

    private func newBackend(_ kind: Kind, tools: [any LLMTool] = []) -> Handle {
        let log = log
        let loader: GGUFLoadedModel.EngineLoader = { _, _, _, _ in
            await Task.yield()
            return SharedTurnEngine(log: log)
        }
        switch kind {
        case .llamaCpp: return LlamaCppBackend(model: model, sampling: Self.cold, tools: tools, loadEngine: loader)
        case .layerStreaming:
            return LayerStreamingBackend(model: model, sampling: Self.cold, tools: tools, loadEngine: loader)
        }
    }

    private func newPair(_ kind: Kind) async throws -> (first: Handle, second: Handle) {
        let first = newBackend(kind)
        try await first.load { _ in }
        let second = try #require(first.sibling(sampling: Self.hot) as? Handle)
        return (first, second)
    }

    private func reply(of backend: any InferenceBackend, maxTokens: Int = 8) async throws -> String {
        try await backend.generate(prompt: "Hi", systemPrompt: nil, maxTokens: maxTokens) { _ in }
    }

    /// Returns once `count` turns have reached the engine.
    private func waitForTurns(_ count: Int) async {
        while log.samplings.count < count { await Task.yield() }
    }

    @Test(arguments: Kind.allCases)
    func aSiblingLoadsNothingAndKeepsItsOwnSampling(_ kind: Kind) async throws {
        let (first, second) = try await newPair(kind)
        #expect(second.isLoaded)
        #expect(second.contextWindow == first.contextWindow)
        #expect(first.sharesWeights(with: second) && second.sharesWeights(with: first))
        for backend in [first, second, first] { _ = try await reply(of: backend) }
        #expect(log.samplings == [Self.cold, Self.hot, Self.cold])
        #expect(log.engines == 1)
    }

    @Test(arguments: Kind.allCases)
    func overlappingTurnsTakeTurnsWithTheirOwnValuesAndStatistics(_ kind: Kind) async throws {
        let (first, second) = try await newPair(kind)
        let pause = AsyncStream<Void>.makeStream()
        log.pause = pause.stream
        let slow = Task { try await reply(of: first, maxTokens: 2) }
        await waitForTurns(1)
        let queued = Task { try await reply(of: second, maxTokens: 5) }
        for _ in 0..<20 { await Task.yield() }
        #expect(log.samplings == [Self.cold], "the second turn waits")
        pause.continuation.finish()
        #expect(try await slow.value == "0.2 0.2 ")
        #expect(try await queued.value == "0.9 0.9 0.9 0.9 0.9 ")
        #expect(log.samplings == [Self.cold, Self.hot])
        #expect(!log.overlapped)
        #expect(first.lastGenerationStats?.generatedTokens != second.lastGenerationStats?.generatedTokens)
        let earlier = first.lastGenerationStats
        _ = try await reply(of: second)
        #expect(first.lastGenerationStats == earlier)
    }

    @Test(arguments: Kind.allCases)
    func onlyTheLastHandleToLeaveFreesTheEngine(_ kind: Kind) async throws {
        let (first, second) = try await newPair(kind)
        first.unload()
        first.unload()
        #expect(!first.isLoaded && first.contextWindow == nil)
        #expect(!first.sharesWeights(with: second))
        #expect(log.engines == 1)
        #expect(try await reply(of: second, maxTokens: 1) == "0.9 ")
        await #expect(throws: TonamoxError.self) { _ = try await reply(of: first) }

        second.unload()
        #expect(log.engines == 0)
        #expect(await second.awaitRelease(timeout: .zero) == .released)
        #expect(second.sibling(sampling: Self.cold) == nil)
    }

    @Test(arguments: Kind.allCases)
    func aReleasedHandleJoinsWhatAnotherStillHoldsAndLoadsOtherwise(_ kind: Kind) async throws {
        let (first, second) = try await newPair(kind)
        first.unload()
        try await first.load { _ in }
        #expect(log.loads == 1)
        second.unload()
        #expect(try await reply(of: first, maxTokens: 1) == "0.2 ")
        first.unload()
        try await first.load { _ in }
        #expect(log.loads == 2)
        #expect(log.engines == 1)
    }

    @Test(arguments: Kind.allCases)
    func aHandleReleasedWhileItsTurnWaitsDecodesNothing(_ kind: Kind) async throws {
        let (first, second) = try await newPair(kind)
        let pause = AsyncStream<Void>.makeStream()
        log.pause = pause.stream
        let slow = Task { try await reply(of: first) }
        await waitForTurns(1)
        let queued = Task { try await reply(of: second) }
        for _ in 0..<20 { await Task.yield() }
        second.unload()
        pause.continuation.finish()
        _ = try await slow.value
        await #expect(throws: TonamoxError.self) { _ = try await queued.value }
        #expect(log.samplings == [Self.cold])
        #expect(first.isLoaded)
    }

    @Test(arguments: Kind.allCases)
    func twoLoadsOfOneHandleKeepOneEngine(_ kind: Kind) async throws {
        let backend = newBackend(kind)
        let loads = (0..<2).map { _ in Task { try await backend.load { _ in } } }
        for load in loads { try await load.value }
        #expect(log.loads == 2)
        #expect(log.engines == 1)
        _ = try await reply(of: backend)
        #expect(log.answering == [1], "the first engine stays: a turn may already use it")
        backend.unload()
        #expect(log.engines == 0)
    }

    @Test(arguments: Kind.allCases)
    func aHandleWithToolsOrWithoutAModelHasNoSibling(_ kind: Kind) async throws {
        #expect(newBackend(kind).sibling(sampling: Self.hot) == nil)
        let tooled = newBackend(kind, tools: [NoOpTool()])
        try await tooled.load { _ in }
        #expect(tooled.isLoaded)
        #expect(tooled.sibling(sampling: Self.hot) == nil)
    }

    @Test func aSiblingsConstrainedCallsUseItsOwnSampling() async throws {
        let (first, second) = try await newPair(.llamaCpp)
        let parameters = try [first, second].map {
            try #require($0 as? LlamaCppBackend).constrainedParameter(window: 1024, format: .json)
        }
        #expect(parameters.map(\.temperature) == [0.2, 0.9])
        #expect(parameters.map(\.topP) == [0.95, 0.5])
    }

    @Test func aSiblingsRuntimeReportHasItsOwnSampling() async throws {
        let (first, second) = try await newPair(.llamaCpp)
        let reports = [first, second].map { ($0 as? any RuntimeReporting)?.runtimeReport }
        #expect(reports.map { $0?.temperature } == [0.2, 0.9])
        #expect(reports.map { $0?.topP } == [0.95, 0.5])
        #expect(reports.map { $0?.minP } == [0.05, 0.5])
    }
}

// MARK: - Fixtures

@MainActor
private final class EngineLog {
    var loads = 0
    /// Engines alive. Unchecked: a test's engines are freed on the main actor.
    nonisolated(unsafe) var engines = 0
    var samplings: [SamplingSettings] = []
    /// The load number of the engine of each turn.
    var answering: [Int] = []
    var overlapped = false
    /// The next turn ends when this does.
    var pause: AsyncStream<Void>?
}

/// Replies with `maxTokens` pieces that name the turn's temperature.
@MainActor
private final class SharedTurnEngine: GGUFTurnEngine {
    let renderer = LlamaPromptRenderer(template: nil)
    let lastHistory: [LlamaChatMessage] = []
    let rebuildCount = 0
    let isIdle = true
    let modelResources: AnyObject? = nil
    private let log: EngineLog
    private let number: Int
    private var isRunning = false

    init(log: EngineLog) {
        self.log = log
        log.loads += 1
        number = log.loads
        log.engines += 1
    }

    deinit { log.engines -= 1 }

    func respond(to messages: [LlamaChatMessage], sampling: SamplingSettings, maxTokens: Int,
                 reasoning: ReasoningPlan, toolLoop: ToolLoopContext, shouldStop: ((Int) -> Bool)?,
                 onPiece: (String) -> Void) async throws -> GGUFTurnReply {
        log.overlapped = log.overlapped || isRunning
        isRunning = true
        defer { isRunning = false }
        log.samplings.append(sampling)
        log.answering.append(number)
        if let pause = log.pause {
            log.pause = nil
            for await _ in pause {}
        }
        await Task.yield()
        var text = ""
        for _ in 0..<maxTokens {
            let piece = "\(sampling.temperature) "
            onPiece(piece)
            text += piece
        }
        return GGUFTurnReply(text: text, prompt: "Hi", history: messages)
    }
}

private struct NoOpTool: LLMTool {
    struct Arguments: Decodable, ToolSchemaGeneratable {
        static var argumentsSchema: LLMToolArgumentsSchema { [:] }
    }

    let name = "noop"
    let description = "noop"
    func call(arguments: Arguments) async throws -> ToolOutput { ToolOutput(data: ["ok": true]) }
}
