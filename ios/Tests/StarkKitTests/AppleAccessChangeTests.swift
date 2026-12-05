// ios/Tests/StarkKitTests/AppleAccessChangeTests.swift
import Testing
@testable import StarkKit

@Suite("AppleAccessChange")
struct AppleAccessChangeTests {
    private func action(_ previous: AppleAccess, _ current: AppleAccess) -> AppleAccessChange {
        AppleAccessChange.action(previous: previous, current: current)
    }

    @Test func unchangedGrantedDoesNothing() {
        #expect(action(.granted, .granted) == .none)
    }

    @Test func becomingGrantedReloads() {
        #expect(action(.denied, .granted) == .reload)
        #expect(action(.notAsked, .granted) == .reload)
        #expect(action(.writeOnly, .granted) == .reload)
    }

    @Test func losingGrantedClears() {
        #expect(action(.granted, .denied) == .clear)
        #expect(action(.granted, .writeOnly) == .clear)
        #expect(action(.granted, .notAsked) == .clear)
    }

    @Test func notGrantedToAnotherNotGrantedDoesNothing() {
        #expect(action(.denied, .writeOnly) == .none)
        #expect(action(.notAsked, .denied) == .none)
        #expect(action(.denied, .denied) == .none)
    }
}
