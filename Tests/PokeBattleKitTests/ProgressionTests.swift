import Foundation
import Testing
@testable import PokeBattleCore

@Suite("Growth rates")
struct GrowthRateTests {
    @Test("Total experience matches PokeAPI's tables", arguments: [
        (GrowthRate.mediumSlow, [1: 0, 2: 9, 5: 135, 16: 2535, 32: 27021, 100: 1_059_860]),
        (.erratic, [2: 15, 15: 5737, 49: 120_001, 50: 125_000, 67: 249_633, 68: 257_834, 80: 378_880, 97: 571_333, 98: 583_539, 100: 600_000]),
        (.fluctuating, [2: 4, 14: 1591, 15: 1957, 35: 42017, 36: 46656, 50: 142_500, 99: 1_571_884, 100: 1_640_000]),
        (.fast, [100: 800_000]),
        (.medium, [100: 1_000_000]),
        (.slow, [100: 1_250_000]),
    ])
    func totals(_ rate: GrowthRate, expected: [Int: Int]) {
        for (level, total) in expected {
            #expect(rate.experience(forLevel: level) == total, "\(rate) level \(level)")
        }
    }

    @Test("Every curve starts at 0 and only rises", arguments: GrowthRate.allCases)
    func rises(_ rate: GrowthRate) {
        #expect(rate.experience(forLevel: 1) == 0)
        for level in 2...GrowthRate.maxLevel {
            #expect(rate.experience(forLevel: level) > rate.experience(forLevel: level - 1), "\(rate) level \(level)")
        }
    }

    @Test("The level for a total is the level that total starts", arguments: GrowthRate.allCases)
    func levelForExperience(_ rate: GrowthRate) {
        for level in 1...GrowthRate.maxLevel {
            let start = rate.experience(forLevel: level)
            #expect(rate.level(forExperience: start) == level)
            if level > 1 {
                #expect(rate.level(forExperience: start - 1) == level - 1)
            }
        }
        #expect(rate.level(forExperience: .max) == GrowthRate.maxLevel)
    }

