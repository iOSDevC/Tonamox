import Foundation
import Testing
@testable import TonamoxCore

@Suite("Wired limit")
struct WiredLimitTests {
    @Test func readsBothSysctlOutputForms() {
        #expect(WiredLimit.parse("iogpu.wired_limit_mb: 27648\n") == 27648)
        #expect(WiredLimit.parse("27648\n") == 27648)
        #expect(WiredLimit.parse("0") == 0)
        #expect(WiredLimit.parse("  20480  \n\n") == 20480)
    }

    @Test func refusesAnythingElse() {
        #expect(WiredLimit.parse("") == nil)
        #expect(WiredLimit.parse("sysctl: unknown oid 'iogpu.wired_limit_mb'") == nil)
        #expect(WiredLimit.parse("kern.maxfiles: 27648") == nil)
        #expect(WiredLimit.parse("-1") == nil)
        #expect(WiredLimit.parse("27648 MB") == nil)
        #expect(WiredLimit.parse("27648\n20480") == nil)
        #expect(WiredLimit.parse("２７６４８") == nil)
    }

    @Test func theCommandIsExact() {
        #expect(WiredLimit.setCommand(megabytes: 27648) == "sudo sysctl iogpu.wired_limit_mb=27648")
    }

    @Test func targetIsDigitsWithinTheMacsMemory() {
        #expect(WiredLimit.target("27648", physicalMemoryMB: 32768) == 27648)
        #expect(WiredLimit.target(" 27648 ", physicalMemoryMB: 32768) == 27648)
        #expect(WiredLimit.target("32769", physicalMemoryMB: 32768) == nil)
        #expect(WiredLimit.target("0", physicalMemoryMB: 32768) == nil)
        #expect(WiredLimit.target("27648; rm", physicalMemoryMB: 32768) == nil)
        #expect(WiredLimit.target("-5", physicalMemoryMB: 32768) == nil)
    }

    @Test func noChangeWhenTheTargetIsTheCurrentValue() {
        #expect(WiredLimitChange(before: 27648, target: 27648, bootSession: "boot-a") == nil)
    }

    @Test func waitsThenAsksForTheRestoreUntilTheReadingIsBack() throws {
        var change = try #require(WiredLimitChange(before: 20480, target: 27648, bootSession: "boot-a"))
        #expect(change.restoreCommand == "sudo sysctl iogpu.wired_limit_mb=20480")
        #expect(change.observe(20480, bootSession: "boot-a") == .none)
        #expect(change.observe(nil, bootSession: "boot-a") == .none)
        #expect(!change.needsRestore)
        #expect(change.observe(27648, bootSession: "boot-a") == .changed(27648))
        #expect(change.needsRestore)
        #expect(change.observe(nil, bootSession: "boot-a") == .none)
        #expect(change.observe(27648, bootSession: "boot-a") == .none)
        #expect(change.observe(24576, bootSession: "boot-a") == .none)
        #expect(change.before == 20480)
        #expect(change.observe(20480, bootSession: "boot-a") == .restored)
    }

    @Test func anotherValueThanBeforeStillNeedsARestore() throws {
        var change = try #require(WiredLimitChange(before: 20480, target: 27648, bootSession: "boot-a"))
        #expect(change.observe(24576, bootSession: "boot-a") == .changed(24576))
        #expect(change.needsRestore)
        #expect(change.observe(27648, bootSession: "boot-a") == .none)
    }

    @Test func aSavedChangeKeepsItsPhaseAndBeforeValue() throws {
        var change = try #require(WiredLimitChange(before: 20480, target: 27648, bootSession: "boot-a"))
        _ = change.observe(27648, bootSession: "boot-a")
        let decoded = try JSONDecoder().decode(WiredLimitChange.self, from: JSONEncoder().encode(change))
        #expect(decoded == change)
        #expect(decoded.needsRestore)
        #expect(decoded.before == 20480)
    }

    @Test func aRebootEndsAChangeWhoseCommandNeverRan() throws {
        var change = try #require(WiredLimitChange(before: 27648, target: 24576, bootSession: "boot-a"))
        // The boot LaunchDaemon sets 20480: a value other than `before` that is not the owner's change.
        #expect(change.observe(20480, bootSession: "boot-b") == .rebooted)
        #expect(!change.needsRestore)
    }

    @Test func aRebootEndsAChangeThatTookWithoutAskingForARestore() throws {
        var change = try #require(WiredLimitChange(before: 27648, target: 24576, bootSession: "boot-a"))
        #expect(change.observe(24576, bootSession: "boot-a") == .changed(24576))
        #expect(change.observe(20480, bootSession: "boot-b") == .rebooted)
        #expect(change.observe(nil, bootSession: "boot-b") == .rebooted)
    }

    @Test func anUnreadableBootSessionIsNotAReboot() throws {
        var change = try #require(WiredLimitChange(before: 20480, target: 27648, bootSession: "boot-a"))
        #expect(change.observe(20480, bootSession: nil) == .none)
        #expect(change.observe(27648, bootSession: nil) == .changed(27648))
        var unknown = try #require(WiredLimitChange(before: 20480, target: 27648, bootSession: nil))
        #expect(unknown.observe(27648, bootSession: "boot-b") == .changed(27648))
    }

    @Test func aRecordSavedWithoutABootSessionStillLoads() throws {
        let legacy = Data(#"{"before":20480,"target":27648,"phase":"changed"}"#.utf8)
        var change = try JSONDecoder().decode(WiredLimitChange.self, from: legacy)
        #expect(change.bootSession == nil)
        #expect(change.needsRestore)
        #expect(change.observe(20480, bootSession: "boot-b") == .restored)
    }

    #if os(macOS)
    /// Same value twice within one boot; a new value after a reboot is not checked here.
    @Test func readsThisBootSession() throws {
        let session = try #require(WiredLimit.bootSession())
        #expect(UUID(uuidString: session) != nil)
        #expect(WiredLimit.bootSession() == session)
    }

    /// Reads the live value without root; only checks it parses.
    @Test func readsThisMacsValueWithoutRoot() {
        #expect(WiredLimit.read() != nil)
    }
    #endif
}
