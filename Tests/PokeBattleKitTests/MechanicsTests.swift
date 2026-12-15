import Foundation
import Testing
@testable import PokeBattleCore
@testable import PokeBattleAI
@testable import PokeBattleMultiplayer

/// Pins down the games' mechanics behind the newer items: accuracy and
/// evasion stages, stat stages at their limits, Dire Hit, Guard Spec's Mist,
/// and PP.
@Suite("Battle mechanics")
struct MechanicsTests {
    static func move(
        _ name: String,
        power: Int? = nil,
        accuracy: Int? = 100,
        damageClass: String = "status",
        stats: [String] = [],
        deltas: [Int] = [],
        target: StatChangeTarget? = nil,
        effectChance: Int? = nil,
        pp: Int? = 10
    ) -> MoveSnapshot {
        MoveSnapshot(
            name: name, displayName: name.capitalized, power: power, accuracy: accuracy, priority: 0,
            damageClass: damageClass, typeName: "normal", ailment: "none", ailmentChance: 0, drain: 0, healing: 0,
            effectChance: effectChance, statChangeNames: stats, statChangeDeltas: deltas,
            isRechargeMove: false, hasSelfDebuff: false, statChangeTarget: target, pp: pp
        )
    }

    static let tackle = move("tackle", power: 40, damageClass: "physical", pp: 35)
    static let splash = move("splash", accuracy: nil, pp: 40)
    static let growl = move("growl", stats: ["attack"], deltas: [-1], target: .opponent)
    static let swordsDance = move("swords-dance", accuracy: nil, stats: ["attack"], deltas: [2], target: .user)
    static let sandAttack = move("sand-attack", stats: ["accuracy"], deltas: [-1], target: .opponent)
    static let doubleTeam = move("double-team", accuracy: nil, stats: ["evasion"], deltas: [1], target: .user)

    static func fighter(_ name: String = "Fighter", moves: [MoveSnapshot] = [tackle], speed: Int = 80) -> Combatant {
        Combatant(pokemon: EngineTests.pokemon(name: name, speed: speed), moves: moves)
    }

    static func engine(player: Combatant, opponent: Combatant, playerBag: BattleBag = .empty) -> BattleEngine {
        BattleEngine(state: BattleState(player: player, opponent: opponent, playerBag: playerBag), typeChart: EngineTests.chart)
    }

    static func round(
        _ engine: inout BattleEngine,
        player: BattleAction<MoveSnapshot>,
        opponent: BattleAction<MoveSnapshot> = .move(splash),
        seed: UInt64 = 7
    ) -> [Event] {
        var generator = SeededGenerator(state: seed)
        return engine.resolveRound(player: player, opponent: opponent, using: &generator)
    }

    static func item(_ name: String) -> BattleItem { BattleItem.named(name)! }

    // MARK: - Accuracy and evasion

    @Test("Accuracy and evasion stages change the hit chance as in the games")
    func hitChance() {
        let attacker = Self.fighter("Attacker")
        let defender = Self.fighter("Defender")
        let move = Self.move("rock-slide", power: 75, accuracy: 90, damageClass: "physical")
        #expect(BattleEngine.hitChance(of: move, attacker: attacker, defender: defender) == 0.9)

        var blinded = attacker
        blinded.applyStage("accuracy", delta: -1)
        #expect(abs(BattleEngine.hitChance(of: move, attacker: blinded, defender: defender) - 0.675) < 1e-9, "3/4 of 90%")

        var evasive = defender
        evasive.applyStage("evasion", delta: 2)
        #expect(abs(BattleEngine.hitChance(of: move, attacker: attacker, defender: evasive) - 0.54) < 1e-9, "3/5 of 90%")

        var sharp = attacker
        sharp.applyStage("accuracy", delta: 2)
        #expect(BattleEngine.hitChance(of: move, attacker: sharp, defender: defender) == 1, "Capped at 100%")
        #expect(BattleEngine.hitChance(of: Self.swordsDance, attacker: blinded, defender: evasive) == 1, "Never misses")
    }

    @Test("Sand Attack lowers accuracy, Double Team raises evasion")
    func accuracyMoves() {
        var engine = Self.engine(
            player: Self.fighter("Player", moves: [Self.sandAttack], speed: 100),
            opponent: Self.fighter("Opponent", moves: [Self.doubleTeam])
        )
        let events = Self.round(&engine, player: .move(Self.sandAttack), opponent: .move(Self.doubleTeam))
        #expect(engine.state.opponent.stage(for: "accuracy") == -1)
        #expect(engine.state.opponent.stage(for: "evasion") == 1)
        #expect(events.contains { if case .statChanged(.opponent, "accuracy", -1) = $0 { true } else { false } })
    }

    @Test("X Accuracy raises accuracy by two stages")
    func xAccuracy() {
        var engine = Self.engine(player: Self.fighter(), opponent: Self.fighter("Opponent"), playerBag: BattleBag(["x-accuracy": 1]))
        let events = Self.round(&engine, player: .item(Self.item("x-accuracy")))
        #expect(engine.state.player.stage(for: "accuracy") == 2)
        #expect(events.contains { if case .statChanged(.player, "accuracy", 2) = $0 { true } else { false } })
    }

