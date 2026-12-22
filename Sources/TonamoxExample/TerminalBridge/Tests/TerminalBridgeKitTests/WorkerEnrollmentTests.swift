import Foundation
import Synchronization
import Testing
@testable import TerminalBridgeKit

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private let testSecret = "tnx_SECRETVALUE0123456789abcdefghijklmnopqrstu"

private func requestFrame(name: String = "Studio", nonceByte: UInt8 = 1, version: Int = 1) throws -> Data {
    try WorkerEnrollmentWire.encode(WorkerEnrollmentRequest(
        name: name, nonce: Data(repeating: nonceByte, count: WorkerEnrollmentConstants.nonceByteCount),
        version: version))
}

private func salt(_ byte: UInt8) -> Data {
    Data(repeating: byte, count: WorkerEnrollmentConstants.saltByteCount)
}

private func openGate() -> WorkerEnrollmentGate {
    var gate = WorkerEnrollmentGate()
    gate.open(now: start)
    return gate
}

@Suite struct WorkerEnrollmentGateTests {
    @Test func aClosedWindowRefusesEveryRequest() throws {
        var gate = WorkerEnrollmentGate()
        #expect(gate.receive(requestFrame: try requestFrame(), now: start) == .failure(.windowClosed))

        var closed = openGate()
        closed.close()
        #expect(closed.receive(requestFrame: try requestFrame(), now: start) == .failure(.windowClosed))
    }

    @Test func anExpiredWindowRefusesRequestsAndApprovals() throws {
        var late = openGate()
        #expect(late.receive(requestFrame: try requestFrame(), now: start.addingTimeInterval(120))
            == .failure(.windowExpired))
        #expect(late.receive(requestFrame: try requestFrame(), now: start.addingTimeInterval(1))
            == .failure(.windowClosed))

        var gate = openGate()
        let admitted = try gate.receive(requestFrame: try requestFrame(), now: start.addingTimeInterval(119)).get()
        #expect(gate.approve(admitted.id, now: start.addingTimeInterval(120)) == .failure(.windowExpired))
        #expect(gate.pending == nil)
    }

    @Test func aSecondRequesterGetsADifferentCode() throws {
        var gate = openGate()
        let first = try gate.receive(requestFrame: try requestFrame(nonceByte: 1), now: start, salt: salt(7)).get()
        // While one waits for the owner nothing takes its place.
        #expect(gate.receive(requestFrame: try requestFrame(nonceByte: 2), now: start) == .failure(.busy))
        #expect(gate.pending?.id == first.id)

        let dropped = gate.drop(first.id)
        #expect(dropped)
        let second = try gate.receive(requestFrame: try requestFrame(nonceByte: 2), now: start, salt: salt(7)).get()
        #expect(second.comparisonCode != first.comparisonCode)
        #expect(second.id != first.id)
    }

    @Test func theSameRequestInANewWindowGetsANewCode() throws {
        var gate = openGate()
        let frame = try requestFrame()
        let first = try gate.receive(requestFrame: frame, now: start).get()
        gate.open(now: start.addingTimeInterval(200))
        let again = try gate.receive(requestFrame: frame, now: start.addingTimeInterval(200)).get()
        #expect(again.comparisonCode != first.comparisonCode)
    }

    @Test func aCodeIsNotReusable() throws {
        var gate = openGate()
        let frame = try requestFrame()
        let admitted = try gate.receive(requestFrame: frame, now: start).get()
        #expect(try gate.approve(admitted.id, now: start).get() == admitted)
        #expect(gate.stage == .consumed)
        #expect(gate.approve(admitted.id, now: start) == .failure(.windowClosed))
        #expect(gate.receive(requestFrame: frame, now: start) == .failure(.windowClosed))
        gate.close()
        #expect(gate.stage == .consumed)

        var replay = openGate()
        let denied = try replay.receive(requestFrame: frame, now: start).get()
        replay.drop(denied.id)
        #expect(replay.receive(requestFrame: frame, now: start) == .failure(.replayed))
    }

    @Test func approvalNamesTheRequestOnScreen() throws {
        var gate = openGate()
        let admitted = try gate.receive(requestFrame: try requestFrame(), now: start).get()
        #expect(gate.approve(UUID(), now: start) == .failure(.unknownRequest))
        #expect(gate.pending == admitted)
    }

    @Test func tooManyRequestsCloseTheWindow() throws {
        var gate = openGate()
        for byte in UInt8(1)...UInt8(WorkerEnrollmentConstants.maxRequestsPerWindow) {
            let admitted = try gate.receive(requestFrame: try requestFrame(nonceByte: byte), now: start).get()
            gate.drop(admitted.id)
        }
        #expect(gate.receive(requestFrame: try requestFrame(nonceByte: 99), now: start) == .failure(.tooManyRequests))
        #expect(gate.stage == .closed)
    }

    @Test func malformedRequestsAreRefused() throws {
        var gate = openGate()
        #expect(gate.receive(requestFrame: Data("{}".utf8), now: start) == .failure(.malformed))
        #expect(gate.receive(requestFrame: try requestFrame(version: 2), now: start) == .failure(.unsupportedVersion))
        #expect(gate.receive(requestFrame: try requestFrame(name: "::"), now: start) == .failure(.malformed))
        let shortNonce = try WorkerEnrollmentWire.encode(WorkerEnrollmentRequest(name: "Studio", nonce: Data([1])))
        var other = openGate()
        #expect(other.receive(requestFrame: shortNonce, now: start) == .failure(.malformed))
    }

    @Test func theLabelIsMacPlusTheSanitizedName() throws {
        var gate = openGate()
        let admitted = try gate.receive(requestFrame: try requestFrame(name: "Mac: Estudio\n"), now: start).get()
        #expect(admitted.macName == "Mac Estudio")
        #expect(admitted.keyLabel == "mac:Mac Estudio")
        #expect(WorkerEnrollmentLabel.macName(String(repeating: "a", count: 80))?.count
            == WorkerEnrollmentConstants.maxNameLength)
        #expect(WorkerEnrollmentLabel.macName(" :: ") == nil)
    }
}

