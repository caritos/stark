# Slim the engines to Apple-only inputs (#124) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the always-empty local `events:`/`reminders:` inputs and the dead code left by phase 3, retire attended/skipped marks, and fix the phase 3 review minors, with no other change in what the app does.

**Architecture:** Engines take `apple: AppleSnapshot` (and `plans:`) only. Tests that pin live behaviour through local `Event`/`Reminder` values are ported to Apple fixtures before the local inputs go; tests of local-store-only behaviour are deleted.

**Tech Stack:** Swift, SwiftUI, StarkKit (Swift Testing), EventKit; `web/` Go tests for task 9.

**Spec:** GitHub issue #124 (`gh issue view 124`), plus the owner's decision of 2026-12-05: **retire** attended/skipped marks.

## Global Constraints

- All paths under `ios/` unless they start with `web/` or `docs/`. Run `swift test` from `ios/`. Never `cd` to the main checkout; this is a worktree.
- Pure refactor except tasks 1 and 9. No visible change, no new feature, no new dependency.
- Keep: `EventOutcome`, `EventOutcomeRecord` (including `recordedAt`), `OutcomeEntry`, `SidecarData.outcomes`, `importLedger`, `importedAt`. Saved sidecar data must round-trip unchanged.
- Keep: `AgendaItem`, `sortAgendaItems`, `spanDays`, `OccurrenceExpander.expand(event:)` and `occurrences` (used by `FakeItemRepository`), `AgendaWindow.loadRange` and `PlannerDays.loadRange`.
- Leave `shared/` alone (its ICS code has tests under `shared/tests/` and belongs to the legacy cleanup).
- Porting a test keeps its behaviour and assertions; only the fixture changes. Plan block ids gain the `apple-` prefix; an Apple reminder with `dueHasTime: false` is date-only. Delete a test only if it pins local recurrence, exception dates, carried misses, `seriesID`, local overnight series or outcomes; list every deleted test and why in the report. If a ported test fails, that is a real difference: stop and report it, do not weaken the assertion.
- New Swift files are picked up by SwiftPM; `App/Stark/Stark.xcodeproj` only needs editing if an app file is added or removed.
- `swift test` does not compile the app. Any task touching `App/` also builds it: `cd App/Stark && xcodebuild -project Stark.xcodeproj -scheme Stark -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build -quiet`.

## Done when

- `cd ios && swift test` passes on a clean build; the app target (with widgets and Watch) builds for a generic iOS device.
- `grep -rn "buildAgendaItems\|dayDensity\|eventOutcome\|setEventOutcome\|EventOutcomeActions\|seriesID" ios/Sources ios/App ios/Tests` finds nothing.
- `cd web && make test-fast` passes.
- Simulator screenshots of agenda, month, week, day, planner, search and Weekly Review show the same content before and after, from the same seeded data.
- Merged to main, pushed, TestFlight build uploaded.
- Not part of done: the "Search taps did nothing" glitch (not reproducible on demand), deleting `shared/`, website deploy unless page copy changes, device checks.

## Review Focus

- A sidecar written by an older build with marks and `recordedAt`: still present after any later write (task 1 test).
- A dated open Apple reminder far outside the load range: still reaches the planner tray (task 5 test).
- An Apple event ending exactly at midnight, and a daily 22:00-02:00 series: one row per day in agenda, month, timeline and planner (tasks 5, 7).
- An older, superseded fetch failing while the newest is in flight: the loading state stays (task 9 test).
- A hung first fetch: the spinner ends with an error shown, never a silently empty calendar (task 9 test).

---

### Task 1: Retire attended/skipped marks

**Files:** `Sources/StarkKit/{Models/Event.swift,Items/ItemRouter.swift,Items/ItemSidecar.swift,Apple/AppleReadOnly.swift,Planner/AgendaBuilder.swift,Planner/DayPlanModel.swift,Planner/EventOutcomeActions.swift}`, `App/Stark/Stark/{AgendaRow,AppleItemDetailView,EditItemView}.swift`, tests.

**Interfaces — Produces:** `AgendaItem.withStoredItem(_ details: ItemDetails) -> AgendaItem`; `Event` has no `outcomes`; the outcome types live beside `ItemSidecar`.

- [ ] Add `ItemSidecarTests.marksFromOlderBuildsSurviveALaterWrite`: seed a sidecar JSON with one outcome entry (with `recordedAt`), `importLedger` and `importedAt`; do an unrelated `update`; reload; all three equal the seeded values. It passes before the change and must still pass after.
- [ ] Delete `setEventOutcome` (both), `eventOutcome`, `ItemRouter.now`, `ItemSidecar.setOutcome/clearOutcome/outcome(for:)` (keep `remap` moving marks and the storage sort), `Event.outcomes`, `AgendaItem.outcome`, its `sortGroup` use, the `DayPlanModel` skipped filter, the row glyph and `hasOutcome`, and the detail view's outcome read. Inline `EventOutcomeActions` into `EditItemView` and delete the file and its test.
- [ ] Tests that seeded marks through the deleted methods seed through `update`.
- [ ] `swift test`, app build, commit.

### Task 2: Small dead code

**Interfaces — Produces:** `AppleAccessChange.action` and `AppleSettings.showsCalendars` without `isEnabled`; `PendingCompletions` has only the `asyncCommit` initialiser.

- [ ] Remove `AppleOverlayModel.isEnabled` and both `isEnabled` inputs, `SheetErrorBanner.isNotice`, `ItemSidecar.planBlocks(for:externalID:)` and its test.
- [ ] Remove the synchronous `PendingCompletions(commit:)` init; port `PendingCompletionsTests` to `asyncCommit`, awaiting the commit deterministically (no sleeps). All behaviours stay covered.
- [ ] `swift test`, app build, commit.

