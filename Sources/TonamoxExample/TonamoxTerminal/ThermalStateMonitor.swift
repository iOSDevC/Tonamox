import Foundation
import Observation
import SwiftUI
import TerminalBridgeKit

/// The device's thermal level for the chat toolbar and the battery, from `ProcessInfo.thermalState` only.
@MainActor @Observable
final class ThermalStateMonitor {
    private(set) var current: ProbeThermalState?

    @ObservationIgnored private let read: @MainActor () -> ProbeThermalState?
    @ObservationIgnored private var attemptPeak: ThermalPeakTracker?
    @ObservationIgnored nonisolated(unsafe) private var observer: (any NSObjectProtocol)?
    /// DEBUG only: the simulator never reaches critical, so this stands in for the read until switched off.
    private(set) var simulatesCritical = false

    init(read: @escaping @MainActor () -> ProbeThermalState? = {
        ProbeThermalState(ProcessInfo.processInfo.thermalState)
    }) {
        self.read = read
        // Read before subscribing: iOS posts only changes, never the state at launch.
        current = read()
        observer = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            // Posted on a background queue; re-reading on arrival keeps out-of-order hops consistent.
            Task { @MainActor in self?.refresh() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Also called by the battery before each pause decision, which cannot wait for the next notification.
    func refresh() {
        let fresh = sample()
        // Assigning an equal value would still redraw every observer once a second.
        if fresh != current { current = fresh }
        attemptPeak?.record(fresh)
    }

    private func sample() -> ProbeThermalState? {
        #if DEBUG
        if simulatesCritical { return .critical }
        #endif
        return read()
    }

    #if DEBUG
    func setSimulatesCritical(_ on: Bool) {
        simulatesCritical = on
        refresh()
    }
    #endif

    /// Starts recording the worst level until ``endAttempt()``; the battery runs one attempt at a time.
    func beginAttempt(start: ProbeThermalState?) {
        attemptPeak = ThermalPeakTracker(start)
        attemptPeak?.record(current)
    }

    /// The worst level since ``beginAttempt(start:)``, including a fresh read in case a change has not hopped yet.
    func endAttempt() -> ProbeThermalState? {
        attemptPeak?.record(sample())
        defer { attemptPeak = nil }
        return attemptPeak?.worst
    }
}

extension ThermalIndicator.Tint {
    var swatch: Color {
        switch self {
        case .unknown: .secondary
        case .green: .green
        case .yellow: .yellow
        case .red: .red
        }
    }
}

/// The level as a tinted thermometer; VoiceOver reads «Estado térmico: …».
struct ThermalStateIcon: View {
    let level: ProbeThermalState?

    var body: some View {
        Image(systemName: ThermalIndicator.symbol(level))
            .foregroundStyle(ThermalIndicator.tint(level).swatch)
            .accessibilityLabel(Text(verbatim: ThermalIndicator.spokenLabel(level)))
    }
}

/// The battery's fixed row while a run is going.
struct ThermalStateRow: View {
    let level: ProbeThermalState?

    var body: some View {
        HStack(spacing: 6) {
            ThermalStateIcon(level: level)
            Text(verbatim: ThermalIndicator.line(level))
                .font(.caption.weight(.semibold))
            Text(verbatim: ThermalIndicator.batteryNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: AppLanguage.current.sentences([
            AppLanguage.current.withPeriod(ThermalIndicator.spokenLabel(level)), ThermalIndicator.batteryNote
        ])))
        .accessibilityIdentifier(ThermalIndicator.batteryIdentifier)
    }
}

/// The chat toolbar's icon, always shown next to the model title.
struct ToolbarThermalIcon: View {
    @Environment(ThermalStateMonitor.self) private var readings: ThermalStateMonitor?

    var body: some View {
        if let readings {
            ThermalStateIcon(level: readings.current)
                .font(.footnote)
                .accessibilityIdentifier(ThermalIndicator.toolbarIdentifier)
        }
    }
}

/// The notice of a thermal pause: why the battery waits, which probe runs again, «Reanudar» once below critical and
/// «Detener», which ends the run like «Cancelar».
struct ThermalPauseBanner: View {
    @ObservedObject var runner: CapabilityRunner
    @Environment(ThermalStateMonitor.self) private var readings: ThermalStateMonitor?

    var body: some View {
        if runner.pauseGate.isThermalPause {
            let canResume = runner.pauseGate.canResume(thermal: readings?.current)
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(verbatim: ThermalPauseText.title)
                        .font(.headline)
                } icon: {
                    Image(systemName: ThermalIndicator.symbol(.critical))
                        .foregroundStyle(ThermalIndicator.tint(.critical).swatch)
                }
                Text(verbatim: ThermalPauseText.status)
                    .font(.callout.weight(.semibold))
                Text(verbatim: ThermalPauseText.body(wasStarted: runner.pauseGate.interrupted?.wasStarted ?? true))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                if let line = interruptedLine {
                    Text(verbatim: line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !canResume {
                    Text(verbatim: ThermalPauseText.waitNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button(ThermalPauseText.resume, systemImage: "play.fill") {
                        runner.resumeAfterThermalPause()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canResume)
                    .accessibilityIdentifier(ThermalPauseText.resumeIdentifier)
                    Button(ThermalPauseText.stop, systemImage: "stop.fill", role: .destructive) {
                        runner.cancel(.user)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint(Text(verbatim: ThermalPauseText.stopHint))
                    .accessibilityIdentifier(ThermalPauseText.stopIdentifier)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.12), in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(ThermalPauseText.bannerIdentifier)
            .onChange(of: canResume) { _, available in
                guard available else { return }
                AccessibilityNotification.Announcement(ThermalPauseText.resumeAvailable).post()
            }
        }
    }

    private var interruptedLine: String? {
        guard let interrupted = runner.pauseGate.interrupted, runner.rows.indices.contains(interrupted.rowIndex)
        else { return nil }
        return ThermalPauseText.interruptedLine(number: interrupted.rowIndex + 1,
                                                probeTitle: runner.rows[interrupted.rowIndex].probe.title,
                                                wasStarted: interrupted.wasStarted)
    }
}

/// The probe the background cut off, while it runs again.
struct BackgroundRetryRow: View {
    @ObservedObject var runner: CapabilityRunner

    var body: some View {
        if let held = runner.backgroundRetry, runner.rows.indices.contains(held.rowIndex) {
            Label {
                Text(verbatim: BackgroundRetryText.retryLine(number: held.rowIndex + 1,
                                                             probeTitle: runner.rows[held.rowIndex].probe.title))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.clockwise")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(BackgroundRetryText.identifier)
        }
    }
}

#if DEBUG
/// Simulator check of the pause: forces the monitor's reading to critical until switched off.
struct ThermalSimulationToggle: View {
    /// Shown during a run, and afterwards while the simulation is still on so it can be switched off.
    let isRunning: Bool
    @Environment(ThermalStateMonitor.self) private var readings: ThermalStateMonitor?

    var body: some View {
        if let readings, isRunning || readings.simulatesCritical {
            Toggle("Simular estado térmico crítico (DEBUG)", isOn: Binding(
                get: { readings.simulatesCritical },
                set: { readings.setSimulatesCritical($0) }))
                .font(.footnote)
                .accessibilityIdentifier("probes.debugCriticalThermal")
        }
    }
}
#endif
