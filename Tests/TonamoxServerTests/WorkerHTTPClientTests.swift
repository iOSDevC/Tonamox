import Darwin
import Foundation
import Network
import Synchronization
import Testing
@testable import TonamoxCore
@testable import TonamoxServer
import TonamoxTestSupport

/// Answers every connection on 127.0.0.1 with fixed bytes, then closes; records what each client sent.
final class CannedResponder: Sendable {
    let port: UInt16
    private let listener: Int32
    private let reply: Data
    private let received = Mutex<[Data]>([])

    init(_ reply: String) throws {
        self.reply = Data(reply.utf8)
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) }
        }
        try #require(bound == 0)
        try #require(Darwin.listen(descriptor, 8) == 0)
        var actual = sockaddr_in()
        var length = size
        _ = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        listener = descriptor
        port = UInt16(bigEndian: actual.sin_port)
        let server = self
        Thread.detachNewThread { server.acceptLoop() }
    }

    var requests: [String] {
        received.withLock { $0.map { String(decoding: $0, as: UTF8.self) } }
    }

    func stop() {
        Darwin.close(listener)
    }

    private func acceptLoop() {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            serve(client)
        }
    }

    /// Reads the head (and a declared body) before answering, so the client's write never meets a reset.
    private func serve(_ client: Int32) {
        var request = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while !Self.isComplete(request) {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(client, $0.baseAddress!, 4096) }
            guard count > 0 else { break }
            request.append(contentsOf: buffer[0..<count])
        }
        received.withLock { $0.append(request) }
        _ = reply.withUnsafeBytes { Darwin.write(client, $0.baseAddress!, reply.count) }
        Darwin.close(client)
    }

    private static func isComplete(_ request: Data) -> Bool {
        guard let end = request.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let head = String(decoding: request[..<end.lowerBound], as: UTF8.self).lowercased()
        let declared = head.components(separatedBy: "\r\n").first { $0.hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        return request.count - end.upperBound >= declared
    }
}

@Suite("Worker HTTP client", .serialized)
@MainActor
struct WorkerHTTPClientTests {
    private static func loopback(_ port: UInt16) -> @Sendable () async throws -> NWConnection {
        { try await RawHTTPClient.connected(port: port).connection }
    }

    private static func api(_ harness: ServerHarness, timeout: Duration = .seconds(10)) -> WorkerAPI {
        WorkerAPI(http: WorkerHTTPClient(hostPort: harness.port, timeout: timeout), connect: loopback(harness.port))
    }

