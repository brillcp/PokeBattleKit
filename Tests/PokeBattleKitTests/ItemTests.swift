import Foundation
import Testing
@testable import PokeBattleKit

/// Pins down bag items: the bag's limits, item effects in the engine, turn
/// order, and the AI's item choices.
@Suite("Battle items")
struct ItemTests {
    static let tackle = EngineTests.move()

    static func item(_ name: String) -> BattleItem { BattleItem.named(name)! }

    static func fighter(name: String = "Fighter", speed: Int = 80, rules: BattleRules = .standard) -> Combatant {
        Combatant(pokemon: EngineTests.pokemon(name: name, speed: speed), moves: [tackle], rules: rules)
    }

    static func engine(
        player: Combatant,
        opponent: Combatant,
        playerBag: BattleBag = .empty,
        opponentBag: BattleBag = .empty
    ) -> BattleEngine {
        BattleEngine(
            state: BattleState(player: player, opponent: opponent, playerBag: playerBag, opponentBag: opponentBag),
            typeChart: EngineTests.chart
        )
    }

    static func resolve(
        _ engine: inout BattleEngine,
        player: BattleAction<MoveSnapshot>,
        opponent: BattleAction<MoveSnapshot> = .move(ItemTests.tackle)
    ) -> [Event] {
        var generator = SeededGenerator(state: 7)
        return engine.resolveRound(player: player, opponent: opponent, using: &generator)
    }

    /// The `type` of each event, from its JSON form.
    static func types(_ events: [Event]) throws -> [String] {
        try events.map { event in
            let data = try JSONEncoder().encode(event)
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try #require(object["type"] as? String)
        }
    }

    static func healed(_ events: [Event], side: Side) -> Int? {
        for case .healed(let s, let amount) in events where s == side { return amount }
        return nil
    }

    // MARK: Bag

    @Test("A bag holds any number of a supported item, and no unsupported ones")
    func bagAdd() {
        var bag = BattleBag()
        for _ in 0..<12 { bag.add("potion") }
        #expect(bag.count(of: "potion") == 12)
        #expect(!bag.add("master-ball"))
        #expect(bag.totalCount == 12)
    }

    @Test("A bag built from counts keeps only supported items")
    func bagSanitizes() {
        let bag = BattleBag(["potion": 9, "master-ball": 1, "toxic-orb": 1, "antidote": 2, "x-speed": 0])
        #expect(bag.count(of: "master-ball") == 0)
        #expect(bag.count(of: "toxic-orb") == 0, "Bad held items aren't bag items")
        #expect(bag.count(of: "potion") == 9)
        #expect(bag.itemNames == ["antidote", "potion"])
    }

    @Test("Removing the last of an item empties its slot")
    func bagRemove() {
        var bag = BattleBag(["potion": 1])
        #expect(bag.remove("potion"))
        #expect(!bag.remove("potion"))
        #expect(bag.isEmpty)
    }

    // MARK: Effects

    @Test("Fixed heals are real-game HP at real-game HP bars")
    func realGameHeal() {
        var c = Self.fighter(rules: .realGameHP)
        c.currentHP = 1
        #expect(Self.item("potion").healAmount(for: c) == 20)
    }

    @Test("Fixed heals scale with the battle's longer HP bar")
    func scaledHeal() {
        var c = Self.fighter()
        c.currentHP = 1
        let expected = Int((20 * Double(c.maxHP) / Double(c.baseMaxHP)).rounded())
        #expect(expected > 20)
        #expect(Self.item("potion").healAmount(for: c) == expected)
    }

    @Test("A heal never goes past max HP")
    func healCapped() {
        var c = Self.fighter()
        c.currentHP = c.maxHP - 3
        #expect(Self.item("hyper-potion").healAmount(for: c) == 3)
        #expect(Self.item("max-potion").healAmount(for: c) == 3)
    }

    @Test("An item is used before a priority move, and comes out of the bag")
    func itemGoesFirst() throws {
        var player = Self.fighter(name: "Slow", speed: 10)
        player.currentHP = 10
        let quick = EngineTests.move(name: "quick-attack", priority: 1)
        var engine = Self.engine(player: player, opponent: Self.fighter(name: "Fast", speed: 200), playerBag: BattleBag(["potion": 2]))
        let events = Self.resolve(&engine, player: .item(Self.item("potion")), opponent: .move(quick))
        #expect(try Self.types(events).prefix(2) == ["usedItem", "healed"])
        #expect(engine.state.playerBag.count(of: "potion") == 1)
    }

