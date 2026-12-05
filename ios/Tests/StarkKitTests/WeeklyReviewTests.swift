// ios/Tests/StarkKitTests/WeeklyReviewTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("WeeklyReview")
struct WeeklyReviewTests {
    private let cal = Calendar(identifier: .gregorian)

    private func newYork() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func dt(_ iso: String, hour: Int = 12, minute: Int = 0, calendar: Calendar? = nil) -> Date {
        let calendar = calendar ?? cal
        let c = DateMath.components(iso)
        return calendar.date(from: DateComponents(year: c.year, month: c.month0 + 1, day: c.day, hour: hour, minute: minute))!
    }

    private func iso(_ date: Date, calendar: Calendar? = nil) -> String {
        let calendar = calendar ?? cal
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return DateMath.isoDate(year: c.year!, month0: c.month! - 1, day: c.day!)
    }

    // 2026-09-20 is a Sunday, 09-21 a Monday, 09-26 a Saturday.

    @Test("on a Monday the default week is last week (starting the previous Sunday)")
    func defaultMonday() {
        let start = WeeklyReview.defaultWeekStart(today: dt("2026-09-21", hour: 9))
        #expect(iso(start) == "2026-09-13")
        #expect(start == cal.startOfDay(for: start))
    }

    @Test("on a Sunday the default week is the week starting that day")
    func defaultSunday() {
        #expect(iso(WeeklyReview.defaultWeekStart(today: dt("2026-09-20", hour: 23))) == "2026-09-20")
    }

    @Test("on a Saturday the default week is the current week")
    func defaultSaturday() {
        #expect(iso(WeeklyReview.defaultWeekStart(today: dt("2026-09-26", hour: 1))) == "2026-09-20")
    }

    @Test("on a Tuesday the default week is the current week")
    func defaultTuesday() {
        #expect(iso(WeeklyReview.defaultWeekStart(today: dt("2026-09-22"))) == "2026-09-20")
    }

    @Test("default week across the fall-back DST week (New York, 2026-11-01)")
    func defaultDST() {
        let ny = newYork()
        // Monday 2026-11-02 -> last week, starting Sunday 10-25.
        let monday = WeeklyReview.defaultWeekStart(today: dt("2026-11-02", hour: 8, calendar: ny), calendar: ny)
        #expect(iso(monday, calendar: ny) == "2026-10-25")
        let wednesday = WeeklyReview.defaultWeekStart(today: dt("2026-11-04", hour: 8, calendar: ny), calendar: ny)
        #expect(iso(wednesday, calendar: ny) == "2026-11-01")
        #expect(wednesday == ny.startOfDay(for: wednesday))
    }

    @Test("range runs from start of Sunday to the last second of Saturday")
    func rangeBounds() {
        let start = dt("2026-09-20", hour: 0)
        let range = WeeklyReview.range(forWeekStarting: start)
        #expect(range.lowerBound == start)
        #expect(range.upperBound == cal.startOfDay(for: dt("2026-09-27")).addingTimeInterval(-1))
        #expect(range.contains(dt("2026-09-26", hour: 23, minute: 59)))
        #expect(!range.contains(dt("2026-09-27", hour: 0)))
    }

    @Test("range in a DST fall-back week is 7 calendar days (169 hours) and ends on Saturday")
    func rangeDST() {
        let ny = newYork()
        let start = dt("2026-11-01", hour: 0, calendar: ny)
        let range = WeeklyReview.range(forWeekStarting: start, calendar: ny)
        #expect(range.upperBound.timeIntervalSince(range.lowerBound) == 7 * 86_400 + 3_600 - 1)
        #expect(ny.startOfDay(for: range.upperBound.addingTimeInterval(1)) == dt("2026-11-08", hour: 0, calendar: ny))
    }

    @Test("range in a DST spring-forward week ends on Saturday")
    func rangeSpringForward() {
        let ny = newYork()
        let start = dt("2026-03-08", hour: 0, calendar: ny)
        let range = WeeklyReview.range(forWeekStarting: start, calendar: ny)
        #expect(iso(range.upperBound, calendar: ny) == "2026-03-14")
        #expect(ny.component(.hour, from: range.upperBound) == 23)
    }

    @Test("paging steps whole weeks, across DST and month boundaries")
    func paging() {
        #expect(iso(WeeklyReview.weekStart(after: dt("2026-09-27", hour: 0))) == "2026-10-04")
        #expect(iso(WeeklyReview.weekStart(before: dt("2026-10-04", hour: 0))) == "2026-09-27")
        let ny = newYork()
        let next = WeeklyReview.weekStart(after: dt("2026-11-01", hour: 0, calendar: ny), calendar: ny)
        #expect(next == dt("2026-11-08", hour: 0, calendar: ny))
        let prev = WeeklyReview.weekStart(before: dt("2026-11-08", hour: 0, calendar: ny), calendar: ny)
        #expect(prev == dt("2026-11-01", hour: 0, calendar: ny))
    }

