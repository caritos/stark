// ios/Tests/StarkKitTests/AppleMergeTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("AppleMerge")
struct AppleMergeTests {
    private let when = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(source: AppleSource = AppleFixtures.eventSource) -> AgendaItem {
        let event = Event(id: "e", title: "Lunch", start: when)
        return AgendaItem(kind: .event(event), occurrence: when, displayDate: when, isOverdue: false, appleSource: source)
    }

    @Test func appleSourceKeptByInit() {
        let source = AppleSource(calendarID: "c1", calendarTitle: "Work", colorHex: "#FF0000", isReminder: false)
        let built = item(source: source)
        #expect(built.appleSource == source)
        #expect(built.id == item().id)
    }

    @Test func onlyAnUnwritableRowIsReadOnly() {
        // Task 9: read-only means an Apple row Stark can't write; a writable one is editable.
        let source = AppleSource(calendarID: "c1", calendarTitle: "Work", colorHex: "#FF0000", isReminder: false,
                                 isWritable: false)
        #expect(item(source: source).isReadOnly)
        let writable = AppleSource(calendarID: "c1", calendarTitle: "Work", colorHex: "#FF0000", isReminder: false)
        #expect(!item(source: writable).isReadOnly)
    }
}
