// ios/Sources/StarkKit/Items/ItemDeletePrompt.swift
import Foundation

/// What the edit sheet's Delete confirmation says, whether the item counts as a series, and whether
/// the sheet offers "Remove This Occurrence".
public enum ItemDeletePrompt {
    /// The item repeats: its own rule, or an Apple repeat Stark can't represent (that rule reads as
    /// nil, so `isRecurring` is false, but Apple still deletes the whole series).
    public static func isSeries(isRecurring: Bool, details: ItemDetails?) -> Bool {
        isRecurring || details?.hasUnrepresentableRepeat == true
    }

    /// The edit sheet's Remove This Occurrence: a recurring event, or a repeating reminder with a
    /// next date to move to (`ReminderSkip.nextDue`).
    public static func offersRemoveOccurrence(_ item: AgendaItem, details: ItemDetails?, today: Date = Date(),
                                              calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        switch item.kind {
        case .event:
            return isSeries(isRecurring: item.isRecurring, details: details)
        case .reminder:
            guard let details else { return false }
            return ReminderSkip.nextDue(details: details, today: today, calendar: calendar) != nil
        }
    }

    /// `appleApp` is "Calendar" or "Reminders" for an Apple item, nil when the row has no
    /// Apple source (plain wording). An event
    /// the owner organises with invitees adds that they may be notified (deleting it in Apple can
    /// send them a cancellation, depending on the account).
    public static func message(isRecurring: Bool, appleApp: String?, details: ItemDetails?) -> String {
        let series = isSeries(isRecurring: isRecurring, details: details)
        guard let appleApp else {
            return series ? "This deletes all future occurrences." : "This cannot be undone."
        }
        var text = series ? "This deletes every occurrence from \(appleApp)." : "This deletes it from \(appleApp)."
        if let details, details.event != nil, details.hasAttendees, !details.isInviteeOnly {
            text += " It has invitees, who may be notified."
        }
        return text
    }
}