    @Test("Decodes PokeAPI's names")
    func names() throws {
        let decoded = try JSONDecoder().decode([GrowthRate].self, from: Data(#"["medium-slow","slow-then-very-fast","fast-then-very-slow","medium"]"#.utf8))
        #expect(decoded == [.mediumSlow, .erratic, .fluctuating, .medium])
    }
}

@Suite("Experience")
struct ExperienceTests {
    @Test("Beating an equal level gives the base share plus one")
    func equalLevel() {
        // A level 5 Pidgey (base experience 50) beaten at level 5.
        #expect(Experience.gained(baseExperience: 50, level: 5, winnerLevel: 5) == 51)
    }

    @Test("The multiplier scales the whole award")
    func multiplier() {
        #expect(Experience.gained(baseExperience: 50, level: 5, winnerLevel: 5, multiplier: 3) == 153)
    }

    @Test("Higher levels give more, far lower ones almost nothing")
    func levelGap() {
        let even = Experience.gained(baseExperience: 50, level: 20, winnerLevel: 20)
        let up = Experience.gained(baseExperience: 50, level: 20, winnerLevel: 10)
        let down = Experience.gained(baseExperience: 50, level: 3, winnerLevel: 60)
        #expect(up > even)
        #expect(down <= 3)
    }
}

@Suite("Level progress")
struct LevelProgressTests {
    @Test("Starts at the experience its level takes")
    func start() {
        let progress = LevelProgress(level: 5, rate: .mediumSlow)
        #expect(progress.experience == 135)
        #expect(progress.progressToNextLevel == 0)
        #expect(progress.experienceToNextLevel == GrowthRate.mediumSlow.experience(forLevel: 6) - 135)
    }

    @Test("Gaining experience reports the levels gained")
    func levelUp() throws {
        var progress = LevelProgress(level: 5, rate: .mediumSlow)
        let small = progress.gain(10)
        #expect(small == nil)
        let big = progress.gain(2400)
        let levelUp = try #require(big)
        #expect(levelUp.from == 5)
        #expect(levelUp.to == 16)
        #expect(progress.level == 16)
        #expect(progress.experience == 2545)
        #expect(progress.progressToNextLevel > 0 && progress.progressToNextLevel < 1)
    }

    @Test("Stops at level 100")
    func cap() {
        var progress = LevelProgress(level: 99, rate: .fast)
        progress.gain(.max / 2)
        #expect(progress.level == 100)
        #expect(progress.experience == GrowthRate.fast.experience(forLevel: 100))
        #expect(progress.progressToNextLevel == 1)
        #expect(progress.experienceToNextLevel == 0)
        let more = progress.gain(1000)
        #expect(more == nil)
    }
}

@Suite("Learnsets")
struct LearnsetTests {
    let learnset = Learnset([
        .init(move: "scratch", level: 1),
        .init(move: "ember", level: 9),
        .init(move: "ember", level: 4),
        .init(move: "growl", level: 1),
        .init(move: "flamethrower", level: 38),
        .init(move: "flamethrower", level: 24),
        .init(move: "dragon-breath", level: 12),
    ])

    @Test("Merges every game's list, each move at its lowest level")
    func merge() {
        #expect(learnset.entries.map(\.move) == ["growl", "scratch", "ember", "dragon-breath", "flamethrower"])
        #expect(learnset.entries.first { $0.move == "ember" }?.level == 4)
        #expect(learnset.entries.first { $0.move == "flamethrower" }?.level == 24)
    }

    @Test("Knows the moves learned by a level")
    func upTo() {
        #expect(learnset.moves(upTo: 5) == ["growl", "scratch", "ember"])
        #expect(learnset.moves(upTo: 100).count == 5)
    }

    @Test("Lists the moves learned between two levels")
    func between() {
        #expect(learnset.moves(learnedAfter: 5, upTo: 24) == ["dragon-breath", "flamethrower"])
        #expect(learnset.moves(learnedAfter: 4, upTo: 5).isEmpty)
    }

    @Test("A move learned on evolving counts as known from level 1")
    func evolutionMoves() {
        let ivysaur = Learnset([.init(move: "razor-leaf", level: 0)])
        #expect(ivysaur.entries.first?.level == 1)
        #expect(ivysaur.moves(upTo: 16) == ["razor-leaf"])
    }
}

@Suite("Level evolutions")
struct LevelEvolutionTests {
    let bulbasaur = [LevelEvolution(species: "ivysaur", minLevel: 16)]

    @Test("Evolves once the level reaches the evolution's level")
    func reached() {
        #expect(LevelEvolution.reached(at: 15, among: bulbasaur) == nil)
        #expect(LevelEvolution.reached(at: 16, among: bulbasaur)?.species == "ivysaur")
        #expect(LevelEvolution.reached(at: 40, among: bulbasaur)?.species == "ivysaur")
        #expect(LevelEvolution.reached(at: 100, among: []) == nil)
    }
}

@Suite("Wild levels")
struct WildLevelTests {
    @Test("Legendary and mythical Pokémon are met late, whatever their line")
    func legendary() {
        #expect(WildLevel.range(stage: .noLine, baseStatTotal: 680, isLegendary: true) == 50...70)
    }

    @Test("First stages are met early")
    func firstStage() {
        #expect(WildLevel.range(stage: .firstOfLine, baseStatTotal: 251, isLegendary: false) == 2...8)
    }

    @Test("An evolved species is met from its evolution level")
    func evolved() {
        #expect(WildLevel.range(stage: .evolvesAt(level: 16), baseStatTotal: 405, isLegendary: false) == 16...24)
        #expect(WildLevel.range(stage: .evolvesAt(level: 32), baseStatTotal: 525, isLegendary: false) == 32...40)
    }

    @Test("A species outside an evolution line is placed by its base stats")
    func byStats() {
        // Snorlax and Ditto.
        #expect(WildLevel.range(stage: .noLine, baseStatTotal: 540, isLegendary: false) == 25...33)
        #expect(WildLevel.range(stage: .noLine, baseStatTotal: 288, isLegendary: false) == 2...10)
    }

    @Test("A species evolved by stone or trade comes after the stage before it")
    func evolvedOtherwise() {
        // Gengar (500) after Haunter at 25, and Raichu (485) after Pikachu.
        #expect(WildLevel.range(stage: .evolvesOtherwise(previousLevel: 25), baseStatTotal: 500, isLegendary: false) == 30...38)
        #expect(WildLevel.range(stage: .evolvesOtherwise(previousLevel: nil), baseStatTotal: 485, isLegendary: false) == 19...27)
    }

    @Test("A rolled level stays in its range")
    func roll() {
        var generator = SeededGenerator(state: 7)
        for _ in 0..<100 {
            #expect((16...24).contains(WildLevel.roll(in: 16...24, using: &generator)))
        }
    }
}

@Suite("Trained Pokémon")
struct TrainedPokemonTests {
    let charmander = Learnset([
        .init(move: "scratch", level: 1), .init(move: "growl", level: 1), .init(move: "ember", level: 4),
        .init(move: "smokescreen", level: 8), .init(move: "dragon-breath", level: 12), .init(move: "slash", level: 20),
    ])

    @Test("A new one knows its moves up to its level and carries the last four")
    func new() {
        let young = TrainedPokemon(level: 5, rate: .mediumSlow, learnset: charmander)
        #expect(young.experience == 135)
        #expect(young.learnedMoves == ["growl", "scratch", "ember"])
        #expect(young.carriedMoves == ["growl", "scratch", "ember"])

        let older = TrainedPokemon(level: 15, rate: .mediumSlow, learnset: charmander)
        #expect(older.carriedMoves == ["scratch", "ember", "smokescreen", "dragon-breath"])
    }

    @Test("A saved one comes back at the level its experience reaches")
    func restored() {
        let saved = TrainedPokemon(rate: .mediumSlow, experience: 300, learnedMoves: ["scratch"], carriedMoves: ["scratch"])
        #expect(saved.level == 7, "Level 8 takes 314")
        #expect(saved.experience == 300)
    }

    @Test("A level-up teaches the moves on the way, carried while there's room")
    func levelUp() throws {
        var pokemon = TrainedPokemon(level: 5, rate: .mediumSlow, learnset: charmander)
        let gained = pokemon.gain(2535 - 135, learnset: charmander)
        let growth = try #require(gained)

        #expect(growth.levelUp == LevelProgress.LevelUp(from: 5, to: 16))
        #expect(growth.newMoves == ["smokescreen", "dragon-breath"])
        #expect(pokemon.carriedMoves == ["growl", "scratch", "ember", "smokescreen"], "Full at four")
        #expect(pokemon.learnedMoves.count == 5, "Nothing forgotten")
    }

    @Test("No level-up, no growth")
    func noLevelUp() {
        var pokemon = TrainedPokemon(level: 5, rate: .mediumSlow, learnset: charmander)
        let growth = pokemon.gain(10, learnset: charmander)
        #expect(growth == nil)
        #expect(pokemon.experience == 145)
    }

    @Test("Evolving keeps the level and teaches the new species' moves by then")
    func evolve() {
        var pokemon = TrainedPokemon(level: 16, rate: .mediumSlow, learnset: charmander)
        let charmeleon = Learnset([.init(move: "scratch", level: 1), .init(move: "fire-fang", level: 1), .init(move: "flamethrower", level: 30)])
        let learned = pokemon.evolve(learnset: charmeleon)

        #expect(learned == ["fire-fang"])
        #expect(pokemon.level == 16)
    }

    @Test("Carries only learned moves, four at most, and keeps its moves when none are learned")
    func carry() {
        var pokemon = TrainedPokemon(level: 15, rate: .mediumSlow, learnset: charmander)
        pokemon.carry(["slash", "ember", "ember", "growl"])
        #expect(pokemon.carriedMoves == ["ember", "growl"])
        pokemon.carry(["slash"])
        #expect(pokemon.carriedMoves == ["ember", "growl"])
    }
}

@Suite("Prize money")
struct PrizeMoneyTests {
    @Test("Pays per level of the Pokémon beaten")
    func perLevel() {
        #expect(PrizeMoney.forWin(over: 5) == 5 * PrizeMoney.perLevel)
        #expect(PrizeMoney.forWin(over: 50) > PrizeMoney.forWin(over: 5))
    }
}

// MARK: - Condition between battles

@Suite("Pokémon condition")
struct PokemonConditionTests {
    @Test("A combatant's HP lost and status carry over to its next battle")
    func roundTrip() {
        var fighter = ItemTests.fighter()
        fighter.currentHP = fighter.maxHP - 30
        fighter.status = .burn

        let condition = PokemonCondition(of: fighter)
        let next = condition.applied(to: ItemTests.fighter())

        #expect(condition.hpLost == 30)
        #expect(next.currentHP == next.maxHP - 30)
        #expect(next.status == .burn)
        #expect(condition.needsHealing)
    }

    @Test("A level-up's extra max HP lands on top of the HP lost")
    func levelUp() {
        let pokemon = EngineTests.pokemon(name: "Riser", speed: 80)
        var low = Combatant(pokemon: pokemon, moves: [], level: 10)
        low.currentHP -= 10
        let high = PokemonCondition(of: low).applied(to: Combatant(pokemon: pokemon, moves: [], level: 20))

        #expect(high.maxHP > low.maxHP)
        #expect(high.currentHP == high.maxHP - 10)
    }

    @Test("Asleep, it keeps the turns it has left; a fainted one has no status")
    func sleepAndFainting() {
        var sleeper = ItemTests.fighter()
        sleeper.status = .sleep
        sleeper.sleepTurns = 2
        #expect(PokemonCondition(of: sleeper).applied(to: ItemTests.fighter()).sleepTurns == 2)

        var fainted = ItemTests.fighter()
        fainted.currentHP = 0
        fainted.status = .poison
        let condition = PokemonCondition(of: fainted)
        #expect(condition.status == .none)
        #expect(condition.applied(to: ItemTests.fighter()).isFainted)
    }

    @Test("Healthy is full HP with no status")
    func healthy() {
        #expect(!PokemonCondition.healthy.needsHealing)
        let fighter = PokemonCondition.healthy.applied(to: ItemTests.fighter())
        #expect(fighter.currentHP == fighter.maxHP)
    }
}