    @Test("When both sides use an item, the faster one goes first")
    func bothItems() {
        var engine = Self.engine(
            player: Self.fighter(name: "Slow", speed: 10),
            opponent: Self.fighter(name: "Fast", speed: 200),
            playerBag: BattleBag(["x-attack": 1]),
            opponentBag: BattleBag(["x-attack": 1])
        )
        let events = Self.resolve(&engine, player: .item(Self.item("x-attack")), opponent: .item(Self.item("x-attack")))
        guard case .usedItem(.opponent, _)? = events.first else {
            Issue.record("The faster side should use its item first")
            return
        }
    }

    @Test("An item that isn't in the bag fails without being used")
    func notInBag() throws {
        var engine = Self.engine(player: Self.fighter(), opponent: Self.fighter())
        let events = Self.resolve(&engine, player: .item(Self.item("potion")))
        #expect(try Self.types(events).first == "failed")
        #expect(Self.healed(events, side: .player) == nil)
    }

    @Test("An item with no effect is still used up")
    func noEffect() throws {
        var engine = Self.engine(player: Self.fighter(), opponent: Self.fighter(), playerBag: BattleBag(["potion": 1]))
        let events = Self.resolve(&engine, player: .item(Self.item("potion")))
        #expect(try Self.types(events).prefix(2) == ["usedItem", "failed"])
        #expect(engine.state.playerBag.isEmpty)
    }

    @Test("Full Restore heals and cures")
    func fullRestore() throws {
        var player = Self.fighter()
        player.currentHP = 5
        player.status = .burn
        var engine = Self.engine(player: player, opponent: Self.fighter(), playerBag: BattleBag(["full-restore": 1]))
        let events = Self.resolve(&engine, player: .item(Self.item("full-restore")))
        #expect(try Self.types(events).prefix(3) == ["usedItem", "healed", "statusCured"])
        #expect(Self.healed(events, side: .player) == player.maxHP - 5)
        #expect(engine.state.player.status == .none)
    }

    @Test("Antidote cures Toxic and stops the end-of-round tick")
    func antidote() throws {
        var player = Self.fighter()
        player.status = .poison
        player.toxicCounter = 3
        var engine = Self.engine(player: player, opponent: Self.fighter(), playerBag: BattleBag(["antidote": 1]))
        let events = Self.resolve(&engine, player: .item(Self.item("antidote")))
        #expect(try !Self.types(events).contains("statusTick"))
        #expect(engine.state.player.toxicCounter == 0)
        #expect(engine.state.player.status == .none)
    }

    @Test("A sleeping Pokémon's trainer can still use Awakening")
    func awakening() throws {
        var player = Self.fighter()
        player.status = .sleep
        player.sleepTurns = 3
        var engine = Self.engine(player: player, opponent: Self.fighter(), playerBag: BattleBag(["awakening": 1]))
        let events = Self.resolve(&engine, player: .item(Self.item("awakening")))
        #expect(try Self.types(events).prefix(2) == ["usedItem", "statusCured"])
        #expect(engine.state.player.sleepTurns == 0)
    }

    @Test("A cure for a different status does nothing")
    func wrongCure() throws {
        var player = Self.fighter()
        player.status = .paralysis
        var engine = Self.engine(player: player, opponent: Self.fighter(), playerBag: BattleBag(["burn-heal": 1]))
        let events = Self.resolve(&engine, player: .item(Self.item("burn-heal")))
        #expect(try Self.types(events).prefix(2) == ["usedItem", "failed"])
        #expect(engine.state.player.status == .paralysis)
    }

    @Test("X Attack raises Attack by 2, and stops at +6")
    func xAttack() {
        var player = Self.fighter()
        player.statStages["attack"] = 5
        var engine = Self.engine(player: player, opponent: Self.fighter(), playerBag: BattleBag(["x-attack": 2]))
        _ = Self.resolve(&engine, player: .item(Self.item("x-attack")))
        #expect(engine.state.player.stage(for: "attack") == 6)
        #expect(!Self.item("x-attack").hasEffect(on: engine.state.player))
    }

