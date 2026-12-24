import Darwin

/// What this process has used since it started, all threads together. Subtract two readings.
public struct ProcessUsage: Sendable, Equatable {
    public let cpuSeconds: Double
    /// Pages of mapped files read from storage and then touched, also when a read-ahead brought them in. Uncached
    /// reads are left out. `nil` while the counter is 0: the system may not count them.
    public let mappedPageIns: Int?

    public static func current() -> ProcessUsage? {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
        return ProcessUsage(cpuSeconds: seconds(usage.ru_utime) + seconds(usage.ru_stime),
                            mappedPageIns: usage.ru_majflt > 0 ? usage.ru_majflt : nil)
    }

    private static func seconds(_ time: timeval) -> Double {
        Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
    }
}
