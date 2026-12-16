import Foundation
import Testing
@testable import PokeBattleCore
@testable import PokeBattleAI
@testable import PokeBattleMultiplayer

/// AI-vs-AI battles across the whole Pokédex, between random Pokémon,
/// checked for the properties every battle should have.
///
/// Both sides play the package's AI at the same level. Besides aggregate
/// numbers, every turn is checked: no move that can't work is ever chosen,
/// and no sure KO is passed up.
///
/// Every simulation is seeded, so its numbers are the same on every run.
/// The battle simulations take a while, so they only run with
/// `SIMULATE=1`:
/// `SIMULATE=1 swift test -c release -Xswiftc -enable-testing --filter PokedexSimulationTests`
@Suite("Whole Pokédex simulation", .serialized)
struct PokedexSimulationTests {

    struct Entry {
        let pokemon: SnapshotPokemon
        let moves: [MoveSnapshot]
    }

    /// Every Pokémon, with its battle-ready moves plus Struggle if none of
    /// them attacks (as the app does). Loadouts can be smaller than four.
    static let struggle = PokeAPISnapshot.moves["struggle"].map { MoveSnapshot(from: $0) }
    static let roster: [Entry] = PokeAPISnapshot.pokemon.compactMap { pokemon in
        let moves = LoadoutStrategy.withFallbackAttack(PokeAPISnapshot.battleReadyMoves(for: pokemon), struggle: struggle)
        guard !moves.isEmpty else { return nil }
        return Entry(pokemon: pokemon, moves: moves)
    }
    static let byID = Dictionary(uniqueKeysWithValues: roster.map { ($0.pokemon.id, $0) })
    static let chart = Fixtures.typeChart

    struct Report: CustomStringConvertible {
        var battles = 0
        var playerWins = 0
        var draws = 0
        var turns: [Int] = []
        var unusablePicks: [String] = []
        var missedKOs: [String] = []
        var emptyLoadouts: [String] = []
        var stalls: [String] = []
        var picks: [String: Int] = [:]

        var playerWinRate: Double { Double(playerWins) / Double(max(1, battles - draws)) }
        var averageTurns: Double { Double(turns.reduce(0, +)) / Double(max(1, turns.count)) }
        func rate(_ predicate: (Int) -> Bool) -> Double {
            Double(turns.filter(predicate).count) / Double(max(1, turns.count))
        }

