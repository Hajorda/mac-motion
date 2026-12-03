import Foundation

public struct DaySummary: Identifiable, Equatable, Sendable {
    public let day: Date               // start of the day
    public var still = 0.0             // seconds
    public var moving = 0.0
    public var movingByHour = [Double](repeating: 0, count: 24)
    public var measuredByHour = [Double](repeating: 0, count: 24)
    public var id: Date { day }
    public var measured: Double { still + moving }
}

public enum History {
    /// Totals for the last `days` calendar days, oldest first. Periods that cross an hour
    /// or midnight are split, so every second is counted where it happened.
    public static func summaries(_ segments: [Segment], days: Int, now: Date,
                                 calendar: Calendar = .current) -> [DaySummary] {
        let today = calendar.startOfDay(for: now)
        var result = (0..<max(0, days)).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { DaySummary(day: $0) }
        }
        let index = Dictionary(uniqueKeysWithValues: result.enumerated().map { ($1.day, $0) })
        guard let first = result.first?.day else { return [] }

        for segment in segments {
            var cursor = max(Date(timeIntervalSince1970: segment.start), first)
            let end = Date(timeIntervalSince1970: segment.end)
            while cursor < end {
                guard let hour = calendar.dateInterval(of: .hour, for: cursor) else { break }
                let stop = min(end, hour.end)
                let seconds = stop.timeIntervalSince(cursor)
                if let i = index[calendar.startOfDay(for: cursor)] {
                    let h = calendar.component(.hour, from: cursor)
                    result[i].measuredByHour[h] += seconds
                    if segment.state == .moving {
                        result[i].moving += seconds
                        result[i].movingByHour[h] += seconds
                    } else {
                        result[i].still += seconds
                    }
                }
                cursor = stop
            }
        }
        return result
    }
}
