// ios/Tests/StarkKitTests/MonthLayoutTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("monthLayout")
struct MonthLayoutTests {
    // February 2027: Feb 1 is a Monday, so the grid's first row is Feb 1-7 (columns 0...6).
    private let month = YearMonth(year: 2027, month0: 1)
    private func d(_ iso: String) -> Date { DateMath.date(from: iso) }
    private func at(_ iso: String, _ hour: Int) -> Date {
        Calendar(identifier: .gregorian).date(bySettingHour: hour, minute: 0, second: 0, of: d(iso))!
    }

    /// Every agenda row comes from Apple; rows built here carry a plain source unless given one.
    private let eventSource = AppleSource(calendarID: "c", calendarTitle: "Work", colorHex: nil, isReminder: false)
    private let reminderSource = AppleSource(calendarID: "l", calendarTitle: "Inbox", colorHex: nil, isReminder: true)

    private func rows(_ event: Event, from: String, days: Int, source: AppleSource? = nil) -> [AgendaItem] {
        (0..<days).map { k in
            let day = d(DateMath.addDays(from, k))
            return AgendaItem(kind: .event(event), occurrence: day, displayDate: day, isOverdue: false,
                              appleSource: source ?? eventSource)
        }
    }
    private func eventRow(_ event: Event, day: String, source: AppleSource? = nil) -> AgendaItem {
        let t = event.start
        return AgendaItem(kind: .event(event), occurrence: t, displayDate: d(day), isOverdue: false,
                          appleSource: source ?? eventSource)
    }
    private func reminderRow(_ r: Reminder, day: String, source: AppleSource? = nil) -> AgendaItem {
        AgendaItem(kind: .reminder(r), occurrence: r.dueDate ?? d(day), displayDate: d(day), isOverdue: false,
                   appleSource: source ?? reminderSource)
    }
    private func layout(_ items: [AgendaItem], cap: Int = 6) -> [MonthWeek] {
        monthLayout(items: items, month: month, rowCapacity: cap)
    }
    private func allDay(_ id: String, _ start: String, end: String? = nil) -> Event {
        Event(id: id, title: id, start: d(start), end: end.map { d($0) }, isAllDay: true)
    }

    @Test func singleAllDayEventIsOneDayBar() {
        let e = allDay("a", "2027-02-04")
        let w = layout(rows(e, from: "2027-02-04", days: 1))
        #expect(w[0].bars.count == 1)
        let b = w[0].bars[0]
        #expect(b.startColumn == 3 && b.endColumn == 3 && b.lane == 0)
        #expect(!b.continuesBefore && !b.continuesAfter)
    }

    @Test func multiDayEventOneBarWithinWeek() {
        let e = allDay("a", "2027-02-03", end: "2027-02-05")
        let w = layout(rows(e, from: "2027-02-03", days: 3))
        #expect(w[0].bars.count == 1)
        #expect(w[0].bars[0].startColumn == 2 && w[0].bars[0].endColumn == 4 && w[0].bars[0].lane == 0)
    }

    @Test func multiDayCrossingWeekSplitsIntoTwoPieces() {
        let e = allDay("a", "2027-02-06", end: "2027-02-09")
        let w = layout(rows(e, from: "2027-02-06", days: 4))
        let first = w[0].bars[0], second = w[1].bars[0]
        #expect(first.startColumn == 5 && first.endColumn == 6 && first.continuesAfter && !first.continuesBefore)
        #expect(second.startColumn == 0 && second.endColumn == 1 && second.continuesBefore && !second.continuesAfter)
        #expect(first.title == second.title)
    }

    @Test func eventStartingBeforeGridIsClippedWithContinuesBefore() {
        // Grid starts Feb 1; the event began Jan 30 and ends Feb 2.
        let e = allDay("a", "2027-01-30", end: "2027-02-02")
        let w = layout(rows(e, from: "2027-02-01", days: 2))
        let b = w[0].bars[0]
        #expect(b.startColumn == 0 && b.endColumn == 1)
        #expect(b.continuesBefore && !b.continuesAfter)
    }

    @Test func dailyRepeatingAllDayEventStaysSeparateOneDayBars() {
        // One occurrence per day sharing one id, as EventKit gives a series.
        let items = (0..<7).flatMap { k in
            let day = DateMath.addDays("2027-02-01", k)
            return rows(allDay("a", day), from: day, days: 1)
        }
        let w = layout(items)
        #expect(w[0].bars.count == 7)
        #expect(w[0].bars.allSatisfy { $0.startColumn == $0.endColumn })
    }