        var description: String {
            func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
            let sorted = turns.sorted()
            let top = picks.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) \($0.value)" }
            return """
            battles \(battles) (draws \(draws)), player wins \(pct(playerWinRate))
            turns avg \(String(format: "%.1f", averageTurns)), median \(sorted.isEmpty ? 0 : sorted[sorted.count / 2]), \
            <=2 \(pct(rate { $0 <= 2 })), >=20 \(pct(rate { $0 >= 20 }))
            unusable picks \(unusablePicks.count), missed KOs \(missedKOs.count), loadouts without an attack \(emptyLoadouts.count)
            most picked: \(top.joined(separator: ", "))
            """
        }
    }

    /// Runs `count` battles: a random player Pokémon against another
    /// random one, or against its own species (`mirror`), where neither
    /// side should have an edge.
    static func simulate(count: Int, seed: UInt64, mirror: Bool = false) -> Report {
        var generator = SeededGenerator(state: seed)
        var report = Report()
        let rules = BattleRules.standard
        for _ in 0..<count {
            let player = roster.randomElement(using: &generator)!
            let opponent = mirror ? player : roster.randomElement(using: &generator)!
            guard mirror || opponent.pokemon.id != player.pokemon.id else { continue }
            var picksReport = report
            let result = BattleSimulator.battle(
                player: .init(pokemon: player.pokemon, movepool: player.moves),
                opponent: .init(pokemon: opponent.pokemon, movepool: opponent.moves),
                rules: rules, typeChart: chart, using: &generator,
                onPick: { check($0, report: &picksReport) }
            )
            report = picksReport
            record(result, player: player, opponent: opponent, report: &report)
        }
        return report
    }

    static func record(_ result: BattleSimulator.Result, player: Entry, opponent: Entry, report: inout Report) {
        report.battles += 1
        report.turns.append(result.turns)
        let sides = [
            (result.finalState.player, result.playerLoadout, result.finalState.opponent),
            (result.finalState.opponent, result.opponentLoadout, result.finalState.player),
        ]
        // The loadout as picked: PP running out during the battle doesn't
        // count against it.
        for (spent, loadout, foe) in sides {
            var attacker = spent
            attacker.ppLeft = Combatant.fullPP(of: attacker.moves)
            guard !loadout.contains(where: {
                $0.isDamage && MoveScoring.isUsable($0, attacker: attacker, defender: foe, typeChart: chart)
            }) else { continue }
            report.emptyLoadouts.append("\(attacker.name) vs \(foe.name): \(loadout.map(\.name))")
        }
        guard let winner = result.winner else {
            report.draws += 1
            report.stalls.append("\(player.pokemon.name) \(result.playerLoadout.map(\.name)) vs \(opponent.pokemon.name) \(result.opponentLoadout.map(\.name))")
            return
        }
        if winner == .player { report.playerWins += 1 }
    }

    /// The per-turn invariants.
    static func check(_ pick: BattleSimulator.Pick, report: inout Report) {
        let (attacker, defender, move) = (pick.attacker, pick.defender, pick.move)
        report.picks[move.name, default: 0] += 1
        if !MoveScoring.isUsable(move, attacker: attacker, defender: defender, typeChart: chart),
           attacker.moves.contains(where: { MoveScoring.isUsable($0, attacker: attacker, defender: defender, typeChart: chart) }) {
            report.unusablePicks.append("\(attacker.name) used \(move.name) on \(defender.name)")
        }
        let sureKO = attacker.moves.contains { candidate in
            (candidate.accuracy ?? 100) >= 100
                && candidate.priority >= move.priority
                && MoveScoring.isUsable(candidate, attacker: attacker, defender: defender, typeChart: chart)
                && Double(DamageCalculator.estimateDamage(move: candidate, attacker: attacker, defender: defender, typeChart: chart)) * 0.85
                    >= Double(defender.currentHP)
        }
        let pickKOs = DamageCalculator.estimateDamage(move: move, attacker: attacker, defender: defender, typeChart: chart) >= defender.currentHP
        if sureKO, !pickKOs {
            report.missedKOs.append("\(attacker.name) used \(move.name) on \(defender.name) at \(defender.currentHP) HP")
        }
    }

    // MARK: - Tests

    @Test("Every Pokémon can battle")
    func rosterCoverage() {
        let excluded = PokeAPISnapshot.pokemon.filter { Self.byID[$0.id] == nil }
        let borrowed = PokeAPISnapshot.pokemon.filter { $0.moves.isEmpty }.count
        print("Can battle: \(Self.roster.count) of \(PokeAPISnapshot.pokemon.count) (\(borrowed) forms with no PokeAPI learnset use their base species')")
        #expect(excluded.isEmpty, "Can't battle: \(excluded.map(\.name))")
    }

    @Test("Battles across the Pokédex are healthy", .enabled(if: ProcessInfo.processInfo.environment["SIMULATE"] != nil), .timeLimit(.minutes(10)))
    func healthyBattles() {
        let report = Self.simulate(count: 500, seed: 7)
        print("Pokédex simulation:\n\(report)")
        if !report.unusablePicks.isEmpty { print("  unusable: \(report.unusablePicks.prefix(10))") }
        if !report.missedKOs.isEmpty { print("  missed KOs: \(report.missedKOs.prefix(10))") }
        if !report.emptyLoadouts.isEmpty { print("  no attack: \(report.emptyLoadouts.prefix(10))") }
        for stall in report.stalls.prefix(8) { print("  stall: \(stall)") }

        // Every battle: no unusable move picked, a real attack in nearly
        // every loadout, and no sure KO passed up.
        #expect(report.unusablePicks.isEmpty)
        #expect(Double(report.emptyLoadouts.count) / Double(report.battles) < 0.005)
        #expect(report.missedKOs.isEmpty)
        // Battle length: several turns, rarely over on the first exchanges,
        // never stuck.
        #expect((5.0...10.0).contains(report.averageTurns))
        #expect(report.rate { $0 <= 2 } < 0.10)
        #expect(Double(report.draws) / Double(report.battles) < 0.005)
    }

    @Test("Neither side has an edge in mirror matches", .enabled(if: ProcessInfo.processInfo.environment["SIMULATE"] != nil), .timeLimit(.minutes(10)))
    func mirrorMatchesAreEven() {
        // A Pokémon against its own species, both sides playing the same
        // AI: the player should win about half (within sampling noise).
        let report = Self.simulate(count: 500, seed: 7, mirror: true)
        print("Mirror matches: player wins \(Int((report.playerWinRate * 100).rounded()))%")
        #expect(abs(report.playerWinRate - 0.5) < 0.08)
    }
}
