# Missed repeating reminders: roll daily ones forward, remove one occurrence of the others (#129)

## Why

A missed repeating reminder stays red, and the only way to get rid of that one occurrence is to complete it (untrue) or delete the whole reminder. For an every-day task yesterday's copy has no use once today arrives.

## Done when

- `cd ios && swift test` passes, and the app builds for a generic iOS device.
- On the simulator, with real EventKit reminders: a missed every-day reminder reads due today after opening Stark, with the same time, and a missed weekly one stays red until removed with the button.
- A TestFlight build is uploaded.
- Not part of done, listed as not verified until checked on the phone: how Apple Reminders shows the moved date and alert, and whether a moved timed reminder alerts at once when its time has passed.

## Part 1: every-day reminders move on their own (chosen)

- Applies to an open reminder that is due before today, repeats every single day (daily, interval 1), is in a writable list, and whose repeat Stark can represent.
- Its due date moves to today. The time of day is kept, and alerts move with it (the existing edit path already does this).
- Nothing is recorded as done or skipped.
- Runs when Stark loads its data, returns to the foreground, or the day changes. Several missed days take one write. Running it again changes nothing.
- A failed write shows the usual error and leaves the reminder red.
- Left alone (stays red): every 2 days or more, weekly (including "Mon to Fri"), monthly, yearly; a repeat that ends after a number of times (effect of moving it is unverified); a repeat whose end date is before today.

## Part 2: Remove This Occurrence (addition, remove if unwanted)

- On the edit sheet of any other open repeating reminder, next to Done; same label as events.
- Moves the due date to the first repeat after the current due date that is today or later.
- Hidden when there is no such date, the repeat ends after a number of times, or Stark can't represent the repeat.

## Consequences

- The first launch moves every every-day reminder that is missed at that moment.
- The Reminders app shows the new date. In a shared list, others see it too.
- Stark has to be opened: until then Reminders, the widget and the Watch may show the old date.
- Reverses the 2026-11-15 rule that reminders have no skip. FAQ (app and website) must say what moves on its own.

## Constraints

- Apple Reminders has no per-occurrence delete; both parts are a due-date change.
- Date rules live in StarkKit, tested with a fake repository and a fixed clock and calendar, including a DST day. No EventKit work on the main actor.

## Approaches

1. **Move the due date in Reminders (chosen).** Every app agrees; it changes data without a tap, and only while Stark runs.
2. **Only draw it as today in Stark.** No data change, but Reminders, alerts and the rest still say yesterday. Not chosen.
3. **A button only, no automatic move.** Nothing changes unasked, but every missed daily task needs a tap. Not chosen for daily tasks.

## Not included

Swipe to remove on the list, a setting to turn the move off, any record of missed days.