    @Test func overlappingBarsGetDifferentLanes() {
        let a = allDay("a", "2027-02-02", end: "2027-02-04")
        let b = allDay("b", "2027-02-04", end: "2027-02-05")
        let w = layout(rows(a, from: "2027-02-02", days: 3) + rows(b, from: "2027-02-04", days: 2))
        let lanes = Dictionary(uniqueKeysWithValues: w[0].bars.map { ($0.title, $0.lane) })
        #expect(lanes["a"] == 0)
        #expect(lanes["b"] == 1)
    }

    @Test func holidayCalendarTitleMakesHolidayChipCaseInsensitive() {
        let e = allDay("a", "2027-02-04")
        let holiday = AppleSource(calendarID: "c", calendarTitle: "US HoliDays", colorHex: nil, isReminder: false)
        let plain = AppleSource(calendarID: "c", calendarTitle: "Work", colorHex: nil, isReminder: false)
        #expect(layout(rows(e, from: "2027-02-04", days: 1, source: holiday))[0].bars[0].isHoliday)
        #expect(!layout(rows(e, from: "2027-02-04", days: 1, source: plain))[0].bars[0].isHoliday)
    }

    @Test func timedEventAndReminderLinesInOrder() {
        let late = Event(id: "late", title: "Late", start: at("2027-02-04", 15))
        let early = Event(id: "early", title: "Early", start: at("2027-02-04", 9))
        let open2 = Reminder(id: "r2", title: "Open B", dueDate: at("2027-02-04", 11))
        let open1 = Reminder(id: "r1", title: "Open A", dueDate: at("2027-02-04", 8))
        let doneR = Reminder(id: "r3", title: "Done", dueDate: at("2027-02-04", 7), isCompleted: true)
        let items = [reminderRow(doneR, day: "2027-02-04"), reminderRow(open2, day: "2027-02-04"),
                     eventRow(late, day: "2027-02-04"), reminderRow(open1, day: "2027-02-04"),
                     eventRow(early, day: "2027-02-04")]
        let lines = layout(items)[0].lines[3]
        #expect(lines.map(\.title) == ["Early", "Late", "Open A", "Open B", "Done"])
        #expect(lines[0].kind == .timed(colorRGB: nil))
        #expect(lines[4].kind == .reminder(isCompleted: true, isRecurring: false))
    }

    @Test func recurringReminderLineFlagged() {
        let first = Reminder(id: "l", title: "First", dueDate: at("2027-02-04", 9))
        let apple = Reminder(id: "a", title: "Apple", dueDate: at("2027-02-04", 10))
        let src = AppleSource(calendarID: "c", calendarTitle: "R", colorHex: nil, isReminder: true,
                              isRecurringSeries: true)
        let lines = layout([reminderRow(first, day: "2027-02-04", source: src),
                            reminderRow(apple, day: "2027-02-04", source: src)])[0].lines[3]
        #expect(lines[0].kind == .reminder(isCompleted: false, isRecurring: true))
        #expect(lines[1].kind == .reminder(isCompleted: false, isRecurring: true))
    }

    @Test func overflowReplacesLastRowAndCountsAllHidden() {
        // Capacity 3: a bar (1 row) + four lines on Feb 4. Label takes the last row, so one line
        // shows and the other three are hidden. Other days stay at 0.
        let bar = allDay("bar", "2027-02-04")
        var items = rows(bar, from: "2027-02-04", days: 1)
        for k in 0..<4 {
            let r = Reminder(id: "r\(k)", title: "R\(k)", dueDate: at("2027-02-04", 8 + k))
            items.append(reminderRow(r, day: "2027-02-04"))
        }
        let w = layout(items, cap: 3)[0]
        #expect(w.lines[3].count == 1)
        #expect(w.overflow[3] == 3)
        #expect(w.overflow.enumerated().allSatisfy { $0.offset == 3 || $0.element == 0 })
        #expect(w.bars.count == 1)
    }

