import Foundation

/// The measurements as Markdown to read and as JSON with every figure. Neither holds a path or the name of the phone.
public enum MeasurementExport {
    private struct Document: Encodable {
        struct Verdict: Encodable {
            let result: ComparisonVerdict
            let gain, noise, firstHalf, secondHalf, longDelaySeconds, longDelayLimitSeconds: Double?
        }

        /// `loads` in the order of the session's `arms`.
        struct Load: Encodable {
            let load, attempt: Int
            /// False when iOS did not say how much of the file was in memory after dropping its pages.
            let pagesChecked: Bool?
        }

        let formatVersion = 1
        let exportedAt: Date
        let appVersion: String?
        let promptSetHash = FixedPrompt.setHash
        let results: MeasurementResults
        let comparisonVerdict: Verdict?
        let comparisonLoads: [Load]?
        /// Against the first load that counts.
        let comparisonTextDifferences: [ReplyDifference]?
        let storagePagesCounted: Bool?
    }

    public static func json(_ results: MeasurementResults, appVersion: String?, exportedAt: Date) throws -> Data {
        let verdict = results.comparison.map { session in
            let figures = ComparisonFigures(session)
            return Document.Verdict(result: ComparisonVerdict(session), gain: figures?.gain, noise: figures?.noise,
                                    firstHalf: figures?.firstHalf, secondHalf: figures?.secondHalf,
                                    longDelaySeconds: figures?.longDelay,
                                    longDelayLimitSeconds: figures?.longDelayLimit)
        }
        let loads = results.comparison.map { session in
            session.arms.map { arm in
                Document.Load(load: arm.position + 1, attempt: arm.attempt,
                              pagesChecked: session.plan.preparation == .pageDrop ? arm.residentAfterDrop != nil : nil)
            }
        }
        let differences = results.comparison.map(ReplyDifference.all)
        var results = results
        results.comparison = results.comparison?.withoutPath()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Document(exportedAt: exportedAt, appVersion: appVersion, results: results,
                                           comparisonVerdict: verdict, comparisonLoads: loads,
                                           comparisonTextDifferences: differences,
                                           storagePagesCounted: results.storage?.countsMappedPages))
    }

    /// "tonamox-mediciones-qwen4-35b-a3b-20261224-0930".
    public static func fileName(_ results: MeasurementResults, date: Date) -> String {
        let title = results.comparison?.plan.modelTitle ?? results.storage?.fileName ?? results.trace?.modelTitle
            ?? results.memory?.modelTitle ?? ""
        return "tonamox-mediciones-" + ExportText.slug(title) + "-" + ExportText.timestamp(date)
    }

    public static func markdown(_ results: MeasurementResults, appVersion: String?, exportedAt: Date) -> String {
        let version = appVersion.map { " · Tonamox Remote " + ExportText.markdownInline($0) } ?? ""
        var lines = ["# " + MeasurementText.title, "",
                     CapabilityExport.exportedLabel + ExportText.isoDate(exportedAt) + version]
        lines += results.storage.map(storageSection) ?? []
        lines += results.comparison.map(comparisonSection) ?? []
        if let entry = results.memory {
            lines += ["", "## " + MemoryPressureText.figuresTitle, ""] + memoryLines(entry)
        }
        if let facts = results.trace {
            lines += ["", "## " + MeasurementText.trace, "",
                      "- " + ExportText.markdownInline(facts.modelTitle) + " · " + facts.cache,
                      "- " + ExportText.isoDate(facts.date) + " · " + MeasurementText.traceFacts(facts)]
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Storage

    private static func storageSection(_ result: StorageTestResult) -> [String] {
        let app = result.appVersion.map { version in
            "Tonamox Remote " + version + (result.appBuild.map { " (" + $0 + ")" } ?? "")
        }
        let device = [result.deviceModel, result.osVersion, app].compactMap { $0 }.joined(separator: " · ")
        var lines = ["", "## " + MeasurementText.storage, "",
                     "- " + ExportText.markdownInline(result.fileName ?? "—") + " · "
                         + InferenceEnvironmentText.gigabytes(result.fileBytes),
                     "- " + ExportText.isoDate(result.date) + " · " + ExportText.markdownInline(device)
                         + " · seed \(result.seed)"]
        lines += StorageTestPlan.ReadKind.allCases.map {
            "- " + MeasurementText.kind($0) + ": **" + MeasurementText.speed($0, in: result) + "**"
        }
        if let problem = result.problem { lines.append("- " + MeasurementText.problem(problem)) }
        if let gain = result.readAheadGain { lines.append("- " + MeasurementText.readAheadGain(gain)) }
        lines.append("- " + MeasurementText.counter(result.countsMappedPages))
        lines += ["", table(["#", "", "GB/s", "s", "CPU s", "pages", "resident B", "failed", "thermal", ""],
                            result.passes.map(storageRow))]
        return lines
    }

    private static func storageRow(_ pass: StoragePassResult) -> [String] {
        ["\(pass.round + 1)", MeasurementText.kind(pass.kind), raw(pass.gigabytesPerSecond), raw(pass.seconds),
         raw(pass.cpuSeconds), raw(pass.pageInsCounted), raw(pass.residentBytesBefore), "\(pass.failedPieces)",
         pass.thermal?.rawValue ?? "—", MeasurementText.quality(pass.quality)]
    }

    // MARK: Comparison

    private static func comparisonSection(_ session: ComparisonSession) -> [String] {
        let plan = session.plan
        let cache = [ExpertCacheText.optionTitle(plan.setting), plan.setting.reads.map(ExpertCacheText.readsOption),
                     MeasurementText.preparation(plan.preparation)].compactMap { $0 }
        var lines = ["", "## " + MeasurementText.comparison, "",
                     "- " + ExportText.markdownInline(plan.modelTitle) + " · " + cache.joined(separator: " · "),
                     "- " + ExportText.isoDate(session.createdAt) + " · prompts " + FixedPrompt.setHash]
        if let environment = session.environment {
            let facts = [InferenceEnvironmentText.engineLine(environment),
                         InferenceEnvironmentText.deviceLine(environment),
                         InferenceEnvironmentText.modelLine(environment),
                         InferenceEnvironmentText.settingsLine(environment)]
            lines += facts.compactMap { $0 }.map { "- " + ExportText.markdownInline($0) }
        }
        lines += ["", "**" + ExportText.markdownInline(MeasurementText.verdict(ComparisonVerdict(session),
                                                                                session: session)) + "**"]
        if let figures = ComparisonFigures(session) { lines += ["", MeasurementText.gain(figures)] }
        if let text = TextOutcome(session) { lines += ["", MeasurementText.text(text)] }
        let differences = ReplyDifference.all(in: session)
        if !differences.isEmpty {
            lines += [""] + differences.map { "- " + ExportText.markdownInline(MeasurementText.difference($0)) }
        }
        lines += ["", table(["", "", "s", "tok/s", "tokens", "prompt B", "CPU s", "file B", "hits/misses"],
                            session.arms.flatMap(armRows))]
        lines += session.arms.flatMap { armSection($0, preparation: plan.preparation) }
        lines += [""] + (session.cacheMemoryEvent.map { ["### " + MeasurementText.withCache, ""] + memoryLines($0) }
            ?? [MeasurementText.notMeasuredWithCache])
        return lines
    }

    private static func armRows(_ arm: ComparisonArm) -> [[String]] {
        let hits = arm.engine?.lastUse.map { "\(raw($0.hits))/\(raw($0.misses))" } ?? "—"
        return arm.replies.map { reply in
            let used = reply.perf?.resources
            return [MeasurementText.arm(arm), MeasurementText.prompt(reply.prompt),
                    raw(reply.perf?.timeToFirstToken), raw(reply.perf?.decodeTokensPerSecond),
                    raw(reply.perf?.generatedTokens), raw(used?.cachedPromptBytes), raw(used?.cpuSeconds),
                    raw(used?.mappedReadBytes), hits]
        }
    }

    private static func armSection(_ arm: ComparisonArm, preparation: DropMethod) -> [String] {
        var facts = [arm.void.map(MeasurementText.notCounted),
                     arm.load.map { InferenceEnvironmentText.loadText(.measured($0)) },
                     MeasurementText.dropResult(arm, preparation: preparation)]
        if let state = arm.engine {
            facts.append("requested \(raw(state.requestedBytes)) · reads \(state.reads ?? "—") · allocated "
                + "\(raw(state.allocatedBytes)) · direct \(raw(state.lastUse?.directReadBytes)) · "
                + "context \(raw(state.contextWindow))")
        }
        facts.append("memory events \(arm.memoryEvents)")
        var lines = ["", "### " + MeasurementText.arm(arm) + (arm.attempt > 1 ? " (\(arm.attempt))" : ""), ""]
        lines += facts.compactMap { $0 }.map { "- " + ExportText.markdownInline($0) }
        for reply in arm.replies {
            lines += ["", "**" + MeasurementText.prompt(reply.prompt) + "**", ""]
            lines += reply.perf.map { ProbePerfText.lines($0).map { "- " + ExportText.markdownInline($0) } } ?? []
            lines += ["", ExportText.fenced(ExportText.revealingInvisibles(reply.text), info: "text")]
        }
        return lines
    }

    // MARK: Pieces

    private static func memoryLines(_ entry: MemoryEventEntry) -> [String] {
        ([MemoryPressureText.headline(entry, launchID: entry.launchID), MemoryPressureText.detail(entry),
          MeasurementText.wiredDrop(entry)] + entry.samples.map(MemoryPressureText.figures))
            .map { "- " + ExportText.markdownInline($0) }
    }

    private static func table(_ header: [String], _ rows: [[String]]) -> String {
        ([header, header.map { _ in "---" }] + rows).map { row in
            "| " + row.map(ExportText.markdownCell).joined(separator: " | ") + " |"
        }.joined(separator: "\n")
    }

    private static func raw(_ value: Int?) -> String { value.map(String.init) ?? "—" }

    /// A point and three decimals in every language, as in the JSON.
    private static func raw(_ value: Double?) -> String {
        value.map { ExportText.csvNumber(($0 * 1000).rounded() / 1000) } ?? "—"
    }
}
