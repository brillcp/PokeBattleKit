import Foundation
import Testing
@testable import PokeBattleCore

/// Pins down loot: held items first, then the level's pool a quarter of
/// the time, and always for a legendary.
@Suite("Loot")
struct LootTests {
    @Test("Every item in every pool can drop")
    func everyEntryCanDrop() {
        for level in [1, 16, 31, 46, 70] {
            for type in Loot.types {
                for entry in Loot.pool(level: level, types: [type]) {
                    #expect(!entry.names.isEmpty)
                    #expect(entry.weight > 0)
                    for name in entry.names {
                        #expect(Loot.canDrop(name), "\(name) at \(level), \(type)")
                    }
                }
            }
        }
    }

    @Test("Pools get better with the opponent's level")
    func tiers() {
        #expect(names(level: 5).contains("potion"))
        #expect(names(level: 20).contains("sitrus-berry"))
        #expect(names(level: 40).contains("hyper-potion"))
        #expect(names(level: 50).contains("max-potion"))
        #expect(!names(level: 5).contains("max-potion"))
    }

    @Test("Types add the treasures they lean towards")
    func typeFlavor() {
        #expect(names(level: 5, types: ["water"]).isSuperset(of: ["pearl", "heart-scale", "water-tera-shard"]))
        #expect(names(level: 20, types: ["fire"]).contains("fire-gem"))
        #expect(names(level: 40, types: ["fire"]).contains("flame-plate"))
        #expect(!names(level: 40, types: ["normal"]).contains { $0.hasSuffix("-plate") }, "Normal has no Plate")
        #expect(names(level: 40, types: ["rock"]).contains("helix-fossil"))
        #expect(names(level: 35, types: ["rock"]).contains("rare-bone"))
        #expect(names(level: 50, types: ["grass"]).contains("balm-mushroom"))
        #expect(!names(level: 5, types: ["normal"]).contains("stardust"))
    }

    @Test("A set entry picks its items evenly")
    func sets() {
        let pool = [Loot.Entry("potion", weight: 1), Loot.Entry(oneOf: ["a", "b", "c", "d"], weight: 1)]
        #expect(Loot.pick(from: pool, roll: 0.4) == "potion")
        #expect(Loot.pick(from: pool, roll: 0.5) == "a")
        #expect(Loot.pick(from: pool, roll: 0.7) == "b")
        #expect(Loot.pick(from: pool, roll: 0.99) == "d")
    }

    @Test("Every new battle item and treasure can turn up in some pool")
    func everythingDrops() {
        let dropped = Set([1, 16, 31, 46].flatMap { level in
            Loot.types.flatMap { Loot.pool(level: level, types: [$0]).flatMap(\.names) }
        })
        let unreachable = Set(Treasure.names).subtracting(dropped)
        #expect(unreachable.isEmpty, "\(unreachable.sorted())")
        let battle: Set = [
            "ether", "max-ether", "elixir", "max-elixir", "leppa-berry", "x-accuracy", "dire-hit", "guard-spec",
            "rage-candy-bar", "revival-herb", "max-honey", "sport-ball", "friend-ball",
        ]
        #expect(battle.isSubset(of: dropped))
    }

    @Test("A held item that can drop comes first")
    func heldItemFirst() {
        let held = [HeldItem(name: "sitrus-berry", rarity: 50)]
        #expect(drop(held, heldRoll: 0, chanceRoll: 0, poolRoll: 0) == "sitrus-berry")
        #expect(drop(held, heldRoll: 50, chanceRoll: 0, poolRoll: 0) == "oran-berry", "Missed: the pool rolls instead")
    }

    @Test("A held item that can't drop is skipped, and the pool rolls a quarter of the time")
    func unusableHeldItem() {
        let held = [HeldItem(name: "light-ball", rarity: 100)]
        #expect(drop(held, heldRoll: 0, chanceRoll: 0, poolRoll: 0) == "oran-berry")
        #expect(drop(held, heldRoll: 0, chanceRoll: 0.24, poolRoll: 0) == "oran-berry")
        #expect(drop(held, heldRoll: 0, chanceRoll: 0.25, poolRoll: 0) == nil)
    }

    @Test("A legendary always drops from the top pool")
    func legendary() {
        let drop = Loot.drop(
            heldItems: [], level: 50, types: [], isLegendary: true, heldRoll: 99, chanceRoll: 0.99, poolRoll: 0.9999
        )
        #expect(drop == "relic-gold", "The last item of the top pool")
    }

    @Test("About a quarter of wins drop from the pool")
    func chance() {
        var generator = SeededGenerator(state: 7)
        let rolls = 10_000
        let drops = (0..<rolls).filter { _ in
            Loot.roll(heldItems: [], level: 20, types: [], isLegendary: false, using: &generator) != nil
        }.count
        #expect(abs(Double(drops) / Double(rolls) - Loot.dropChance) < 0.02)
    }

    private func drop(_ held: [HeldItem], heldRoll: Int, chanceRoll: Double, poolRoll: Double) -> String? {
        Loot.drop(
            heldItems: held, level: 5, types: [], isLegendary: false,
            heldRoll: heldRoll, chanceRoll: chanceRoll, poolRoll: poolRoll
        )
    }

    private func names(level: Int, types: [String] = []) -> Set<String> {
        Set(Loot.pool(level: level, types: types).flatMap(\.names))
    }
}