    @Test func barBeyondCapacityCountsInOverflowOfItsDays() {
        // Capacity 2, three stacked bars on Feb 4: lane 0 stays, lanes 1 and 2 are hidden.
        let items = ["a", "b", "c"].flatMap { rows(allDay($0, "2027-02-04"), from: "2027-02-04", days: 1) }
        let w = layout(items, cap: 2)[0]
        #expect(w.bars.count == 1)
        #expect(w.overflow[3] == 2)
        #expect(w.lines[3].isEmpty)
    }

    @Test func emptyMonthHasSevenEmptyColumnsPerWeek() {
        let w = layout([])
        #expect(w.count == 6)
        for week in w {
            #expect(week.bars.isEmpty)
            #expect(week.lines.count == 7 && week.lines.allSatisfy { $0.isEmpty })
            #expect(week.overflow == [Int](repeating: 0, count: 7))
        }
    }

    @Test func leapFebruaryAndFiveRowMonthProduceOneWeekPerGridRow() {
        for m in [YearMonth(year: 2028, month0: 1), YearMonth(year: 2026, month0: 1)] {
            let w = monthLayout(items: [], month: m, rowCapacity: 4)
            #expect(w.count == MonthGrid.days(for: m).count / 7)
            #expect(w.allSatisfy { $0.lines.count == 7 && $0.overflow.count == 7 })
        }
    }

    @Test func agendaRowsOutsideGridAreIgnored() {
        let e = allDay("a", "2026-06-10")
        let r = Reminder(id: "r", title: "R", dueDate: d("2027-06-01"))
        let w = layout(rows(e, from: "2026-06-10", days: 1) + [reminderRow(r, day: "2027-06-01")])
        #expect(w.allSatisfy { $0.bars.isEmpty && $0.lines.allSatisfy { $0.isEmpty } })
    }

    @Test func overdueReminderAppearsOnlyOnItsDisplayDay() {
        let r = Reminder(id: "r", title: "Late", dueDate: at("2027-02-02", 9))
        let item = AgendaItem(kind: .reminder(r), occurrence: at("2027-02-02", 9), displayDate: d("2027-02-10"),
                              isOverdue: true, appleSource: reminderSource)
        let w = layout([item])
        #expect(w[1].lines[2].map(\.title) == ["Late"])
        #expect(w[0].lines.allSatisfy { $0.isEmpty })
    }

    @Test func keptBarInLabelRowCountsAsHiddenOnOverflowingDay() {
        // Capacity 3, bars A, B across the week (lanes 0, 1) and C on cols 0-1 (lane 2), plus one
        // line on col 0. Col 0 overflows (3 lanes + 1 line > 3): C and the line are hidden -> 2.
        // Col 1 holds exactly 3 rows, no overflow, so C stays in `bars` and col 1 counts 0.
        let a = allDay("a", "2027-02-01", end: "2027-02-07")
        let b = allDay("b", "2027-02-01", end: "2027-02-06")
        let c = allDay("c", "2027-02-01", end: "2027-02-02")
        let r = Reminder(id: "r", title: "R", dueDate: at("2027-02-01", 9))
        let items = rows(a, from: "2027-02-01", days: 7) + rows(b, from: "2027-02-01", days: 6)
            + rows(c, from: "2027-02-01", days: 2) + [reminderRow(r, day: "2027-02-01")]
        let w = layout(items, cap: 3)[0]
        #expect(w.bars.first { $0.title == "c" }?.lane == 2)
        #expect(w.overflow[0] == 2)
        #expect(w.lines[0].isEmpty)
        #expect(w.overflow[1] == 0)
    }

    @Test func rowCapacityOneHidesEverythingOnBusyDays() {
        let r1 = Reminder(id: "r1", title: "A", dueDate: at("2027-02-04", 9))
        let r2 = Reminder(id: "r2", title: "B", dueDate: at("2027-02-04", 10))
        let r3 = Reminder(id: "r3", title: "C", dueDate: at("2027-02-05", 10))
        let w = layout([reminderRow(r1, day: "2027-02-04"), reminderRow(r2, day: "2027-02-04"),
                        reminderRow(r3, day: "2027-02-05")], cap: 1)[0]
        #expect(w.lines[3].isEmpty && w.overflow[3] == 2)
        #expect(w.lines[4].count == 1 && w.overflow[4] == 0)
    }