    @Test("A recharge turn can't be spent on an item")
    func rechargeBlocksItem() throws {
        var player = Self.fighter()
        player.currentHP = 10
        player.mustRecharge = true
        var engine = Self.engine(player: player, opponent: Self.fighter(), playerBag: BattleBag(["potion": 1]))
        let events = Self.resolve(&engine, player: .item(Self.item("potion")))
        #expect(try Self.types(events).contains("recharging"))
        #expect(try !Self.types(events).contains("usedItem"))
        #expect(engine.state.playerBag.count(of: "potion") == 1, "The item stays in the bag")
        #expect(!engine.state.player.mustRecharge)
    }

    // MARK: AI

    @Test("Only a hard AI carries items")
    func aiBag() {
        #expect(ItemStrategy.bag(for: .easy).isEmpty)
        #expect(ItemStrategy.bag(for: .fair).isEmpty)
        #expect(ItemStrategy.bag(for: .hard).itemNames == ["full-restore", "hyper-potion"])
    }

    @Test("Items past the per-battle limit fail and stay in the bag")
    func itemLimit() throws {
        var player = Self.fighter()
        player.currentHP = 1
        var engine = BattleEngine(
            state: BattleState(
                player: player, opponent: Self.fighter(),
                playerBag: BattleBag(["potion": 5]), itemUseLimit: 2
            ),
            typeChart: EngineTests.chart
        )
        for _ in 0..<2 {
            let events = Self.resolve(&engine, player: .item(Self.item("potion")))
            #expect(try Self.types(events).first == "usedItem")
        }
        #expect(engine.state.itemUsesLeft(for: .player) == 0)
        #expect(!engine.state.canUseItems(.player))
        let events = Self.resolve(&engine, player: .item(Self.item("potion")))
        #expect(try Self.types(events).first == "failed")
        #expect(engine.state.playerBag.count(of: "potion") == 3)
    }

    @Test("The AI uses no item once it's at the limit")
    func aiRespectsLimit() {
        var ai = Self.fighter()
        ai.currentHP = ai.maxHP / 5
        let pick = ItemStrategy.pick(
            attacker: ai, defender: Self.fighter(), bag: BattleBag(["hyper-potion": 1]), itemUsesLeft: 0,
            typeChart: EngineTests.chart, difficulty: .hard
        )
        #expect(pick == nil)
    }

    @Test("The AI heals at low HP")
    func aiHeals() {
        var ai = Self.fighter()
        ai.currentHP = ai.maxHP / 5
        let pick = ItemStrategy.pick(
            attacker: ai, defender: Self.fighter(), bag: BattleBag(["hyper-potion": 1, "x-attack": 1]),
            typeChart: EngineTests.chart, difficulty: .hard
        )
        #expect(pick?.name == "hyper-potion")
    }

    @Test("The AI wakes up with the narrowest cure")
    func aiCures() {
        var ai = Self.fighter()
        ai.status = .sleep
        ai.sleepTurns = 2
        let pick = ItemStrategy.pick(
            attacker: ai, defender: Self.fighter(), bag: BattleBag(["full-heal": 1, "awakening": 1]),
            typeChart: EngineTests.chart, difficulty: .hard
        )
        #expect(pick?.name == "awakening")
    }

    @Test("The AI boosts its attacking stat early on")
    func aiSetsUp() {
        let pick = ItemStrategy.pick(
            attacker: Self.fighter(speed: 200), defender: Self.fighter(speed: 10),
            bag: BattleBag(["x-attack": 1, "x-sp-atk": 1]),
            typeChart: EngineTests.chart, difficulty: .hard
        )
        #expect(pick?.name == "x-attack")
    }

    @Test("The AI attacks when it has nothing useful in its bag")
    func aiAttacks() {
        var recharging = Self.fighter()
        recharging.currentHP = 5
        recharging.mustRecharge = true
        let potions = BattleBag(["potion": 1])
        #expect(ItemStrategy.pick(attacker: Self.fighter(), defender: Self.fighter(), bag: .empty, typeChart: EngineTests.chart, difficulty: .hard) == nil)
        #expect(ItemStrategy.pick(attacker: recharging, defender: Self.fighter(), bag: potions, typeChart: EngineTests.chart, difficulty: .hard) == nil)
        var healthy = Self.fighter()
        healthy.turnsActive = 3
        #expect(ItemStrategy.pick(attacker: healthy, defender: Self.fighter(), bag: potions, typeChart: EngineTests.chart, difficulty: .hard) == nil)
    }
}