### Task 3: Apple test fixtures; slim TagAutocomplete and SearchResults

**Interfaces — Produces:** one test helper `Tests/StarkKitTests/AppleFixtures.swift` building `AppleCalendarEvent`, `AppleReminder` and `AppleSnapshot` with defaulted arguments (reuse it in tasks 4-8; fold existing per-file builders into it only where touched). `TagAutocomplete.suggestions(for:apple:)`; `SearchResults.find(apple:query:today:)`.

- [ ] Write the helper; port the affected tests to `apple:` while old signatures still compile; run green.
- [ ] Drop the local parameters and the local representative-occurrence helpers; update `SearchView`, `TagSuggestionRow`. `swift test`, app build, commit.

### Task 4: Slim WeeklyReview

**Interfaces — Produces:** `WeeklyReview.summary(weekStarting:today:apple:)`.

- [ ] Port bucketing, week boundary, overdue-by-real-occurrence, month straddle and share-text tests to Apple fixtures; green.
- [ ] Drop the local parameters; update `WeeklyReviewView`. `swift test`, app build, commit.

### Task 5: Slim DayPlanModel and DayHistory

**Interfaces — Produces:** `DayPlanModel.make(day:today:plans:plannedElsewhere:apple:calendar:)` (one `plans:` list); `DayPlanModel.doneBlock` replaced by `appleDoneBlock`; `DayHistory.make(day:today:plans:apple:)`; `weekStats(containing:plans:apple:...)` without `reminders`. `combinedPlans` goes; `PlannerPlans` is reduced to what still changes data (delete it if nothing).

- [ ] Port DayPlanModel, DayPlanModelElsewhere, PlanDraft, PlanDraftComplete, PlanSession, TrayPane and DayHistory tests first (tray membership and order, plan matching, banner vs timeline including midnight ends, lapsed days, done blocks). Keep dedupe behaviour only if two lists can still reach the model; check `PlannerView` before deciding, and say what you found.
- [ ] Add `farOutOfRangeAppleReminderReachesTray` if no equivalent exists.
- [ ] Drop the local inputs, the local one-off loop, the `isRecurring` tray filter only if no Apple row can need it (`AgendaItem.isRecurring` for Apple rows: check), and the `OccurrenceExpander` use; update `PlannerView`. `swift test`, app build, commit.

### Task 6: Slim densities

**Interfaces — Produces:** `gridDensity(month:today:plans:apple:...)`, `yearDensity(year:today:plans:apple:...)` without `events`/`reminders`; `dayDensity` deleted.

- [ ] Move `AgendaDensityTests` and `GridDensityTests` onto `gridDensity` with Apple fixtures, including the timing tests (generate a large snapshot, same sizes and limits).
- [ ] Delete `dayDensity` and the local inputs; update `MonthGridView`, `YearView` and their input structs. `swift test`, app build, commit.

### Task 7: Slim timeline, month layout and agenda merge

**Interfaces — Produces:** `timelineAgendaItems(plans:apple:days:today:...)`; `agendaWithApple(snapshot:plans:range:today:)`; `applyPlans(_:plans:today:apple:)`.

- [ ] Give `MonthLayout` and `TimelineLayout` test rows an `appleSource`; port the AgendaWithApple, PlanAgenda, PlanAgendaApple and TimelineLayout tests; green.
- [ ] Drop `local`/`reminders` parameters and the `appleSource == nil` branches; update `AgendaView`, `FullDayView`, `FullWeekView`, `FullMonthView`, `FullQuarterView` and their input structs. `swift test`, app build, commit.

### Task 8: Delete buildAgendaItems

- [ ] Port the live behaviours still tested through it (edge-day headers, DST day, event starting before the window, completed sorts last, deterministic and priority order) to `mergeAppleItems`.
- [ ] Delete `buildAgendaItems`, `OccurrenceExpander.expand(reminder:)`, `Reminder.seriesID`. The Done-when grep finds nothing. `swift test`, app build, commit.

### Task 9: Phase 3 review minors

- [ ] Test first: a superseded fetch that fails does not end the first-load wait (`LatestReloadGate` calls `failed` only for the newest generation).
- [ ] Test first, with an injected scheduler: if the first fetch has not finished after 15 seconds, the wait ends and the error text `Calendar and Reminders are taking longer than expected.` is reported; a later success clears it and shows the data.
- [ ] Show `errors.message` in the Search and Weekly Review sheets using the existing banner.
- [ ] `App/Stark/Stark/FAQView.swift`: add what `web/public/pages/privacy.html` and `faq.html` already say about the import record and marks from earlier versions, checked against current behaviour.
- [ ] `web/api/internal/web/web_test.go`: `TestPagesDoNotOfferTheImport` strips tags and entities; the marks test also fails on any phrasing that offers to mark an event attended or skipped; `TestPrivacyDatedAndMentionsData` collapses whitespace. See each hardened test fail on a temporary page edit, then revert it.
- [ ] `swift test`, app build, `cd web && make test-fast`, commit.

### Task 10: Comments, docs, real run

- [ ] Fix the stale comments (`grep -rniE "local (store|behaviour|reminder|event|series|item)|Stark's own|90-day" ios/Sources ios/App`), `docs/ios-feature-notes.md`, and the agenda/overdue paragraphs in `CLAUDE.md`; add a dated Done / Not yet verified / Deferred entry to `docs/claude-md-log-archive.md`.
- [ ] Simulator: screenshots of the seven screens listed in "Done when", from main and from this branch with the same data; read them and report differences.
