import Foundation
import Testing
@testable import StarkKit

/// ISO-8601 week numbers for the Monday-first rows.
struct WeekNumberTests {
    private func number(_ iso: String) -> Int {
        MonthGrid.weekNumber(of: MonthGrid.weekRow(containing: DateMath.date(from: iso)))
    }

    @Test func matchesThePaperPlanner() {
        #expect(number("2027-07-19") == 29)
        // September and October 2027 month pages: weeks 35-43.
        let september = MonthGrid.days(for: YearMonth(year: 2027, month0: 8))
        let rows = stride(from: 0, to: 35, by: 7).map { MonthGrid.weekNumber(of: Array(september[$0..<$0 + 7])) }
        #expect(rows == [35, 36, 37, 38, 39])
    }

    @Test func sundayEndsItsWeek() {
        #expect(number("2027-07-18") == 28)
        #expect(number("2027-07-25") == 29)
    }

    @Test func yearBoundaries() {
        #expect(number("2026-12-31") == 53)
        #expect(number("2027-01-01") == 53)
        #expect(number("2027-01-04") == 1)
        #expect(number("2025-12-29") == 1)
    }
}