    // MARK: - Limits

    @Test("A stat at +6 won't go any higher, and the log says so")
    func statAtLimit() {
        var player = Self.fighter(moves: [Self.swordsDance])
        player.applyStage("attack", delta: 6)
        var engine = Self.engine(player: player, opponent: Self.fighter("Opponent"))
        let events = Self.round(&engine, player: .move(Self.swordsDance))
        #expect(events.contains { if case .statAtLimit(.player, "attack", true) = $0 { true } else { false } })
        #expect(!events.contains { if case .statChanged = $0 { true } else { false } })
    }

    @Test("Near the limit, the log reports the change that was made")
    func partialChange() {
        var player = Self.fighter(moves: [Self.swordsDance])
        player.applyStage("attack", delta: 5)
        var engine = Self.engine(player: player, opponent: Self.fighter("Opponent"))
        let events = Self.round(&engine, player: .move(Self.swordsDance))
        #expect(engine.state.player.stage(for: "attack") == 6)
        #expect(events.contains { if case .statChanged(.player, "attack", 1) = $0 { true } else { false } })
    }

    // MARK: - Dire Hit

    @Test("Dire Hit raises the crit stage by two, once")
    func direHit() {
        var engine = Self.engine(player: Self.fighter(), opponent: Self.fighter("Opponent"), playerBag: BattleBag(["dire-hit": 2]))
        let events = Self.round(&engine, player: .item(Self.item("dire-hit")))
        #expect(events.contains { if case .gettingPumped(.player) = $0 { true } else { false } })
        #expect(engine.state.player.critStage == 2)
        #expect(!engine.state.canUse(Self.item("dire-hit"), by: .player), "Doesn't stack")
    }

    // MARK: - Mist

    @Test("Guard Spec's Mist blocks the opponent's stat drops for five turns")
    func mist() {
        var engine = Self.engine(
            player: Self.fighter("Player", moves: [Self.splash], speed: 100),
            opponent: Self.fighter("Opponent", moves: [Self.growl]),
            playerBag: BattleBag(["guard-spec": 1])
        )
        var events = Self.round(&engine, player: .item(Self.item("guard-spec")), opponent: .move(Self.growl))
        #expect(events.contains { if case .mistStarted(.player) = $0 { true } else { false } })
        #expect(events.contains { if case .protectedByMist(.player) = $0 { true } else { false } })
        #expect(engine.state.player.stage(for: "attack") == 0)

        var ended = false
        for turn in 2...5 {
            events = Self.round(&engine, player: .move(Self.splash), opponent: .move(Self.splash), seed: UInt64(turn))
            ended = ended || events.contains { if case .mistEnded(.player) = $0 { true } else { false } }
        }
        #expect(ended, "Gone after its fifth turn")
        #expect(engine.state.player.mistTurns == 0)

        events = Self.round(&engine, player: .move(Self.splash), opponent: .move(Self.growl))
        #expect(engine.state.player.stage(for: "attack") == -1)
    }

    // MARK: - PP

    @Test("A move spends one PP, even when it misses")
    func ppSpent() {
        let wild = Self.move("wild-swing", power: 40, accuracy: 1, damageClass: "physical", pp: 5)
        var engine = Self.engine(player: Self.fighter(moves: [wild]), opponent: Self.fighter("Opponent", moves: [Self.splash]))
        let events = Self.round(&engine, player: .move(wild))
        #expect(engine.state.player.ppLeft(for: wild) == 4)
        #expect(events.contains { if case .ppSpent(.player, "wild-swing") = $0 { true } else { false } })
        #expect(!events.filter(\.isResult).isEmpty)
    }

    @Test("A Pokémon that can't act doesn't spend PP")
    func noPPWhenAsleep() {
        var player = Self.fighter(moves: [Self.tackle])
        player.status = .sleep
        player.sleepTurns = 2
        var engine = Self.engine(player: player, opponent: Self.fighter("Opponent", moves: [Self.splash]))
        _ = Self.round(&engine, player: .move(Self.tackle))
        #expect(engine.state.player.ppLeft(for: Self.tackle) == 35)
    }

    @Test("Out of PP: only Struggle is left")
    func outOfPP() {
        var player = Self.fighter(moves: [Self.tackle, Self.growl])
        player.ppLeft["tackle"] = 0
        #expect(!player.hasPP(for: Self.tackle))
        #expect(!player.isOutOfPP)
        player.ppLeft["growl"] = 0
        #expect(player.isOutOfPP)
        #expect(!MoveScoring.isUsable(Self.tackle, attacker: player, defender: Self.fighter("Opponent"), typeChart: EngineTests.chart))
    }

