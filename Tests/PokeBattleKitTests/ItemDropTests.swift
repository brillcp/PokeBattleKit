import Foundation
import Testing
@testable import PokeBattleCore

/// Pins down item drops: one roll out of 100, each held item taking its
/// share in order.
@Suite("Item drops")
struct ItemDropTests {
    static let pikachu = [
        HeldItem(name: "light-ball", rarity: 5),
        HeldItem(name: "oran-berry", rarity: 50),
    ]

    @Test("Each held item takes its share of the 100, in order")
    func shares() {
        #expect(ItemDrop.drop(from: Self.pikachu, roll: 0) == "light-ball")
        #expect(ItemDrop.drop(from: Self.pikachu, roll: 4) == "light-ball")
        #expect(ItemDrop.drop(from: Self.pikachu, roll: 5) == "oran-berry")
        #expect(ItemDrop.drop(from: Self.pikachu, roll: 54) == "oran-berry")
        #expect(ItemDrop.drop(from: Self.pikachu, roll: 55) == nil, "Past them all: nothing held")
    }

    @Test("A Pokémon that holds nothing drops nothing")
    func nothingHeld() {
        var generator = SeededGenerator(state: 1)
        #expect(ItemDrop.roll(from: [], using: &generator) == nil)
        #expect(ItemDrop.drop(from: [], roll: 0) == nil)
    }

    @Test("An item held every time always drops")
    func alwaysHeld() {
        var generator = HighRollGenerator()
        #expect(ItemDrop.roll(from: [HeldItem(name: "leftovers", rarity: 100)], using: &generator) == "leftovers")
    }

    @Test("Over many rolls, drops come at about their chances")
    func chances() {
        var generator = SeededGenerator(state: 42)
        let rolls = 10_000
        var counts: [String: Int] = [:]
        for _ in 0..<rolls {
            if let item = ItemDrop.roll(from: Self.pikachu, using: &generator) {
                counts[item, default: 0] += 1
            }
        }
        #expect(abs(Double(counts["light-ball", default: 0]) / Double(rolls) - 0.05) < 0.01)
        #expect(abs(Double(counts["oran-berry", default: 0]) / Double(rolls) - 0.50) < 0.02)
    }
}

/// Pins down treasures: priced from PokeAPI, and nothing in battle.
@Suite("Treasures")
struct TreasureTests {
    @Test("Treasures have PokeAPI's prices, cheapest first, and aren't battle items")
    func prices() {
        #expect(Treasure.price(of: "nugget") == 10000)
        #expect(Treasure.price(of: "tiny-mushroom") == 500)
        #expect(Treasure.price(of: "potion") == nil)
        #expect(Treasure.price(of: "relic-crown") == 600_000, "Not priced in PokeAPI: ours")
        #expect(Treasure.names.first == "stretchy-spring")
        #expect(Set(Treasure.names).count == Treasure.names.count)
        #expect(Treasure.names.allSatisfy { BattleItem.named($0) == nil })
        #expect(Treasure.names.compactMap(Treasure.price(of:)) == Treasure.names.compactMap(Treasure.price(of:)).sorted())
    }
}
