import Foundation

/// The drawer's date sections.
public enum HistoryPeriod: CaseIterable, Hashable, Sendable {
    case today
    case yesterday
    case older

    public var title: String {
        switch self {
        case .today: TerminalHistoryText.today
        case .yesterday: TerminalHistoryText.yesterday
        case .older: TerminalHistoryText.older
        }
    }
}

public struct HistorySection: Hashable, Sendable {
    public let period: HistoryPeriod
    /// Newest first.
    public let rows: [HistoryRow]
}

public enum HistoryGrouping {
    /// Calendar days in `calendar`'s time zone, so DST days and year ends need no special case. A row dated after
    /// `now` (a clock moved back) counts as today. Empty sections are left out.
    public static func sections(_ rows: [HistoryRow], now: Date, calendar: Calendar) -> [HistorySection] {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
        let sorted = rows.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
        let byPeriod = Dictionary(grouping: sorted) { row -> HistoryPeriod in
            if row.updatedAt >= startOfToday { return .today }
            return row.updatedAt >= startOfYesterday ? .yesterday : .older
        }
        return HistoryPeriod.allCases.compactMap { period in
            byPeriod[period].map { HistorySection(period: period, rows: $0) }
        }
    }
}
