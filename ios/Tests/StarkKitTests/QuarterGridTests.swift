// ios/Tests/StarkKitTests/QuarterGridTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("QuarterGrid")
struct QuarterGridTests {
    private let cal = Calendar(identifier: .gregorian)
    private func weekday(_ d: GridDay) -> Int { DateMath.weekday(year: d.year, month0: d.month0, day: d.day) }

    @Test func ninetyOneDaysThirteenWeeks() {
        let days = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 10))
        #expect(QuarterGrid.weekCount == 13)
        #expect(days.count == 91)
        #expect(days.count == QuarterGrid.weekCount * 7)
        // Consecutive days, every one in the quarter (no dimmed days).
        for i in 1..<days.count { #expect(days[i].iso == DateMath.addDays(days[i - 1].iso, 1)) }
        #expect(days.allSatisfy { $0.isInMonth })
    }

    @Test func november2026StartsOnThePrecedingMonday() {
        // Nov 1 2026 is a Sunday -> Mon Oct 26; the quarter ends Sun Jan 24 2027.
        let days = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 10))
        #expect(days[0].iso == "2026-10-26")
        #expect(days[90].iso == "2027-01-24")
        #expect(weekday(days[0]) == 1)
    }

    @Test func monthStartingMidWeekStartsOnPrecedingMonday() {
        // Sep 1 2026 is a Tuesday -> Mon Aug 31.
        let days = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 8))
        #expect(days[0].iso == "2026-08-31")
        #expect(weekday(days[0]) == 1)
        #expect(days[90].iso == "2026-11-29")
    }

    @Test func februaryNonLeapAndLeap() {
        // Feb 1 2027 is a Monday; Feb has 28 days, Mar 1 is index 28.
        let d27 = QuarterGrid.days(startingAt: YearMonth(year: 2027, month0: 1))
        #expect(d27[0].iso == "2027-02-01")
        #expect(d27[28].iso == "2027-03-01")
        // Feb 1 2028 is a Tuesday -> Mon Jan 31 2028; Feb 29 exists, Mar 1 is index 30.
        let d28 = QuarterGrid.days(startingAt: YearMonth(year: 2028, month0: 1))
        #expect(d28[0].iso == "2028-01-31")
        #expect(d28[29].iso == "2028-02-29")
        #expect(d28[30].iso == "2028-03-01")
        #expect(weekday(d27[0]) == 1 && weekday(d28[0]) == 1)
    }

    @Test func monthStartsFindsEachFirst() {
        let days = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 10))
        // Nov 1 (6), Dec 1 (36), Jan 1 (67).
        #expect(QuarterGrid.monthStarts(in: days) == [6, 36, 67])
        let sep = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 8))
        // Aug 31 start: Sep 1 (1), Oct 1 (31), Nov 1 (62).
        #expect(QuarterGrid.monthStarts(in: sep) == [1, 31, 62])
    }

    @Test func titleSpansFirstAndLastMonthAcrossYearBoundary() {
        let t = QuarterGrid.title(for: YearMonth(year: 2026, month0: 10))
        #expect(t.first == "Nov 2026")
        #expect(t.second == "Jan 2027")
        // Sep 2026 (starts Aug 31, ends Nov 29): titled by the displayed month and two after.
        let s = QuarterGrid.title(for: YearMonth(year: 2026, month0: 8))
        #expect(s.first == "Sep 2026" && s.second == "Nov 2026")
    }

    @Test func monthStartLabel() {
        let days = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 10))
        #expect(QuarterGrid.monthStartLabel(for: days[6]) == "Nov 1")
        #expect(QuarterGrid.monthStartLabel(for: days[36]) == "Dec 1")
        #expect(QuarterGrid.monthStartLabel(for: days[67]) == "Jan 1")
        #expect(QuarterGrid.monthStartLabel(for: days[0]) == nil)
    }

    @Test func seamsMarkMonthBoundaries() {
        // Dec 1 2026 is a Tuesday (index 36, row 5, col 1).
        let days = QuarterGrid.days(startingAt: YearMonth(year: 2026, month0: 10))
        // Leading seam on the 1st when it is not in column 0.
        #expect(QuarterGrid.seam(at: 36, in: days) == QuarterSeam(top: true, leading: true))
        // Days of December in row 5 after Dec 1: top seam (row above is November), no leading.
        #expect(QuarterGrid.seam(at: 37, in: days) == QuarterSeam(top: true, leading: false))
        // Nov 30 (row 5, col 0): still November, no seam.
        #expect(QuarterGrid.seam(at: 35, in: days) == QuarterSeam(top: false, leading: false))
        // Row 6 col 0 (Dec 7): November above it -> top seam.
        #expect(QuarterGrid.seam(at: 42, in: days) == QuarterSeam(top: true, leading: false))
        // Row 6 col 1 (Dec 8): December above -> none.
        #expect(QuarterGrid.seam(at: 43, in: days) == QuarterSeam(top: false, leading: false))
        // First row never has a top seam; column 0 never a leading one.
        #expect(QuarterGrid.seam(at: 0, in: days) == QuarterSeam(top: false, leading: false))
        // Jan 1 2027 is a Friday (index 67, row 9 col 4).
        #expect(QuarterGrid.seam(at: 67, in: days) == QuarterSeam(top: true, leading: true))
    }

    @Test func rangeCoversAllNinetyOneDays() {
        for m in [YearMonth(year: 2026, month0: 10), YearMonth(year: 2028, month0: 1),
                  YearMonth(year: 2026, month0: 2)] {
            let days = QuarterGrid.days(startingAt: m)
            let r = QuarterGrid.range(for: m)
            #expect(r.lowerBound == cal.startOfDay(for: days[0].date))
            let lastStart = cal.startOfDay(for: days[90].date)
            #expect(r.contains(lastStart))
            #expect(r.contains(cal.date(bySettingHour: 23, minute: 59, second: 59, of: lastStart)!))
            let nextDay = cal.date(byAdding: .day, value: 1, to: lastStart)!
            #expect(!r.contains(nextDay))
            #expect(!r.contains(r.lowerBound.addingTimeInterval(-1)))
        }
    }
}
