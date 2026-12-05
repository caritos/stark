import Foundation
@testable import StarkKit

/// Shared builders for Apple Calendar / Reminders test values. Every argument is defaulted, so a
/// test names only what it is about.
enum AppleFixtures {
    /// 2026-09-23 09:00 local, the default start of an event.
    static var defaultStart: Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 9))!
    }

    /// An event calendar.
    static func calendar(id: String = "cal1", title: String = "Work", accountName: String = "iCloud",
                         colorHex: String? = nil, isWritable: Bool = true, isLocalOnly: Bool = false,
                         isBirthdayCalendar: Bool = false) -> AppleCalendarInfo {
        AppleCalendarInfo(id: id, title: title, accountName: accountName, colorHex: colorHex, isReminderList: false,
                          isWritable: isWritable, isLocalOnly: isLocalOnly, isBirthdayCalendar: isBirthdayCalendar)
    }

    /// A reminder list.
    static func list(id: String = "list1", title: String = "Inbox", accountName: String = "iCloud",
                     colorHex: String? = nil, isWritable: Bool = true, isLocalOnly: Bool = false) -> AppleCalendarInfo {
        AppleCalendarInfo(id: id, title: title, accountName: accountName, colorHex: colorHex, isReminderList: true,
                          isWritable: isWritable, isLocalOnly: isLocalOnly)
    }

    /// `id` is unique unless given; the merged row's id is `apple-<id>`.
    static func event(_ id: String = UUID().uuidString, title: String = "Event", notes: String? = nil,
                      location: String? = nil, url: String? = nil, start: Date = defaultStart, end: Date? = nil,
                      isAllDay: Bool = false, calendar: AppleCalendarInfo = AppleFixtures.calendar(),
                      birthdayContactID: String? = nil, timeZoneID: String? = nil,
                      joinLink: ConferenceLink? = nil) -> AppleCalendarEvent {
        AppleCalendarEvent(id: id, title: title, notes: notes, location: location, url: url, start: start, end: end,
                           isAllDay: isAllDay, calendar: calendar, birthdayContactID: birthdayContactID,
                           timeZoneID: timeZoneID, joinLink: joinLink)
    }

    /// Undated and open unless told otherwise. `dueHasTime: false` makes `due` date-only.
    /// `isCompleted` follows `completedAt` unless given.
    static func reminder(_ id: String = UUID().uuidString, title: String = "Reminder", notes: String? = nil,
                         due: Date? = nil, dueHasTime: Bool = true, isCompleted: Bool? = nil,
                         completedAt: Date? = nil, priority: Int? = nil,
                         calendar: AppleCalendarInfo = AppleFixtures.list(), url: String? = nil,
                         isRecurring: Bool = false) -> AppleReminder {
        AppleReminder(id: id, title: title, notes: notes, due: due, dueHasTime: dueHasTime,
                      isCompleted: isCompleted ?? (completedAt != nil), completedAt: completedAt, priority: priority,
                      calendar: calendar, url: url, isRecurring: isRecurring)
    }

    static func snapshot(events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = [],
                         birthYears: [String: Int] = [:]) -> AppleSnapshot {
        AppleSnapshot(events: events, reminders: reminders, birthYears: birthYears)
    }
}