    @Test func barLongerThanAWeekKeepsLinesInSecondWeek() {
        let e = allDay("a", "2027-02-05", end: "2027-02-12")
        let r = Reminder(id: "r", title: "R", dueDate: at("2027-02-10", 9))
        let w = layout(rows(e, from: "2027-02-05", days: 8) + [reminderRow(r, day: "2027-02-10")])
        #expect(w[0].bars.count == 1 && w[0].bars[0].continuesAfter)
        #expect(w[1].bars.count == 1 && w[1].bars[0].continuesBefore && !w[1].bars[0].continuesAfter)
        #expect(w[1].bars[0].endColumn == 4)
        #expect(w[1].lines[2].map(\.title) == ["R"])
    }

    @Test func lanesArePlacedLongestFirst() {
        // The shorter bar starts earlier but the longer one takes lane 0.
        let short = allDay("short", "2027-02-02", end: "2027-02-03")
        let long = allDay("long", "2027-02-03", end: "2027-02-06")
        let w = layout(rows(short, from: "2027-02-02", days: 2) + rows(long, from: "2027-02-03", days: 4))
        let lanes = Dictionary(uniqueKeysWithValues: w[0].bars.map { ($0.title, $0.lane) })
        #expect(lanes["long"] == 0 && lanes["short"] == 1)
    }

    // MARK: Apple midnight ends, series, repeating gaps

    private let appleSrc = AppleSource(calendarID: "c", calendarTitle: "Work", colorHex: nil, isReminder: false)
    private func appleOccurrence(_ day: String, fromHour: Int, toDay: String, toHour: Int) -> AgendaItem {
        let e = Event(id: "apple-x", title: "Night", start: at(day, fromHour),
                      end: toHour == 24 ? Calendar(identifier: .gregorian).startOfDay(for: d(toDay))
                          : at(toDay, toHour))
        return AgendaItem(kind: .event(e), occurrence: e.start, displayDate: e.start, isOverdue: false,
                          appleSource: appleSrc)
    }

    @Test func appleEventEndingAtMidnightIsATimedLine() {
        let item = appleOccurrence("2027-02-04", fromHour: 19, toDay: "2027-02-05", toHour: 24)
        let w = layout([item])[0]
        #expect(w.bars.isEmpty)
        #expect(w.lines[3].count == 1)
    }

    @Test func dailyAppleEventEndingAtMidnightGivesSevenLinesNoBars() {
        let items = (1...7).map { appleOccurrence("2027-02-0\($0)", fromHour: 23,
                                                    toDay: DateMath.addDays("2027-02-0\($0)", 1), toHour: 24) }
        let w = layout(items)[0]
        #expect(w.bars.isEmpty)
        #expect(w.lines.allSatisfy { $0.count == 1 })
    }

    @Test func dailyAppleOvernightEventGivesSeparateOneNightPieces() {
        // The merge keeps each occurrence's own row, so a day has one row; no pairing into 2-day bars.
        let items = (1...7).map { appleOccurrence("2027-02-0\($0)", fromHour: 22,
                                                    toDay: DateMath.addDays("2027-02-0\($0)", 1), toHour: 2) }
        let w = layout(items)[0]
        #expect(w.bars.count == 7)
        #expect(w.bars.allSatisfy { $0.startColumn == $0.endColumn })
    }

    @Test func weeklyMultiDayEventNeverBarsAcrossDaysWithoutRows() {
        // Thu 09:00 -> Mon 17:00 weekly (span 4), one occurrence per week sharing one id as
        // EventKit gives it. Feb 5-9 is one occurrence, Feb 12-16 the next.
        func occurrence(_ start: String) -> Event {
            Event(id: "apple-w", title: "Retreat", start: at(start, 9), end: at(DateMath.addDays(start, 4), 17))
        }
        // Also the occurrence that began Jan 29: only Feb 1-2 are in the grid.
        let byStart: [(String, [String])] = [
            ("2027-01-29", ["2027-02-01", "2027-02-02"]),
            ("2027-02-05", ["2027-02-05", "2027-02-06", "2027-02-07", "2027-02-08", "2027-02-09"]),
            ("2027-02-12", ["2027-02-12", "2027-02-13", "2027-02-14", "2027-02-15", "2027-02-16"]),
        ]
        let items = byStart.flatMap { start, days in
            days.map { AgendaItem(kind: .event(occurrence(start)), occurrence: d($0), displayDate: d($0),
                                  isOverdue: false, appleSource: appleSrc) }
        }
        let w = layout(items)
        for week in w.prefix(3) {
            for bar in week.bars {
                // Every column under a bar has a row: Tue/Wed (cols 2, 3) of week 0 and 1 never do.
                #expect(bar.startColumn...bar.endColumn != 2...3)
            }
        }
        // Week 0: Feb 1-2 piece (cols 0-1) and Feb 5-7 piece (cols 4-6), nothing over cols 2-3.
        #expect(w[0].bars.map { [$0.startColumn, $0.endColumn] }.sorted { $0[0] < $1[0] } == [[0, 1], [4, 6]])
        // Each occurrence carries its real start, so the clipped Jan 29 one continues before the grid.
        #expect(w[0].bars.first { $0.startColumn == 0 }?.continuesBefore == true)
        // Week 1: the Feb 5 occurrence ends Mon (cols 0-1); Feb 12-14 starts Thu (cols 4-6).
        #expect(w[1].bars.map { [$0.startColumn, $0.endColumn] }.sorted { $0[0] < $1[0] } == [[0, 1], [4, 6]])
    }

