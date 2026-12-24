extension CompatibilityVerdict {
    /// Section order of a search list, best first. `nil` is a result still being checked.
    private static let listOrder: [CompatibilityVerdict?] = [.runnable, .runnableWithCaveats, nil, .unknown,
                                                             .notRunnable]

    /// `results` grouped by verdict for a search list: the ones that run, the ones that run with caveats, the ones
    /// still being checked (`nil`), the ones that could not be checked, and the ones that won't run. Empty groups are
    /// left out, and each group keeps the order of `results`.
    public static func sections<Match>(of results: [Match], verdict: (Match) -> CompatibilityVerdict?)
        -> [(status: CompatibilityVerdict?, matches: [Match])] {
        let grouped = Dictionary(grouping: results, by: verdict)
        return listOrder.compactMap { status in grouped[status].map { (status, $0) } }
    }
}
