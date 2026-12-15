import Foundation
import Testing
@testable import PokeBattleCore
@testable import PokeBattleAI
@testable import PokeBattleMultiplayer

/// Pins down `Event.mirrored` (every side flips, nothing else changes),
/// `Event.side` and the JSON form.
@Suite("Event mirroring")
struct EventMirroringTests {
    /// One of every case, each happening to the player.
    static let events: [Event] = [
        .used(.player, moveName: "tackle"),
        .usedItem(.player, itemName: "potion"),
        .statusCured(.player, .burn),
        .ballShook(.player, count: 2),
        .caught(.player),
        .brokeFree(.player),
        .missed(.player),
        .damaged(.player, amount: 42, effectiveness: 2, crit: true),
        .statusApplied(.player, .burn),
        .statusTick(.player, .poison, amount: 6),
        .statChanged(.player, stat: "attack", delta: -1),
        .statAtLimit(.player, stat: "attack", rising: true),
        .ppSpent(.player, moveName: "tackle"),
        .ppRestored(.player, moveName: "tackle", amount: 10),
        .gettingPumped(.player),
        .mistStarted(.player),
        .protectedByMist(.player),
        .mistEnded(.player),
        .healed(.player, amount: 20),
        .recoil(.player, amount: 10),
        .recharging(.player),
        .wokeUp(.player),
        .fastAsleep(.player),
        .frozenSolid(.player),
        .thawed(.player),
        .fullyParalyzed(.player),
        .lostFocus(.player),
        .flinched(.player),
        .failed(.player),
        .hitCount(.player, count: 3),
        .fainted(.player),
        .ended(winner: .player),
    ]

    /// `Event` isn't `Equatable`; its JSON form covers every field.
    static func json(_ event: Event) throws -> [String: AnyHashable] {
        let data = try JSONEncoder().encode(event)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: AnyHashable])
    }

    @Test("Flips the side and keeps every other field", arguments: events)
    func flipsSide(_ event: Event) throws {
        var expected = try Self.json(event)
        let key = expected["side"] != nil ? "side" : "winner"
        expected[key] = "opponent"
        #expect(try Self.json(event.mirrored) == expected)
    }

    @Test("Mirroring twice gives the original event", arguments: events)
    func roundTrips(_ event: Event) throws {
        #expect(try Self.json(event.mirrored.mirrored) == Self.json(event))
    }

    @Test("A draw stays a draw")
    func draw() throws {
        #expect(try Self.json(Event.ended(winner: nil).mirrored) == Self.json(.ended(winner: nil)))
    }

    @Test("Reports the side it happens to", arguments: events)
    func side(_ event: Event) {
        if case .ended = event {
            #expect(event.side == nil)
        } else {
            #expect(event.side == .player)
            #expect(event.mirrored.side == .opponent)
        }
    }

    @Test("Decodes what it encodes", arguments: events)
    func codingRoundTrip(_ event: Event) throws {
        let decoded = try JSONDecoder().decode(Event.self, from: JSONEncoder().encode(event))
        #expect(try Self.json(decoded) == Self.json(event))
    }

    @Test("Keeps its wire format", arguments: [
        (Event.damaged(.player, amount: 42, effectiveness: 2, crit: true),
         #"{"type":"damaged","side":"player","amount":42,"effectiveness":2,"crit":true}"#),
        (.statusTick(.opponent, .poison, amount: 6), #"{"type":"statusTick","side":"opponent","status":"poison","amount":6}"#),
        (.caught(.opponent), #"{"type":"caught","side":"opponent"}"#),
        (.ended(winner: nil), #"{"type":"ended"}"#),
    ])
    func wireFormat(_ event: Event, json: String) throws {
        let expected = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: AnyHashable])
        #expect(try Self.json(event) == expected)
    }
}
