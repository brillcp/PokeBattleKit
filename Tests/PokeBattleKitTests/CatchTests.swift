import Foundation
import Testing
@testable import PokeBattleCore
@testable import PokeBattleAI
@testable import PokeBattleMultiplayer

/// Pins down Poké Balls: the catch formula, ball bonuses, and catching in
/// the engine.
/// Always returns the largest value, so `Double.random(in: 0..<1)` is just
/// under 1.
struct HighRollGenerator: RandomNumberGenerator {
    mutating func next() -> UInt64 { .max }
}

@Suite("Catching")
struct CatchTests {
    /// A wild Pokémon with a capture rate.
    struct WildPokemon: PokemonData {
        var id = 12
        var name = "Wild"
        var frontSprite = ""
        var backSprite: String? = nil
        var typeNames = ["normal"]
        var statLookup: [String: Int] = [:]
        var captureRate: Int? = 45
    }

    static func wild(rate: Int? = 45, types: [String] = ["normal"]) -> Combatant {
        Combatant(pokemon: WildPokemon(typeNames: types, captureRate: rate), moves: [ItemTests.tackle])
    }

    static func engine(
        opponent: Combatant = CatchTests.wild(),
        bag: [String: Int],
        itemsPerBattle: Int? = 3,
        wild encounter: WildEncounter? = WildEncounter()
    ) -> BattleEngine {
        BattleEngine(
            state: BattleState(
                player: ItemTests.fighter(), opponent: opponent,
                playerBag: BattleBag(bag), rules: BattleRules(itemsPerBattle: itemsPerBattle), wild: encounter
            ),
            typeChart: EngineTests.chart
        )
    }

    static func ball(_ name: String) -> BattleAction<MoveSnapshot> {
        .item(BattleItem.named(name)!)
    }

    // MARK: Formula

    @Test("A rare species at full HP is hard to catch with a Poké Ball")
    func hardCatch() {
        let chance = CatchCalculator.catchChance(
            ball: .multiplier(1), thrower: ItemTests.fighter(), target: Self.wild(rate: 3), encounter: WildEncounter()
        )
        #expect(chance > 0 && chance < 0.05)
    }

    @Test("Low HP, sleep and a better ball all raise the odds")
    func betterOdds() {
        var target = Self.wild(rate: 45)
        let base = CatchCalculator.catchChance(ball: .multiplier(1), thrower: ItemTests.fighter(), target: target, encounter: WildEncounter())
        target.currentHP = 1
        let lowHP = CatchCalculator.catchChance(ball: .multiplier(1), thrower: ItemTests.fighter(), target: target, encounter: WildEncounter())
        target.status = .sleep
        let asleep = CatchCalculator.catchChance(ball: .multiplier(1), thrower: ItemTests.fighter(), target: target, encounter: WildEncounter())
        let ultra = CatchCalculator.catchChance(ball: .multiplier(2), thrower: ItemTests.fighter(), target: target, encounter: WildEncounter())
        #expect(base < lowHP)
        #expect(lowHP < asleep)
        #expect(asleep <= ultra)
    }

    @Test("Ball bonuses depend on the situation")
    func ballBonuses() {
        let thrower = ItemTests.fighter()
        var later = thrower
        later.turnsActive = 30
        let bug = Self.wild(types: ["bug"])
        let normal = Self.wild()
        #expect(CatchCalculator.multiplier(.quick, thrower: thrower, target: normal, encounter: WildEncounter()) == 5)
        #expect(CatchCalculator.multiplier(.quick, thrower: later, target: normal, encounter: WildEncounter()) == 1)
        #expect(CatchCalculator.multiplier(.timer, thrower: later, target: normal, encounter: WildEncounter()) == 4)
        #expect(CatchCalculator.multiplier(.net, thrower: thrower, target: bug, encounter: WildEncounter()) == 3.5)
        #expect(CatchCalculator.multiplier(.net, thrower: thrower, target: normal, encounter: WildEncounter()) == 1)
        #expect(CatchCalculator.multiplier(.dusk, thrower: thrower, target: normal, encounter: WildEncounter(isNight: true)) == 3)
        #expect(CatchCalculator.multiplier(.repeatCatch, thrower: thrower, target: normal, encounter: WildEncounter(caughtBefore: true)) == 3.5)
        #expect(CatchCalculator.multiplier(.always, thrower: thrower, target: normal, encounter: WildEncounter()) == .infinity)
    }

    // MARK: Engine

    @Test("A Master Ball catches and ends the battle as a win")
    func masterBall() throws {
        var engine = Self.engine(bag: ["master-ball": 1])
        let events = ItemTests.resolve(&engine, player: Self.ball("master-ball"))
        #expect(try ItemTests.types(events) == ["usedItem", "ballShook", "caught", "ended"])
        guard case .ended(let winner)? = events.last else { return }
        #expect(winner == .player)
        #expect(engine.state.playerBag.isEmpty)
        let afterwards = ItemTests.resolve(&engine, player: .move(ItemTests.tackle))
        #expect(afterwards.isEmpty, "The battle is over")
    }

    @Test("A ball that misses lets the opponent act")
    func brokeFree() throws {
        // Every roll comes out at the top of its range, so every shake
        // check fails.
        var engine = Self.engine(opponent: Self.wild(rate: 3), bag: ["poke-ball": 1])
        var generator = HighRollGenerator()
        let events = engine.resolveRound(player: Self.ball("poke-ball"), opponent: .move(ItemTests.tackle), using: &generator)
        let types = try ItemTests.types(events)
        #expect(types.contains("brokeFree"))
        #expect(types.contains("used"), "The opponent still moves")
        #expect(engine.state.playerBag.isEmpty, "The ball is used up")
    }

    @Test("Balls only work in a wild battle, and stay in the bag otherwise")
    func notWild() throws {
        var engine = Self.engine(bag: ["master-ball": 1], wild: nil)
        #expect(!engine.state.canUse(BattleItem.named("master-ball")!, by: .player))
        let events = ItemTests.resolve(&engine, player: Self.ball("master-ball"))
        #expect(try ItemTests.types(events).first == "failed")
        #expect(engine.state.playerBag.count(of: "master-ball") == 1)
    }

    @Test("A species without a capture rate can't be caught")
    func uncatchable() {
        let engine = Self.engine(opponent: Self.wild(rate: nil), bag: ["master-ball": 1])
        #expect(!engine.state.canCatch(by: .player))
    }

    @Test("Balls don't count toward the item limit")
    func ballsSkipLimit() throws {
        var engine = Self.engine(bag: ["master-ball": 1], itemsPerBattle: 0)
        #expect(engine.state.canUse(BattleItem.named("master-ball")!, by: .player))
        let events = ItemTests.resolve(&engine, player: Self.ball("master-ball"))
        #expect(try ItemTests.types(events).contains("caught"))
        #expect(engine.state.playerItemsUsed == 0)
    }

    @Test("The AI never throws a ball")
    func aiNoBalls() {
        var ai = ItemTests.fighter()
        ai.currentHP = 5
        #expect(ItemTests.aiPick(ai, against: Self.wild(), bag: ["poke-ball": 3], wild: WildEncounter()) == nil)
    }
}