@Suite struct WorkerEnrollmentCodeTests {
    @Test func codesAreSixDigitsAndDependOnSaltAndRequest() throws {
        let frame = try requestFrame()
        let code = WorkerEnrollmentCode.derive(requestFrame: frame, salt: salt(1))
        #expect(code.count == 6 && code.allSatisfy(\.isNumber))
        #expect(code == WorkerEnrollmentCode.derive(requestFrame: frame, salt: salt(1)))
        #expect(code != WorkerEnrollmentCode.derive(requestFrame: frame, salt: salt(2)))
        #expect(code != WorkerEnrollmentCode.derive(requestFrame: try requestFrame(nonceByte: 2), salt: salt(1)))
        #expect(WorkerEnrollmentCode.grouped("012345") == "012 345")
    }

    @Test func codesKeepLeadingZeros() {
        let codes = (0..<400).map {
            WorkerEnrollmentCode.derive(requestFrame: Data([UInt8($0 % 256), 1]), salt: salt(UInt8($0 / 256)))
        }
        #expect(codes.allSatisfy { $0.count == 6 })
        #expect(codes.contains { $0.hasPrefix("0") })
    }
}

@Suite struct WorkerEnrollmentRedactionTests {
    @Test func theKeyNeverAppearsInAnyDescription() throws {
        let grant = WorkerEnrollmentGrant(keyID: UUID(), label: "mac:Studio", secret: testSecret)
        let reply = WorkerEnrollmentReply.granted(grant)
        var dumped = ""
        dump(grant, to: &dumped)
        dump(reply, to: &dumped)
        let texts = [
            String(describing: grant), String(reflecting: grant), "\(grant)",
            String(describing: reply), String(reflecting: reply), "\(reply)",
            String(describing: Mirror(reflecting: grant).children.map(\.value)),
            String(describing: Mirror(reflecting: reply).children.map(\.value)),
            String(describing: WorkerEnrollmentApproval.linked(keyID: grant.keyID, label: grant.label)),
            dumped,
        ]
        for text in texts {
            #expect(!text.contains(testSecret), "\(text)")
            #expect(!text.contains("SECRETVALUE"))
        }
        #expect(String(describing: grant).contains("mac:Studio"))
    }

