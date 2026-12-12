# Missed days and Remove This Occurrence (#129) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Missed every-day reminders read "Missed N days" and one check means done for today; other repeating reminders can drop one occurrence.

**Architecture:** All rules in StarkKit. The Apple snapshot carries one new flag (`repeatsEveryDay`); completion and removal are due-date/complete calls on `ItemRepository`, shared by the router and the Watch handler. No Apple write without a tap.

**Tech Stack:** Swift, SwiftUI, EventKit, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-12-reminder-roll-forward-design.md`

## Global Constraints

- Label: `Missed 1 day`, `Missed N days`, `Missed 90+ days` from 90 (`AgendaWindow.overdueLookbackDays`); with a time, `9:00 AM · Missed 2 days`.
- Every day = one rule, daily, interval 1, no by-day/month-day/positional/month parts, representable.
- Button label: `Remove This Occurrence`.
- Tests: `cd ios && swift test`. TDD: failing test first. Tests use a fixed `now` and a gregorian calendar with a fixed time zone.
- No EventKit work on the main actor. Logic in `ios/Sources/StarkKit`, never in views.
- After adding a Swift file under `ios/App`, run the project generator (`xcodegen generate` in `ios/App/Stark` if `project.yml` is there) and commit the project file.
- Commit messages end with the two attribution lines given in the brief.

## Done when

- `cd ios && swift test` passes; `xcodebuild` generic iOS Release build (`CODE_SIGNING_ALLOWED=NO`) succeeds.
- On the simulator against real EventKit: the label shows; a timed daily miss checked off before its time leaves the next one tomorrow; Remove This Occurrence moves a weekly one.
- TestFlight build uploaded.
- Not part of done: Apple's alerts for overdue or moved reminders (device check).

## Review Focus

- A second commit after Done (the 2.5 s checkbox timer) must not complete tomorrow's occurrence.
- A repeat that ends by count or `until` must never be moved past its end.
- Monthly/yearly on day 29-31: moving the date would change the series' day, so no button.
- A daylight-saving day must not change N or the reminder's time of day.
- A read-only list: no write is attempted.

---

### Task 1: "Missed N days"

**Files:**
- Create: `ios/Sources/StarkKit/Planner/MissedLabel.swift`, `ios/Tests/StarkKitTests/MissedLabelTests.swift`
- Modify: `Models/RecurrenceRule.swift`, `Apple/AppleModels.swift` (`AppleReminder`, `AppleSource`), `Apple/AppleMerge.swift` (`appleReminderValue`), `App/Stark/Stark/EventKitProvider.swift` (`map`), `AgendaRow.swift`, `EditItemView.swift`

**Interfaces (produces):**
- `RecurrenceRule.isEveryDay: Bool`
- `AppleReminder(..., repeatsEveryDay: Bool = false)` and `AppleSource(..., repeatsEveryDay: Bool = false)`
- `MissedLabel.text(days: Int) -> String`
- `AgendaItem.missedDays(today: Date, calendar: Calendar = gregorian) -> Int?` (nil unless every-day and overdue)
- `AgendaItem.missedLine(today: Date, calendar: Calendar = gregorian, time: (Date) -> String) -> String?` (time omitted when `occurrence` is local midnight)

- [ ] Failing tests: `text` for 1, 2, 89, 90, 200; `isEveryDay` true for `.daily`, false for interval 2, daily with `byDay`, weekly Mon-Fri; rows built by `mergeAppleItems` give `missedDays` 1 for due yesterday, 2 across a DST change, nil for a non-every-day series, a completed one, and one due today; `missedLine` = `Missed 1 day` (date-only) and `T · Missed 2 days` (timed).
- [ ] Implement. Provider: `repeatsEveryDay` = `AppleItemRepository.starkRule(reminder.recurrenceRules, isAllDay: false).0?.isEveryDay == true`.
- [ ] Row: when `today` is non-nil and `missedLine` is non-nil it replaces the overdue text in `timeLine` (so VoiceOver, detail sheet and planned-row secondary line follow) and in `drawnTimeText`, still red. Editor: a footnote with `missedLine` under the Due fields when non-nil (`EditItemView` needs `today`, passed from `AgendaItemDetailSheet`).
- [ ] `swift test` passes; generic iOS build succeeds; commit.

### Task 2: one check = done for today

**Files:**
- Create: `ios/Sources/StarkKit/Items/ReminderCompletion.swift`, `ios/Tests/StarkKitTests/ReminderCompletionTests.swift`
- Modify: `Items/ItemRouter.swift` (`complete`), `Watch/WatchCommandHandler.swift`

**Interfaces (produces):**
- `func completeReminder(_ ref: AppleItemRef, on date: Date, repository: any ItemRepository, now: Date, calendar: Calendar) async throws`
- `ItemRouter.complete(id:on:now: Date = Date())`; `WatchCommandHandler.init(..., now: @escaping @Sendable () -> Date = { Date() })`

**Rule:** read `details`; if the reminder is every-day, representable, writable, `rule.count == nil`, `until` nil or not before today, timed, its due day is before today, AND today at its time of day is after `now`: patch `due` to today at that time, then `complete(ref, on: today)`. Otherwise `complete(ref, on: date)` unchanged. A failed `details` read falls through to the plain complete.

- [ ] Failing tests with `FakeItemRepository(now:)`: timed miss checked before its time leaves due = tomorrow same time and exactly one completed copy; the same checked after its time = tomorrow (no extra write); date-only miss = tomorrow; calling again with the missed date changes nothing; count-limited, past-`until`, weekly, and read-only behave as a plain complete (read-only throws `.notWritable`, nothing moved); DST day keeps the wall-clock time; the Watch `.complete` command gives the same result.
- [ ] Implement; `swift test` passes; commit.

### Task 3: Remove This Occurrence for other repeating reminders

**Files:**
- Create: `ios/Sources/StarkKit/Items/ReminderSkip.swift`, `ios/Tests/StarkKitTests/ReminderSkipTests.swift`
- Modify: `Items/ItemDeletePrompt.swift`, `Items/ItemRouter.swift`, `App/Stark/Stark/EditItemView.swift`, `Tests/StarkKitTests/Issue125GapTests.swift` (its reminder expectation)

**Interfaces (produces):**
- `ReminderSkip.nextDue(details: ItemDetails, today: Date, calendar: Calendar) -> Date?`
- `ItemDeletePrompt.offersRemoveOccurrence(_:details:today: Date = Date(), calendar: Calendar = gregorian)`
- `ItemRouter.removeReminderOccurrence(id: String, today: Date = Date()) async throws` (throws `.unsupported` when `nextDue` is nil; calls `onDidWrite` after the write)

**Rule:** nil unless open, writable, representable, has due and a rule, not every-day, `count == nil`; nil for monthly/yearly without `byPositionalDay` when any of `byMonthDay ?? [due's day]` is over 28. Otherwise the first `OccurrenceExpander.occurrences(anchor: due, rule:, exceptionDates: [], in:)` date that is both after `due` and on or after start of today (nil past `until`).

- [ ] Failing tests: weekly due Fri 2026-12-11, today 12-12 -> 12-18, same time; weekly Mon+Thu; every 3 days missed by 7 keeps phase; due today -> next one; `until` passed -> nil; count -> nil; monthly on the 31st -> nil, on the 15th -> next month; every-day -> nil; the router writes only `due`, and `nextDue == nil` writes nothing.
- [ ] Implement. Editor: the existing button shows for reminders too; `skipOccurrence()` calls `removeReminderOccurrence`. Update the `EditItemView` header comment.
- [ ] `swift test` passes; generic iOS build succeeds; commit.

### Task 4: wording, real run, ship (controller)

- [ ] FAQ (`App/Stark/Stark/FAQView.swift` "How do repeating reminders work?" and `web/public/pages/faq.html`): replace the "no skip" sentence with both behaviours; a note in `docs/ios-feature-notes.md`; dated log entry in `docs/claude-md-log-archive.md`.
- [ ] Simulator run against real EventKit (temporary seeding code, reverted; screenshots) for the three "Done when" behaviours.
- [ ] Whole-branch review, merge to main, full suite on the merge, push, `ios/App/ship.sh`, commit the build bump. Website deploy and issue comment.
