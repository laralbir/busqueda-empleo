import Foundation

public enum ScheduleCalculator {
    public static func nextRunDate(
        config: DaemonConfig,
        lastRunAt: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        switch config.scheduleMode {
        case .interval:
            let interval = TimeInterval(max(5, config.intervalMinutes) * 60)
            let anchor = lastRunAt ?? now
            let candidate = anchor.addingTimeInterval(interval)
            return candidate <= now ? now.addingTimeInterval(interval) : candidate

        case .fixedTimes:
            let sortedTimes = config.fixedTimes.sorted {
                ($0.hour, $0.minute) < ($1.hour, $1.minute)
            }
            guard !sortedTimes.isEmpty, !config.activeWeekdays.isEmpty else {
                return nil
            }
            for dayOffset in 0...14 {
                guard let dayDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else {
                    continue
                }
                let weekday = calendar.component(.weekday, from: dayDate)
                guard config.activeWeekdays.contains(weekday) else {
                    continue
                }
                var dayComponents = calendar.dateComponents([.year, .month, .day], from: dayDate)
                for time in sortedTimes {
                    dayComponents.hour = time.hour
                    dayComponents.minute = time.minute
                    dayComponents.second = 0
                    if let candidate = calendar.date(from: dayComponents), candidate > now {
                        return candidate
                    }
                }
            }
            return nil
        }
    }
}
