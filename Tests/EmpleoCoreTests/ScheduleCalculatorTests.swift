import Foundation
import Testing
@testable import EmpleoCore

@Suite("Schedule Calculator Tests")
struct ScheduleCalculatorTests {
    private var madridCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return cal
    }

    @Test("Interval mode computes next run based on lastRun or now")
    func intervalSchedule() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let last = Date(timeIntervalSince1970: 1_700_000_000 - 1800) // 30 min ago
        let config = DaemonConfig(scheduleMode: .interval, intervalMinutes: 60)

        let next = ScheduleCalculator.nextRunDate(config: config, lastRunAt: last, now: now, calendar: madridCalendar)
        #expect(next == last.addingTimeInterval(3600))

        let nextImmediate = ScheduleCalculator.nextRunDate(config: config, lastRunAt: nil, now: now, calendar: madridCalendar)
        #expect(nextImmediate == now.addingTimeInterval(3600))
    }

    @Test("Fixed times mode selects next configured HH:mm on active weekday")
    func fixedTimesSchedule() {
        let cal = madridCalendar
        // 2026-12-01 is a Tuesday (weekday = 3 in Gregorian: 1=Sun, 2=Mon, 3=Tue)
        let comps = DateComponents(year: 2026, month: 12, day: 1, hour: 10, minute: 15)
        let now = cal.date(from: comps)!

        let config = DaemonConfig(
            scheduleMode: .fixedTimes,
            fixedTimes: [
                DailyScheduleTime(hour: 9, minute: 0),
                DailyScheduleTime(hour: 14, minute: 30)
            ],
            activeWeekdays: [2, 3, 4, 5, 6]
        )

        let next = ScheduleCalculator.nextRunDate(config: config, lastRunAt: nil, now: now, calendar: cal)
        let nextComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: next!)
        #expect(nextComps.day == 1)
        #expect(nextComps.hour == 14)
        #expect(nextComps.minute == 30)
    }

    @Test("Fixed times skips inactive weekend days to Monday")
    func fixedTimesSkipsWeekends() {
        let cal = madridCalendar
        // 2026-12-05 is Saturday
        let comps = DateComponents(year: 2026, month: 12, day: 5, hour: 10, minute: 0)
        let now = cal.date(from: comps)!

        let config = DaemonConfig(
            scheduleMode: .fixedTimes,
            fixedTimes: [DailyScheduleTime(hour: 9, minute: 0)],
            activeWeekdays: [2, 3, 4, 5, 6] // Mon..Fri
        )

        let next = ScheduleCalculator.nextRunDate(config: config, lastRunAt: nil, now: now, calendar: cal)
        let nextComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: next!)
        #expect(nextComps.day == 7) // Monday Dec 7
        #expect(nextComps.hour == 9)
        #expect(nextComps.minute == 0)
    }
}
