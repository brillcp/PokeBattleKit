import Foundation
import Testing
@testable import PokeBattleCore
@testable import PokeBattleAI
@testable import PokeBattleMultiplayer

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

    /// `ItemStrategy`'s pick for `ai`, as the player side of a battle
    /// against `opponent`.
    static func aiPick(
        _ ai: Combatant,
        against opponent: Combatant = ItemTests.fighter(),
        bag: [String: Int],
        itemsPerBattle: Int? = 3,
        wild: WildEncounter? = nil,
        followingThrough: Bool = true
    ) -> BattleItem? {
        // A low roll always follows through; a high one never does.
        var low = LowRollGenerator()
        var high = HighRollGenerator()
        return followingThrough
            ? aiPick(ai, against: opponent, bag: bag, itemsPerBattle: itemsPerBattle, wild: wild, using: &low)
            : aiPick(ai, against: opponent, bag: bag, itemsPerBattle: itemsPerBattle, wild: wild, using: &high)
    }

    static func aiPick(
        _ ai: Combatant,
        against opponent: Combatant,
        bag: [String: Int],
        itemsPerBattle: Int?,
        wild: WildEncounter?,
        using generator: inout some RandomNumberGenerator
    ) -> BattleItem? {
        ItemStrategy.pick(
            for: .player,
            in: BattleState(
                player: ai, opponent: opponent, playerBag: BattleBag(bag),
                rules: BattleRules(itemsPerBattle: itemsPerBattle), wild: wild
            ),
            typeChart: EngineTests.chart,
            using: &generator
        )
    }

    static func healed(_ events: [Event], side: Side) -> Int? {
        for case .healed(let s, let amount) in events where s == side { return amount }
        return nil
    }

    // MARK: Bag

    @Test("An item acts on the user's own Pokémon; a Poké Ball on the opponent", arguments: [
        ("hyper-potion", false), ("full-heal", false), ("x-attack", false), ("poke-ball", true), ("master-ball", true),
    ])
    func targetSide(_ name: String, isBall: Bool) throws {
        let item = try #require(BattleItem.named(name))
        #expect(item.isPokeBall == isBall)
        #expect(item.targetSide(whenUsedBy: .player) == (isBall ? .opponent : .player))
        #expect(item.targetSide(whenUsedBy: .opponent) == (isBall ? .player : .opponent))
    }

    @Test("A bag holds any number of a supported item, and no unsupported ones")
    func bagAdd() {
        var bag = BattleBag()
        for _ in 0..<12 { bag.add("potion") }
        #expect(bag.count(of: "potion") == 12)
        // Rare Candy has no battle effect, so it's not a bag item.
        let addedUnsupported = bag.add("rare-candy")
        #expect(!addedUnsupported)
        #expect(bag.totalCount == 12)
    }

    @Test("A bag built from counts keeps only supported items")
    func bagSanitizes() {
        let bag = BattleBag(["potion": 9, "rare-candy": 1, "toxic-orb": 1, "antidote": 2, "x-speed": 0])
        #expect(bag.count(of: "rare-candy") == 0)
        #expect(bag.count(of: "toxic-orb") == 0, "Bad held items aren't bag items")
        #expect(bag.count(of: "potion") == 9)
        #expect(bag.itemNames == ["antidote", "potion"])
    }

    @Test("Removing the last of an item empties its slot")
    func bagRemove() {
        var bag = BattleBag(["potion": 1])
        let removedFirst = bag.remove("potion")
        let removedSecond = bag.remove("potion")
        #expect(removedFirst)
        #expect(!removedSecond)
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

    @Test("An Oran Berry heals 10 real-game HP, a Sitrus Berry a quarter of max HP")
    func berries() {
        var c = Self.fighter(rules: .realGameHP)
        c.currentHP = 1
        #expect(Self.item("oran-berry").healAmount(for: c) == 10)
        #expect(Self.item("sitrus-berry").healAmount(for: c) == c.maxHP / 4)
        #expect(BattleItem.price(of: "oran-berry") == 80)
        #expect(BattleItem.price(of: "sitrus-berry") == 80)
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

    @Test("An item that would do nothing isn't used")
    func noEffect() throws {
        var engine = Self.engine(player: Self.fighter(), opponent: Self.fighter(), playerBag: BattleBag(["potion": 1]))
        #expect(!engine.state.canUse(Self.item("potion"), by: .player))
        let events = Self.resolve(&engine, player: .item(Self.item("potion")))
        #expect(try Self.types(events).first == "failed")
        #expect(engine.state.playerBag.count(of: "potion") == 1)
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

    @Test("The AI sometimes keeps attacking instead of using an item")
    func aiFollowThrough() {
        var ai = Self.fighter()
        ai.currentHP = ai.maxHP / 5
        #expect(Self.aiPick(ai, bag: ["hyper-potion": 1]) != nil)
        #expect(Self.aiPick(ai, bag: ["hyper-potion": 1], followingThrough: false) == nil)
    }

    @Test("Items past the per-battle limit fail and stay in the bag")
    func itemLimit() throws {
        var player = Self.fighter()
        player.currentHP = 1
        var engine = BattleEngine(
            state: BattleState(
                player: player, opponent: Self.fighter(),
                playerBag: BattleBag(["potion": 5]), rules: BattleRules(itemsPerBattle: 2)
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
        #expect(Self.aiPick(ai, bag: ["hyper-potion": 1], itemsPerBattle: 0) == nil)
    }

    @Test("The AI heals at low HP")
    func aiHeals() {
        var ai = Self.fighter()
        ai.currentHP = ai.maxHP / 5
        #expect(Self.aiPick(ai, bag: ["hyper-potion": 1, "x-attack": 1])?.name == "hyper-potion")
    }

    @Test("The AI wakes up with the narrowest cure")
    func aiCures() {
        var ai = Self.fighter()
        ai.status = .sleep
        ai.sleepTurns = 2
        #expect(Self.aiPick(ai, bag: ["full-heal": 1, "awakening": 1])?.name == "awakening")
    }

    @Test("The AI boosts its attacking stat early on")
    func aiSetsUp() {
        let pick = Self.aiPick(Self.fighter(speed: 200), against: Self.fighter(speed: 10), bag: ["x-attack": 1, "x-sp-atk": 1])
        #expect(pick?.name == "x-attack")
    }

    @Test("The AI attacks when it has nothing useful in its bag")
    func aiAttacks() {
        var recharging = Self.fighter()
        recharging.currentHP = 5
        recharging.mustRecharge = true
        #expect(Self.aiPick(Self.fighter(), bag: [:]) == nil)
        #expect(Self.aiPick(recharging, bag: ["potion": 1]) == nil)
        var healthy = Self.fighter()
        healthy.turnsActive = 3
        #expect(Self.aiPick(healthy, bag: ["potion": 1]) == nil)
    }
}

/// Pins down `BattleState.apply(_:)`: a copy that follows the engine's
/// events ends up where the engine did.
@Suite("Event playback")
struct EventPlaybackTests {
    @Test("Applying a round's events reproduces the engine's HP, bags and item counts")
    func followsEngine() {
        var player = ItemTests.fighter(name: "Player", speed: 200)
        player.currentHP = player.maxHP / 3
        player.status = .burn
        var engine = ItemTests.engine(
            player: player, opponent: ItemTests.fighter(name: "Opponent"),
            playerBag: BattleBag(["full-restore": 1, "potion": 2])
        )
        var copy = engine.state
        for event in ItemTests.resolve(&engine, player: .item(ItemTests.item("full-restore"))) {
            copy.apply(event)
        }
        #expect(copy.player.currentHP == engine.state.player.currentHP)
        #expect(copy.opponent.currentHP == engine.state.opponent.currentHP)
        #expect(copy.player.status == engine.state.player.status)
        #expect(copy.playerBag == engine.state.playerBag)
        #expect(copy.playerItemsUsed == engine.state.playerItemsUsed)
    }

    @Test("A thrown ball comes out of the bag but doesn't count as an item use")
    func ballPlayback() {
        var state = BattleState(player: ItemTests.fighter(), opponent: ItemTests.fighter(), playerBag: BattleBag(["poke-ball": 2]))
        state.apply(.usedItem(.player, itemName: "poke-ball"))
        #expect(state.playerBag.count(of: "poke-ball") == 1)
        #expect(state.playerItemsUsed == 0)
    }
}

// MARK: - Prices

@Suite("Item prices")
struct ItemPriceTests {
    @Test("Every supported item has a price, except the ones no shop sells")
    func everyItemPriced() {
        let unsold: Set<String> = ["master-ball", "cherish-ball", "friend-ball"]
        for item in BattleItem.all {
            if unsold.contains(item.name) {
                #expect(item.price == nil, "\(item.name)")
            } else {
                #expect((item.price ?? 0) > 0, "\(item.name)")
            }
        }
    }

    @Test("Prices are PokeAPI's")
    func pokeAPIPrices() {
        #expect(BattleItem.price(of: "potion") == 200)
        #expect(BattleItem.price(of: "hyper-potion") == 1500)
        #expect(BattleItem.price(of: "great-ball") == 600)
        #expect(BattleItem.price(of: "bicycle") == nil, "Not a battle item")
    }
}

// MARK: - Outside battle

@Suite("Items outside battle")
struct OutsideBattleItemTests {
    @Test("A Potion heals a hurt Pokémon, scaled like in battle, and does nothing at full HP")
    func potion() throws {
        let potion = ItemTests.item("potion")
        var pokemon = ItemTests.fighter()
        #expect(!potion.useOutsideBattle(on: &pokemon), "Already at full HP")

        pokemon.currentHP = pokemon.maxHP / 2
        let expected = pokemon.currentHP + potion.healAmount(for: pokemon)
        #expect(potion.useOutsideBattle(on: &pokemon))
        #expect(pokemon.currentHP == expected)
    }

    @Test("A cure clears only its own status")
    func cure() {
        var pokemon = ItemTests.fighter()
        pokemon.status = .burn
        #expect(!ItemTests.item("antidote").useOutsideBattle(on: &pokemon))
        #expect(ItemTests.item("burn-heal").useOutsideBattle(on: &pokemon))
        #expect(pokemon.status == .none)
    }

    @Test("Healing and cures don't work on a fainted Pokémon; a Revive brings it back at half HP, a Max Revive at full")
    func revive() {
        var pokemon = ItemTests.fighter()
        pokemon.currentHP = 0
        pokemon.status = .poison
        #expect(!ItemTests.item("max-potion").canUseOutsideBattle(on: pokemon))
        #expect(!ItemTests.item("full-heal").canUseOutsideBattle(on: pokemon))

        var revived = pokemon
        #expect(ItemTests.item("revive").useOutsideBattle(on: &revived))
        #expect(revived.currentHP == revived.maxHP / 2)
        #expect(revived.status == .none)

        #expect(ItemTests.item("max-revive").useOutsideBattle(on: &pokemon))
        #expect(pokemon.currentHP == pokemon.maxHP)
        #expect(!ItemTests.item("revive").canUseOutsideBattle(on: pokemon), "Not fainted any more")
    }

    @Test("Stat boosts and Poké Balls only work in battle")
    func battleOnly() {
        let pokemon = ItemTests.fighter()
        #expect(!ItemTests.item("x-attack").canUseOutsideBattle(on: pokemon))
        #expect(!ItemTests.item("poke-ball").canUseOutsideBattle(on: pokemon))
    }

    @Test("A revive can't be used in battle")
    func noReviveInBattle() {
        let state = BattleState(
            player: ItemTests.fighter(),
            opponent: ItemTests.fighter(name: "Opponent"),
            playerBag: BattleBag(["revive": 1])
        )
        #expect(!state.canUse(ItemTests.item("revive"), by: .player))
    }
}

/// Always returns zero, so `Double.random(in: 0..<1)` is 0.
struct LowRollGenerator: RandomNumberGenerator {
    mutating func next() -> UInt64 { 0 }
}