    @Test func sendsTheExactHostAndNoKeyWithoutOne() async throws {
        let responder = try CannedResponder("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        try await api.checkKeyRequired()
        let head = try #require(responder.requests.first)
        #expect(head.hasPrefix("GET /v1/models HTTP/1.1\r\nHost: 127.0.0.1:47830\r\n"))
        #expect(head.contains("Connection: close\r\n"))
        #expect(!head.lowercased().contains("authorization"))
    }

    @Test func mismatchedHostPortIsMisdirected() async throws {
        let harness = try await ServerHarness.started()
        let wrong: UInt16 = harness.port == 47830 ? 47831 : 47830
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: wrong), connect: Self.loopback(harness.port))
        await #expect(throws: WorkerFailure.misdirected) { try await api.models(apiKey: harness.secret) }
        #expect(try await Self.api(harness).models(apiKey: harness.secret).map(\.id) == ["scripted"])
        await harness.server.stop()
    }

    @Test func checkedModelProbesWithoutKeyThenReadsTheModel() async throws {
        let harness = try await ServerHarness.started(model: ScriptedChatModel(contextLength: 4096))
        let model = try await Self.api(harness).checkedModel(apiKey: harness.secret)
        #expect(model == WorkerModel(id: "scripted", contextLength: 4096, egressKind: "on_device"))
        await #expect(throws: WorkerFailure.modelNotFound) {
            try await Self.api(harness).checkedModel(id: "other", apiKey: harness.secret)
        }
        await harness.server.stop()
    }

    @Test func wrongKeyIsUnauthorized() async throws {
        let harness = try await ServerHarness.started()
        await #expect(throws: WorkerFailure.unauthorized(code: "invalid_api_key")) {
            try await Self.api(harness).models(apiKey: "tnx_wrong")
        }
        await harness.server.stop()
    }

    @Test func keylessSuccessIsRefusedBeforeTheKeyIsSent() async throws {
        let body = #"{"data":[{"id":"m","tonamox":{"egress":{"kind":"on_device"}}}],"object":"list"}"#
        let responder = try CannedResponder("HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        await #expect(throws: WorkerFailure.keyNotRequired) {
            try await api.checkedModel(apiKey: "tnx_secret_canary")
        }
        #expect(responder.requests.count == 1)
        #expect(!responder.requests.joined().contains("tnx_secret_canary"))
    }

    @Test func nonOnDeviceEgressIsRefused() async throws {
        let model = ScriptedChatModel(egress: .cloud(providerName: "x", retentionNote: "y"))
        let harness = try await ServerHarness.started(model: model)
        await #expect(throws: WorkerFailure.egressNotOnDevice("cloud")) {
            try await Self.api(harness).checkedModel(apiKey: harness.secret)
        }
        await harness.server.stop()
    }

    @Test func missingEgressIsRefused() async throws {
        let body = #"{"data":[{"id":"m"}],"object":"list"}"#
        let responder = try CannedResponder("HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        let listed = try await api.models(apiKey: "k")
        #expect(listed == [WorkerModel(id: "m", contextLength: nil, egressKind: nil)])
        #expect(!listed[0].isOnDevice)
    }

    @Test func completionSurfacesFinishReasonUsageAndNoReasoning() async throws {
        let harness = try await ServerHarness.started(model: ScriptedChatModel(pieces: ["a", "b", "c"]))
        let api = Self.api(harness)
        let full = try await api.complete(model: "scripted", prompt: "hola", maxTokens: 16, apiKey: harness.secret)
        #expect(full.text == "abc")
        #expect(full.finishReason == "stop")
        #expect(full.reasoning == nil)
        #expect(full.promptTokens == 5)
        #expect(full.completionTokens == 3)
        let cut = try await api.complete(model: "scripted", prompt: "hola", maxTokens: 2, apiKey: harness.secret)
        #expect(cut.text == "ab")
        #expect(cut.finishReason == "length")
        await harness.server.stop()
    }

    @Test func reasoningContentIsSurfaced() async throws {
        let model = ScriptedChatModel(pieces: ["<think>", "plan", "</think>", "Hola"])
        model.splitsReasoning = true
        let harness = try await ServerHarness.started(model: model)
        let reply = try await Self.api(harness).complete(model: "scripted", prompt: "x", maxTokens: 16,
                                                         apiKey: harness.secret)
        #expect(reply.reasoning?.contains("plan") == true)
        #expect(reply.text == "Hola")
        await harness.server.stop()
    }

    @Test func rateLimitedAndServerBusyAreToldApart() async throws {
        let limited = try await ServerHarness.started { $0.limits.chatRequestsPerMinute = 1 }
        let api = Self.api(limited)
        _ = try await api.complete(model: "scripted", prompt: "x", maxTokens: 4, apiKey: limited.secret)
        await #expect(throws: WorkerFailure.rateLimited(retryAfter: 60)) {
            try await api.complete(model: "scripted", prompt: "x", maxTokens: 4, apiKey: limited.secret)
        }
        await limited.server.stop()

        let harness = try await ServerHarness.started(model: ScriptedChatModel(turnstile: GenerationTurnstile(maxQueued: 0)))
        let turnstile = try #require(harness.server.turnstile(for: "scripted"))
        let appTurn = Task { @MainActor in try await turnstile.run { try await Task.sleep(for: .milliseconds(800)) } }
        #expect(await eventually { turnstile.isBusy })
        await #expect(throws: WorkerFailure.serverBusy(retryAfter: 5)) {
            try await Self.api(harness).complete(model: "scripted", prompt: "x", maxTokens: 4, apiKey: harness.secret)
        }
        try await appTurn.value
        await harness.server.stop()
    }

    @Test func backgroundedAppIs503AppBackgrounded() async throws {
        let model = ScriptedChatModel(pieces: Array(repeating: "tick ", count: 200), delay: .milliseconds(20))
        let harness = try await ServerHarness.started(model: model)
        let api = Self.api(harness)
        let secret = harness.secret
        let call = Task { try await api.complete(model: "scripted", prompt: "x", maxTokens: 500, apiKey: secret) }
        #expect(await eventually { model.running == 1 })
        harness.post(background: true)
        await #expect(throws: WorkerFailure.appBackgrounded) { try await call.value }
        await harness.server.stop()
    }

    @Test func removedModelIs503ModelChangedThen404() async throws {
        let model = ScriptedChatModel(pieces: Array(repeating: "tick ", count: 200), delay: .milliseconds(20))
        let harness = try await ServerHarness.started(model: model)
        let api = Self.api(harness)
        let secret = harness.secret
        let call = Task { try await api.complete(model: "scripted", prompt: "x", maxTokens: 500, apiKey: secret) }
        #expect(await eventually { model.running == 1 })
        harness.server.setModels([])
        await #expect(throws: WorkerFailure.modelChanged) { try await call.value }
        await #expect(throws: WorkerFailure.modelNotFound) {
            try await api.complete(model: "scripted", prompt: "x", maxTokens: 4, apiKey: secret)
        }
        await harness.server.stop()
    }

    @Test func truncatedBodyIsAnErrorNotAShortReply() async throws {
        let responder = try CannedResponder("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n{\"choices\":[]}")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        await #expect(throws: WorkerHTTPError.truncatedBody(expected: 100, received: 14)) {
            try await api.complete(model: "m", prompt: "x", maxTokens: 4, apiKey: "k")
        }
    }

    @Test func answerWithoutContentLengthIsRefused() async throws {
        let responder = try CannedResponder("HTTP/1.1 200 OK\r\n\r\n{}")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        await #expect(throws: WorkerHTTPError.missingContentLength) { try await api.models(apiKey: "k") }
    }

    @Test func silentServerTimesOut() async throws {
        let model = ScriptedChatModel(pieces: Array(repeating: "tick ", count: 200), delay: .milliseconds(50))
        let harness = try await ServerHarness.started(model: model)
        let api = Self.api(harness, timeout: .milliseconds(300))
        let started = ContinuousClock.now
        await #expect(throws: WorkerHTTPError.timedOut) {
            try await api.complete(model: "scripted", prompt: "x", maxTokens: 500, apiKey: harness.secret)
        }
        #expect(ContinuousClock.now - started < .seconds(5))
        await harness.server.stop()
    }

    /// A connect that ignores cancellation and answers only after `delay` (a usbmux Connect usbmuxd sits on).
    private static func stuckConnect(_ delay: Duration) -> @Sendable () async throws -> NWConnection {
        {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(Int(delay.components.seconds))) {
                    continuation.resume()
                }
            }
            throw WorkerHTTPError.closedBeforeResponse
        }
    }

    @Test func theRequestLimitCoversAConnectThatNeverAnswers() async throws {
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830, timeout: .milliseconds(300)),
                            connect: Self.stuckConnect(.seconds(3)))
        let started = ContinuousClock.now
        await #expect(throws: WorkerHTTPError.timedOut) { try await api.checkKeyRequired() }
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    @Test func cancellingEndsARequestStillConnecting() async throws {
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830, timeout: .seconds(60)),
                            connect: Self.stuckConnect(.seconds(3)))
        let call = Task { try await api.checkKeyRequired() }
        try await Task.sleep(for: .milliseconds(100))
        let started = ContinuousClock.now
        call.cancel()
        await #expect(throws: CancellationError.self) { try await call.value }
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    @Test func closedWithoutAnswerIsItsOwnError() async throws {
        let responder = try CannedResponder("")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        await #expect(throws: WorkerHTTPError.closedBeforeResponse) { try await api.checkKeyRequired() }
    }

    @Test func phoneSuppliedErrorCodeIsMadePrintable() async throws {
        let body = "{\"error\":{\"code\":\"bad\\u001b[31m\\u2028code\"}}"
        let responder = try CannedResponder("HTTP/1.1 401 Unauthorized\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        await #expect(throws: WorkerFailure.unauthorized(code: "bad[31mcode")) { try await api.models(apiKey: "k") }
    }

    @Test func cancellingTheCallerEndsAPendingRequest() async throws {
        let model = ScriptedChatModel(pieces: Array(repeating: "tick ", count: 200), delay: .milliseconds(50))
        let harness = try await ServerHarness.started(model: model)
        let api = Self.api(harness, timeout: .seconds(60))
        let secret = harness.secret
        let call = Task { try await api.complete(model: "scripted", prompt: "x", maxTokens: 500, apiKey: secret) }
        #expect(await eventually { model.running == 1 })
        let started = ContinuousClock.now
        call.cancel()
        await #expect(throws: CancellationError.self) { try await call.value }
        #expect(ContinuousClock.now - started < .seconds(3))
        await harness.server.stop()
    }

    @Test func callerCancellationIsReportedAsCancellationWhicheverErrorWins() {
        let raced: [any Error] = [WorkerHTTPError.closedBeforeResponse, WorkerHTTPError.transport("ECANCELED"),
                                  CancellationError()]
        for error in raced {
            #expect(WorkerHTTPClient.surfaced(error, expired: false, cancelled: true) is CancellationError)
            #expect(WorkerHTTPClient.surfaced(error, expired: true, cancelled: true) as? WorkerHTTPError == .timedOut)
        }
        let plain = WorkerHTTPClient.surfaced(WorkerHTTPError.closedBeforeResponse, expired: false, cancelled: false)
        #expect(plain as? WorkerHTTPError == .closedBeforeResponse)
    }

    @Test func keyWithLineBreakIsRefusedBeforeAnyByteIsSent() async throws {
        let responder = try CannedResponder("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n")
        defer { responder.stop() }
        let api = WorkerAPI(http: WorkerHTTPClient(hostPort: 47830), connect: Self.loopback(responder.port))
        for key in ["tnx_a\r\nX-Injected: 1", "tnx_a\nb", "tnx a", "", "tnx_\u{7F}"] {
            await #expect(throws: WorkerHTTPError.invalidRequestField) { try await api.models(apiKey: key) }
        }
        #expect(responder.requests.allSatisfy { $0.isEmpty })
        #expect(throws: WorkerHTTPError.invalidRequestField) {
            try WorkerHTTPClient().requestBytes(WorkerHTTPRequest(method: "GET", path: "/v1/models\r\nX: 1"))
        }
    }

    @Test func headSizeIsBoundedWhereverItsTerminatorLands() throws {
        let max = WorkerHTTPClient.maxHeadBytes
        let terminator = Data("\r\n\r\n".utf8)
        let atLimit = Data(repeating: 0x41, count: max) + terminator
        #expect(try WorkerHTTPClient.headEnd(in: atLimit)?.lowerBound == max)
        #expect(throws: WorkerHTTPError.headTooLarge) {
            try WorkerHTTPClient.headEnd(in: Data(repeating: 0x41, count: max + 1) + terminator)
        }
        let bigBody = Data(repeating: 0x41, count: 100) + terminator + Data(repeating: 0x42, count: 4 * max)
        #expect(try WorkerHTTPClient.headEnd(in: bigBody)?.lowerBound == 100)
        #expect(try WorkerHTTPClient.headEnd(in: Data(repeating: 0x41, count: max) + Data("\r\n\r".utf8)) == nil)
        #expect(throws: WorkerHTTPError.headTooLarge) {
            try WorkerHTTPClient.headEnd(in: Data(repeating: 0x41, count: max + 1) + Data("\r\n\r".utf8))
        }
    }

    @Test func keyNeverAppearsInARequestDescription() throws {
        let request = WorkerHTTPRequest(method: "GET", path: "/v1/models", apiKey: "tnx_secret_canary")
        var dumped = ""
        dump(request, to: &dumped)
        for text in [String(describing: request), String(reflecting: request), dumped] {
            #expect(!text.contains("tnx_secret_canary"))
        }
        let bytes = String(decoding: try WorkerHTTPClient(hostPort: 1).requestBytes(request), as: UTF8.self)
        #expect(bytes.contains("Authorization: Bearer tnx_secret_canary\r\n"))
    }
}