    // MARK: gridLayout (any grid of whole weeks)

    @Test func gridLayoutOverMonthGridEqualsMonthLayout() {
        // A mix of bars across weeks, a clipped one-off, lines and an overflow.
        let a = allDay("a", "2027-01-30", end: "2027-02-02")
        let b = allDay("b", "2027-02-06", end: "2027-02-12")
        let r = (0..<5).map { k in
            reminderRow(Reminder(id: "r\(k)", title: "R\(k)", dueDate: at("2027-02-04", 8 + k)), day: "2027-02-04")
        }
        let timed = eventRow(Event(id: "t", title: "T", start: at("2027-03-03", 9)), day: "2027-03-03")
        let items = rows(a, from: "2027-02-01", days: 2) + rows(b, from: "2027-02-06", days: 7) + r + [timed]
        for m in [month, YearMonth(year: 2028, month0: 1), YearMonth(year: 2026, month0: 1)] {
            for cap in [1, 3, 6] {
                #expect(gridLayout(items: items, days: MonthGrid.days(for: m), rowCapacity: cap)
                        == monthLayout(items: items, month: m, rowCapacity: cap))
            }
        }
    }

    @Test func gridLayoutOverQuarterGivesThirteenWeeksAndBarCrossesAprilSeam() {
        // Quarter from Feb 2027 (Mon Feb 1 .. Sun May 2). Mar 29 (Mon, row 8 col 0) .. Apr 8
        // (Thu, row 9 col 3): crosses the Apr 1 seam inside row 8 and wraps to row 9.
        let days = QuarterGrid.days(startingAt: month)
        let e = allDay("trip", "2027-03-29", end: "2027-04-08")
        let w = gridLayout(items: rows(e, from: "2027-03-29", days: 11), days: days, rowCapacity: 4)
        #expect(w.count == 13)
        #expect(w.allSatisfy { $0.lines.count == 7 && $0.overflow.count == 7 })
        #expect(w[8].bars.count == 1 && w[9].bars.count == 1)
        let first = w[8].bars[0], second = w[9].bars[0]
        #expect(first.startColumn == 0 && first.endColumn == 6 && first.lane == 0)
        #expect(!first.continuesBefore && first.continuesAfter)
        #expect(second.startColumn == 0 && second.endColumn == 3 && second.lane == 0)
        #expect(second.continuesBefore && !second.continuesAfter)
        // A late April item lands in the quarter's last row, which a month grid would drop.
        let april = Reminder(id: "j", title: "April", dueDate: at("2027-04-27", 9))
        let w2 = gridLayout(items: [reminderRow(april, day: "2027-04-27")], days: days, rowCapacity: 4)
        #expect(w2[12].lines[1].map(\.title) == ["April"])
    }

    @Test func gridLayoutEventEndingAfterQuarterContinuesAfter() {
        let days = QuarterGrid.days(startingAt: month)
        let e = allDay("late", "2027-05-01", end: "2027-05-05")
        let w = gridLayout(items: rows(e, from: "2027-05-01", days: 2), days: days, rowCapacity: 4)
        #expect(w[12].bars.count == 1)
        #expect(w[12].bars[0].startColumn == 5 && w[12].bars[0].endColumn == 6)
        #expect(w[12].bars[0].continuesAfter)
    }
}