    // MARK: - Summary

    private func summary(events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = [],
                         week: String, now: String) -> WeeklyReview {
        WeeklyReview.summary(weekStarting: dt(week, hour: 0), today: dt(now, hour: 10),
                             apple: AppleFixtures.snapshot(events: events, reminders: reminders))
    }

    private func open(_ id: String, _ title: String, due: Date) -> AppleReminder {
        AppleFixtures.reminder(id, title: title, due: due)
    }

    private func done(_ id: String, _ title: String, on date: Date) -> AppleReminder {
        AppleFixtures.reminder(id, title: title, due: date, completedAt: date)
    }

    @Test("completed and open reminders are bucketed by date within the week, sorted by occurrence")
    func bucketing() {
        let s = summary(reminders: [
            done("d2", "Done late", on: dt("2026-09-25")),
            done("d1", "Done early", on: dt("2026-09-21")),
            open("o1", "Open", due: dt("2026-09-24")),
            open("x", "Next week", due: dt("2026-09-28")),
            done("y", "Old", on: dt("2026-09-19")),
        ], week: "2026-09-20", now: "2026-09-27")

        #expect(s.completed.map(\.title) == ["Done early", "Done late"])
        #expect(s.open.map(\.title) == ["Open"])
    }

    @Test("a week boundary: Saturday 23:59 is in, next Sunday 00:00 is out")
    func boundaries() {
        let s = summary(reminders: [
            open("a", "In", due: dt("2026-09-26", hour: 23, minute: 59)),
            open("b", "Out", due: dt("2026-09-27", hour: 0)),
            open("c", "First", due: dt("2026-09-20", hour: 0)),
        ], week: "2026-09-20", now: "2026-09-27")
        #expect(Set(s.open.map(\.title)) == ["In", "First"])
    }

    @Test("an overdue reminder is bucketed by its real due date, not today")
    func overdueByRealDate() {
        let missed = open("m", "Missed Tuesday", due: dt("2026-09-22"))
        // Today is two weeks later: the reminder still belongs to the Tuesday week.
        let past = summary(reminders: [missed], week: "2026-09-20", now: "2026-10-05")
        #expect(past.open.map(\.title) == ["Missed Tuesday"])
        #expect(past.open.first?.occurrence == dt("2026-09-22"))
        #expect(past.open.first?.displayDate == dt("2026-09-22"))
        // Review rows are never marked overdue or pinned to today.
        #expect(past.open.first?.isOverdue == false)
        let current = summary(reminders: [missed], week: "2026-10-04", now: "2026-10-05")
        #expect(current.open.isEmpty)
    }

    @Test("events add nothing to the review: no attended count (phase 3, spec decision 3)")
    func eventsAddNothing() {
        let gym = AppleFixtures.event("e1", title: "Gym", start: dt("2026-09-22", hour: 18))
        let plain = AppleFixtures.event("e3", title: "Plain", start: dt("2026-09-24", hour: 18))
        let s = summary(events: [gym, plain], week: "2026-09-20", now: "2026-10-05")
        #expect(s.completed.isEmpty && s.open.isEmpty)
        #expect(!s.shareText().contains("attended"))
    }

    @Test("a week straddling a month boundary includes both months")
    func monthBoundary() {
        let s = summary(reminders: [open("b", "Oct 2", due: dt("2026-10-02")), open("a", "Sep 30", due: dt("2026-09-30"))],
                        week: "2026-09-27", now: "2026-09-28")
        #expect(s.open.map(\.title) == ["Sep 30", "Oct 2"])
        #expect(iso(s.range.upperBound) == "2026-10-03")
    }

    @Test("summary labels")
    func labels() {
        let s = summary(reminders: [done("d", "D", on: dt("2026-09-21")), open("o", "O", due: dt("2026-09-22"))],
                        week: "2026-09-20", now: "2026-09-27")
        #expect(s.countsLabel == "1 done · 1 open")
    }

    // MARK: - Shareable text (issue #111)

    @Test("the share text is plain, dated and ordered: header, counts, then both lists")
    func shareText() {
        let s = summary(reminders: [open("o", "Call dentist", due: dt("2026-09-24")),
                                    done("d", "Pay rent", on: dt("2026-09-21"))],
                        week: "2026-09-20", now: "2026-09-27")
        #expect(s.shareText() == """
        Weekly Review: 2026-09-20 to 2026-09-26
        1 done · 1 open

        Completed
        - 2026-09-21 Pay rent

        Still open
        - 2026-09-24 Call dentist
        """)
    }

    @Test("an empty list says so instead of leaving a bare heading")
    func shareTextEmpty() {
        let s = summary(week: "2026-09-20", now: "2026-09-27")
        #expect(s.shareText().contains("Completed\n- (none)"))
        #expect(s.shareText().contains("Still open\n- (none)"))
    }
}