    @Test func repliesRoundTripAndRejectMixedBodies() throws {
        let grant = WorkerEnrollmentGrant(keyID: UUID(), label: "mac:Studio", secret: testSecret)
        for reply in [WorkerEnrollmentReply.challenge(salt: salt(3)), .granted(grant), .refused(.busy)] {
            #expect(try WorkerEnrollmentWire.decodeReply(WorkerEnrollmentWire.encode(reply)) == reply)
        }
        #expect(throws: WorkerEnrollmentRefusal.malformed) {
            try WorkerEnrollmentWire.decodeReply(Data(#"{"type":"challenge","salt":"AQ=="}"#.utf8))
        }
        #expect(throws: WorkerEnrollmentRefusal.malformed) {
            try WorkerEnrollmentWire.decodeReply(Data(#"{"type":"refused","refusal":"busy","salt":"AQ=="}"#.utf8))
        }
    }

    @Test func theClientChecksTheGrantItGot() {
        let good = WorkerEnrollmentGrant(keyID: UUID(), label: "mac:Studio", secret: testSecret)
        #expect(WorkerEnrollmentClient.isValid(good, name: "Studio"))
        #expect(!WorkerEnrollmentClient.isValid(good, name: "Otro"))
        #expect(!WorkerEnrollmentClient.isValid(
            WorkerEnrollmentGrant(keyID: UUID(), label: "mac:Studio", secret: "tnx_a b"), name: "Studio"))
        #expect(!WorkerEnrollmentClient.isValid(
            WorkerEnrollmentGrant(keyID: UUID(), label: "mac:Studio", secret: ""), name: "Studio"))
    }
}

/// Collects a host's events for assertions.
private final class EnrollmentEvents: Sendable {
    private let storage = Mutex<[WorkerEnrollmentEvent]>([])

    var all: [WorkerEnrollmentEvent] { storage.withLock { $0 } }

    var pending: WorkerEnrollmentPending? {
        all.reversed().lazy.compactMap { event -> WorkerEnrollmentPending? in
            if case .pending(let pending) = event { return pending }
            return nil
        }.first
    }

    static func collecting(_ host: WorkerEnrollmentHost) -> EnrollmentEvents {
        let log = EnrollmentEvents()
        Task {
            for await event in host.events {
                log.storage.withLock { $0.append(event) }
            }
        }
        return log
    }
}

private final class ShownCode: Sendable {
    private let value = Mutex<String?>(nil)

    var current: String? { value.withLock { $0 } }

    func show(_ code: String) {
        value.withLock { $0 = code }
    }
}

/// Phone host and Mac client over a real 127.0.0.1 socket on an ephemeral port.
@Suite(.serialized) struct WorkerEnrollmentLoopbackTests {
    private func issue(_ label: String) -> WorkerEnrollmentGrant {
        WorkerEnrollmentGrant(keyID: UUID(), label: label, secret: testSecret)
    }

    private func startClient(port: UInt16, name: String = "Studio", shown: ShownCode,
                             answerTimeout: Duration = .seconds(10))
        -> Task<Result<WorkerEnrollmentGrant, WorkerEnrollmentClientError>, Never> {
        Task {
            do throws(WorkerEnrollmentClientError) {
                let grant = try await WorkerEnrollmentClient.enroll(
                    over: BridgeChannel.loopbackClient(port: port), macName: name, answerTimeout: answerTimeout
                ) { code in shown.show(code) }
                return .success(grant)
            } catch {
                return .failure(error)
            }
        }
    }

    @Test func anApprovedRequestDeliversTheKeyOnceAndClosesTheWindow() async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let shown = ShownCode()
        let client = startClient(port: port, shown: shown)
        #expect(await eventually { events.pending != nil && shown.current != nil })
        let pending = try #require(events.pending)
        #expect(shown.current == pending.comparisonCode)
        #expect(pending.keyLabel == "mac:Studio")

