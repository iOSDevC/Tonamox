import SwiftUI
import TerminalBridgeKit
import TonamoxCore

/// The steps of a task. Their text is plain, so a command in a draft never gets a send button.
struct TaskStepsView: View {
    let rows: [TaskStepRow]
    /// False when the task read a web turn's text: a command copied from here would skip its question.
    let allowsSelection: Bool
    /// Set once the task ended.
    var report: TaskReport?
    /// Nil when this conversation exports nothing.
    var onExport: (() -> Void)?

    var body: some View {
        if let report {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    steps
                    footer(report)
                }
                .padding(.top, 6)
            } label: {
                Text(verbatim: TaskChatText.stepsTitle)
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("terminal.taskSteps")
            }
        } else {
            steps
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                TaskStepRowView(row: row, allowsSelection: allowsSelection)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footer(_ report: TaskReport) -> some View {
        let tally = report.result.tally
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: TaskModeText.spend(TaskSpendFigures(
                callCount: tally.calls.count, cachedCount: tally.cachedCount, unknownCostCount: tally.unknownCostCount,
                knownCostUSD: tally.knownCostUSD)))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("terminal.taskSpend")
            if let onExport {
                Button(action: onExport) {
                    Label(TaskModeText.exportTitle, systemImage: "square.and.arrow.up")
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("terminal.taskExport")
            }
        }
    }
}

private struct TaskStepRowView: View {
    let row: TaskStepRow
    let allowsSelection: Bool

    var body: some View {
        if let record = row.record {
            DisclosureGroup {
                details(record)
                    .padding(.top, 4)
            } label: {
                heading
                    .accessibilityHint(Text(verbatim: TaskChatText.stepHint))
                    .accessibilityIdentifier("terminal.taskStep.\(row.number)")
            }
        } else {
            heading
                .accessibilityIdentifier("terminal.taskStep.\(row.number)")
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: TaskChatText.progress(row.kind, number: row.number, of: row.total, state: row.state))
                .font(.caption.weight(.semibold))
                .foregroundStyle(row.state == .failed ? Color.red : Color.primary)
                .accessibilityLabel(Text(verbatim: TaskChatText.stepAccessibilityLabel(
                    row.kind, number: row.number, of: row.total, state: row.state)))
            if let record = row.record, let origin = record.origin {
                engineLine(record, origin: origin)
                Text(verbatim: TaskModeText.originChip(
                    TaskTargets.origin(origin), isUntrusted: record.labels?.isUntrusted == true,
                    isPrivate: record.labels?.isPrivate == true))
                    .font(.caption2)
                    .foregroundStyle(Color.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func engineLine(_ record: TaskStepRecord, origin: Provenance) -> some View {
        let engine = Self.engine(record, origin: origin)
        return Text(verbatim: TaskModeText.engineChip(name: engine.name, placement: engine.place,
                                                      fromCache: engine.isCached))
            .font(.caption2)
            .foregroundStyle(Color.secondary)
            .accessibilityLabel(Text(verbatim: TaskModeText.engineAccessibilityLabel(
                name: engine.name, placement: engine.place, fromCache: engine.isCached)))
    }

    private struct EngineLine {
        let name: String
        let place: ModelPlacement
        let isCached: Bool
    }

    private static func engine(_ record: TaskStepRecord, origin: Provenance) -> EngineLine {
        if case .local(let name) = origin { return EngineLine(name: name, place: .device, isCached: false) }
        let destination = record.remoteAttempt?.egress?.destination
        return EngineLine(name: destination?.providerName ?? "",
                          place: destination?.isLocalNetwork == true ? .localNetwork : .cloud,
                          isCached: record.remoteAttempt?.isFromCache == true)
    }

    private func details(_ record: TaskStepRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let text = record.text {
                part(TaskChatText.stepTextTitle, [text])
            }
            if row.hasCutInput { note(TaskChatText.inputCut) }
            if record.isCut { note(TaskChatText.answerCut) }
            if let reason = row.reasonText {
                if record.keptReason == nil { note(reason) } else { part(TaskChatText.keptTitle(wasCalled: record.remoteAttempt?.wasCalled == true), [reason]) }
            }
            if let cost = record.costState {
                note(TaskModeText.stepUsage(inputTokens: record.usage?.inputTokens,
                                            outputTokens: record.usage?.outputTokens, cost: Self.cost(cost)))
            }
            if let attempt = record.remoteAttempt, attempt.wasCalled, !attempt.isFromCache, let plan = attempt.egress {
                part(TaskChatText.sentTitle, TaskConsentText.lines(TaskTargets.summary(plan)))
            }
        }
        .modifier(ReplySelection(allowsCopy: allowsSelection))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func part(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                Text(verbatim: line.element)
                    .font(.caption)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func cost(_ state: TaskStepCostState) -> TaskStepCost {
        switch state {
        case .onDevice: .onDevice
        case .cached: .cached
        case .known(let amount): .known(amount)
        case .unknown: .unknown
        }
    }
}