    @Test("A move out of PP becomes Struggle, which costs a quarter of max HP")
    func struggle() {
        var player = Self.fighter(moves: [Self.tackle])
        player.ppLeft["tackle"] = 0
        let maxHP = player.baseMaxHP
        var engine = Self.engine(player: player, opponent: Self.fighter("Opponent", moves: [Self.splash]))
        let events = Self.round(&engine, player: .move(Self.tackle))
        #expect(events.contains { if case .used(.player, "Struggle") = $0 { true } else { false } })
        #expect(events.contains { if case .recoil(.player, let amount) = $0 { amount == maxHP / 4 } else { false } })
        #expect(!events.contains { if case .ppSpent(.player, _) = $0 { true } else { false } })
    }

    @Test("Ether restores ten PP to the move picked, Max Elixir all PP to every move")
    func ppItems() {
        var player = Self.fighter(moves: [Self.tackle, Self.growl])
        player.ppLeft["tackle"] = 20
        player.ppLeft["growl"] = 0
        var engine = Self.engine(player: player, opponent: Self.fighter("Opponent", moves: [Self.splash]), playerBag: BattleBag(["ether": 1, "max-elixir": 1]))

        #expect(engine.state.canUse(Self.item("ether"), by: .player), "Some move is missing PP")
        var events = Self.round(&engine, player: .item(Self.item("ether"), moveName: "growl"))
        #expect(engine.state.player.ppLeft["growl"] == 10)
        #expect(engine.state.player.ppLeft["tackle"] == 20, "Only the move picked")
        #expect(events.contains { if case .ppRestored(.player, "growl", 10) = $0 { true } else { false } })

        events = Self.round(&engine, player: .item(Self.item("max-elixir")))
        #expect(engine.state.player.ppLeft["growl"] == 10)
        #expect(engine.state.player.ppLeft["tackle"] == 35)
    }

    @Test("An Ether without a move picked isn't used")
    func etherNeedsMove() {
        var player = Self.fighter(moves: [Self.tackle])
        player.ppLeft["tackle"] = 1
        var engine = Self.engine(player: player, opponent: Self.fighter("Opponent", moves: [Self.splash]), playerBag: BattleBag(["ether": 1]))
        let events = Self.round(&engine, player: .item(Self.item("ether")))
        #expect(events.first.map { if case .failed(.player) = $0 { true } else { false } } == true)
        #expect(engine.state.playerBag.count(of: "ether") == 1)
    }

    @Test("PP used is kept between battles and comes back with the condition")
    func ppCondition() {
        var pokemon = Self.fighter(moves: [Self.tackle, Self.growl])
        pokemon.ppLeft["tackle"] = 30
        let condition = PokemonCondition(of: pokemon)
        #expect(condition.ppUsed == ["tackle": 5])
        #expect(condition.needsHealing)

        let next = condition.applied(to: Self.fighter(moves: [Self.tackle, Self.growl]))
        #expect(next.ppLeft["tackle"] == 30)
        #expect(next.ppLeft["growl"] == 10)

        let later = PokemonCondition(of: Self.fighter(moves: [Self.growl]), after: condition)
        #expect(later.ppUsed == ["tackle": 5], "Kept for a move it doesn't carry now")
    }

    @Test("PP items work outside battle")
    func ppOutsideBattle() {
        var pokemon = Self.fighter(moves: [Self.tackle])
        pokemon.ppLeft["tackle"] = 3
        #expect(!Self.item("ether").useOutsideBattle(on: &pokemon), "Needs a move")
        #expect(Self.item("ether").useOutsideBattle(on: &pokemon, moveName: "tackle"))
        #expect(pokemon.ppLeft["tackle"] == 13)
        #expect(Self.item("max-ether").useOutsideBattle(on: &pokemon, moveName: "tackle"))
        #expect(pokemon.ppLeft["tackle"] == 35)
        #expect(!Self.item("elixir").canUseOutsideBattle(on: pokemon), "Nothing to restore")
    }

    @Test("A follower's state keeps PP, Mist and Dire Hit in step")
    func follower() {
        var state = BattleState(player: Self.fighter(moves: [Self.tackle]), opponent: Self.fighter("Opponent"))
        state.apply(.ppSpent(.player, moveName: "tackle"))
        #expect(state.player.ppLeft["tackle"] == 34)
        state.apply(.ppRestored(.player, moveName: "tackle", amount: 1))
        #expect(state.player.ppLeft["tackle"] == 35)
        state.apply(.mistStarted(.player))
        #expect(state.player.mistTurns == BattleItem.mistTurns)
        state.apply(.mistEnded(.player))
        #expect(state.player.mistTurns == 0)
        state.apply(.gettingPumped(.player))
        #expect(state.player.critStage == 2)
    }

    @Test("An item used on a move crosses the wire with its move")
    func wire() throws {
        let message = TurnMessage.itemCommitted(itemName: "ether", turnNumber: 3, moveName: "growl")
        let data = try JSONEncoder().encode(message)
        let decoded = try JSONDecoder().decode(TurnMessage.self, from: data)
        guard case .itemCommitted("ether", 3, "growl") = decoded else {
            Issue.record("Decoded \(decoded)")
            return
        }
    }
}
