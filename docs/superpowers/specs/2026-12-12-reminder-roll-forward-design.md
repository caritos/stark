# Missed repeating reminders: "Missed N days" for daily ones, remove one occurrence of the others (#129)

## Why

A missed repeating reminder stays red with an old date, and the only way to get rid of that one occurrence is to complete it (untrue) or delete the whole reminder. For an every-day task what matters is that it is due today and how many days were missed.

## Done when

- `cd ios && swift test` passes, and the app builds for a generic iOS device.
- On the simulator, with real EventKit reminders: a missed every-day reminder reads "Missed N days" in today's list; checking it off once, before its time of day, leaves the next one tomorrow; a missed weekly one is cleared with the button.
- A TestFlight build is uploaded.
- Not part of done, listed as not verified until checked on the phone: whether Apple alerts again for an overdue daily reminder, and how Reminders shows a moved date and alert.

## Part 1: every-day reminders read "Missed N days" (chosen: show only)

- Applies to an open reminder due before today that repeats every single day (daily, interval 1).
- Nothing in Apple changes until the owner taps.
- The row stays in today's list. Its red date is replaced by "Missed 1 day" / "Missed N days", after the time when there is one ("9:00 AM · Missed 2 days"). N is the calendar days from the due date to today, capped at "90+ days" as overdue is now. The detail sheet reads the same.
- Checking it off (checkbox or Done) means done for today: the next one is tomorrow and the count is gone. For a timed reminder whose time today is still ahead, EventKit would stop at today's occurrence, so Stark first moves the due date to today and then completes. Stark offers this only where it can already write the reminder.
- Left as now (red date): every 2 days or more, weekly (including "Mon to Fri"), monthly, yearly, and a repeat Stark cannot represent. A repeat that ends after a number of times keeps today's behaviour when checked off (moving its date is unverified).

## Part 2: Remove This Occurrence (addition, remove if unwanted)

- On the edit sheet of any other open repeating reminder, next to Done; same label as events.
- Moves the due date to the first repeat after the current due date that is today or later.
- Hidden when there is no such date, the repeat ends after a number of times, or Stark can't represent the repeat.

## Consequences

- The Reminders app still shows the old date and counts the item as overdue.
- The widget and the Watch keep showing what they show now.
- Reverses the 2026-11-15 rule that reminders have no skip. FAQ (app and website) must describe both behaviours.

## Constraints

- Date and label rules live in StarkKit, tested with a fake repository and a fixed clock and calendar, including a DST day. No EventKit work on the main actor.

## Approaches

1. **Show only (chosen).** The count comes from the real due date, nothing changes unasked; Reminders and its alerts still see the old date.
2. **Move the date and keep our own count.** Every app agrees; needs a sidecar record that drifts when the reminder is edited or completed elsewhere. Not chosen.
3. **A button only.** Every missed daily task needs a tap and there is no count. Not chosen for daily tasks.

## Not included

"Missed N days" on the widget, Watch, Search and Weekly Review; swipe to remove; any history of missed days.