        let approval = await host.approve(pending.id) { label in issue(label) }
        guard case .linked(_, let label) = approval else {
            Issue.record("approval \(approval)")
            return
        }
        #expect(label == "mac:Studio")
        let grant = try await client.value.get()
        #expect(grant.secret == testSecret)
        #expect(await eventually { events.all.contains { if case .closed(.linked) = $0 { true } else { false } } })
        #expect(await host.isOpen == false)
        #expect(await host.approve(pending.id) { label in issue(label) } == .refused(.windowClosed))

        // Nothing listens any more.
        let late = ShownCode()
        let lateResult = await startClient(port: port, shown: late).value
        #expect((try? lateResult.get()) == nil)
        #expect(late.current == nil)
    }

    @Test func aDeniedRequestGetsNoKey() async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        await host.deny(try #require(events.pending).id)
        #expect(await client.value == .failure(.refused(.denied)))
        #expect(await host.isOpen)
        await host.close()
    }

    @Test func aSecondRequesterWhileOneWaitsIsRefusedAndShowsNoCode() async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let firstCode = ShownCode()
        let first = startClient(port: port, shown: firstCode)
        #expect(await eventually { events.pending != nil })
        let secondCode = ShownCode()
        #expect(await startClient(port: port, name: "Intruso", shown: secondCode).value == .failure(.refused(.busy)))
        #expect(secondCode.current == nil)
        #expect(events.pending?.macName == "Studio")
        await host.close()
        #expect(await first.value == .failure(.closed))
    }

    @Test func theWindowExpiresWhileARequestWaits() async throws {
        let host = WorkerEnrollmentHost(port: 0, duration: .milliseconds(600))
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        let result = await client.value
        #expect(result == .failure(.refused(.windowExpired)) || result == .failure(.closed))
        #expect(events.all.contains(.closed(.expired)))
        #expect(await host.isOpen == false)
        let pending = try #require(events.pending)
        #expect(await host.approve(pending.id) { label in issue(label) } == .refused(.windowClosed))
    }

    @Test func aMacThatLeavesDropsItsRequest() async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        let pending = try #require(events.pending)
        client.cancel()
        #expect(await client.value == .failure(.cancelled))
        #expect(await eventually { events.all.contains(.dropped(pending.id)) })
        #expect(await host.approve(pending.id) { label in issue(label) } == .refused(.unknownRequest))
        await host.close()
    }

    @Test func aGrantForAnotherNameIsNotAccepted() async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        let made = issue("mac:Otro")
        _ = await host.approve(try #require(events.pending).id) { _ in made }
        let result = await client.value
        #expect(result == .failure(.invalidGrant(keyID: made.keyID)))
        if case .failure(let error) = result {
            #expect(error.message.contains(WorkerEnrollmentText.shortID(made.keyID)))
            #expect(!error.message.contains(testSecret))
        }
    }

    @Test func aFailedIssueSendsNoKey() async throws {
        struct Refused: Error {}
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        let approval = await host.approve(try #require(events.pending).id) { _ in throw Refused() }
        #expect(approval == .refused(.issueFailed))
        #expect(await client.value == .failure(.refused(.issueFailed)))
    }

    @Test(arguments: ["MacBook Pro de José's (2)", "Mac Studio del laboratorio de diseño gráfico 2026"])
    func aRealMacNameGetsTheSameLabelOnBothSides(_ name: String) async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, name: name, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        let pending = try #require(events.pending)
        let approval = await host.approve(pending.id) { label in issue(label) }
        let grant = try await client.value.get()
        #expect(grant.label == pending.keyLabel)
        #expect(grant.label.count <= WorkerEnrollmentConstants.labelPrefix.count + WorkerEnrollmentConstants.maxNameLength)
        #expect(approval == .linked(keyID: grant.keyID, label: grant.label))
    }

    @Test func aKeyMadeAfterTheWindowClosedIsNeverSent() async throws {
        let host = WorkerEnrollmentHost(port: 0)
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await eventually { events.pending != nil })
        let made = issue("mac:Studio")
        let approval = await host.approve(try #require(events.pending).id) { _ in
            await host.close()
            return made
        }
        #expect(approval == .undelivered(keyID: made.keyID))
        #expect(await client.value == .failure(.refused(.windowClosed)))
    }

    @Test func aCloseWhileTheListenerStartsKeepsTheWindowShut() async throws {
        let box = HostBox()
        let startedOn = Mutex<UInt16?>(nil)
        let host = WorkerEnrollmentHost(
            port: 0, duration: WorkerEnrollmentConstants.windowDuration,
            frameTimeout: WorkerEnrollmentConstants.frameTimeout, now: { Date() },
            checkpoints: WorkerEnrollmentCheckpoints(listenerStarted: { port in
                startedOn.withLock { $0 = port }
                await box.host?.close()
            }))
        box.host = host
        let events = EnrollmentEvents.collecting(host)
        await #expect(throws: LoopbackListenerError.stopped) { try await host.open() }
        #expect(await host.isOpen == false)
        let port = try #require(startedOn.withLock { $0 })
        let shown = ShownCode()
        #expect((try? await startClient(port: port, shown: shown).value.get()) == nil)
        #expect(shown.current == nil)
        #expect(!events.all.contains { if case .opened = $0 { true } else { false } })
        box.host = nil
    }

    @Test func aCancelledOpenKeepsTheWindowShut() async throws {
        let opening = Mutex<Task<UInt16, any Error>?>(nil)
        let host = WorkerEnrollmentHost(
            port: 0, duration: WorkerEnrollmentConstants.windowDuration,
            frameTimeout: WorkerEnrollmentConstants.frameTimeout, now: { Date() },
            checkpoints: WorkerEnrollmentCheckpoints(listenerStarted: { _ in
                _ = await eventually { opening.withLock { $0 } != nil }
                opening.withLock { $0 }?.cancel()
            }))
        let events = EnrollmentEvents.collecting(host)
        let task = Task { try await host.open() }
        opening.withLock { $0 = task }
        await #expect(throws: LoopbackListenerError.stopped) { try await task.value }
        #expect(await host.isOpen == false)
        #expect(!events.all.contains { if case .opened = $0 { true } else { false } })
    }

    @Test func aWindowClosedDuringTheChallengeShowsNoRequest() async throws {
        let box = HostBox()
        let host = WorkerEnrollmentHost(
            port: 0, duration: WorkerEnrollmentConstants.windowDuration,
            frameTimeout: WorkerEnrollmentConstants.frameTimeout, now: { Date() },
            checkpoints: WorkerEnrollmentCheckpoints(challengeSent: { await box.host?.close() }))
        box.host = host
        let events = EnrollmentEvents.collecting(host)
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await client.value == .failure(.closed))
        #expect(await eventually { events.all.contains(.closed(.byOwner)) })
        #expect(await eventually(timeout: .milliseconds(300)) { events.pending != nil } == false)
        box.host = nil
    }

    @Test func aWindowThatExpiresDuringTheChallengeShowsNoRequest() async throws {
        let box = HostBox()
        let host = WorkerEnrollmentHost(
            port: 0, duration: .milliseconds(300), frameTimeout: WorkerEnrollmentConstants.frameTimeout,
            now: { Date() },
            checkpoints: WorkerEnrollmentCheckpoints(challengeSent: {
                await box.waitUntilClosed()
            }))
        box.host = host
        let events = EnrollmentEvents.collecting(host)
        box.events = events
        let port = try await host.open()
        let client = startClient(port: port, shown: ShownCode())
        #expect(await client.value == .failure(.refused(.windowExpired)))
        #expect(events.all.contains(.closed(.expired)))
        #expect(await eventually(timeout: .milliseconds(300)) { events.pending != nil } == false)
        box.host = nil
    }
}

/// Lets a checkpoint reach the host it belongs to.
private final class HostBox: @unchecked Sendable {
    var host: WorkerEnrollmentHost?
    var events: EnrollmentEvents?

    func waitUntilClosed() async {
        _ = await eventually { [events] in
            events?.all.contains { if case .closed = $0 { true } else { false } } ?? false
        }
    }
}
