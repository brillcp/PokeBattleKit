@testable import PokeBattleCore
@testable import PokeBattleAI

/// Runs complete AI-vs-AI battles with the package's own AI, headlessly.
///
/// Used to measure the engine and the AI across many matchups: the package
/// tests check every battle's health with it, and the strength ratings in
/// ``PokemonStrength`` come from it. Each side builds a role-based loadout
/// (``LoadoutStrategy``) and picks every move the way an app's AI would
/// (``MoveStrategy/heuristicPick(attacker:defender:moves:typeChart:recentMoves:difficulty:using:)``
/// followed by ``MoveStrategy/adjust(pick:attacker:defender:moves:typeChart:fallback:)``).
/// A side with a bag first asks ``ItemStrategy`` whether to use an item.
public enum BattleSimulator {

    /// One side of a simulated battle.
    public struct Fighter<P: PokemonData> {
        public let pokemon: P
        /// Battle-ready moves to build the loadout from.
        public let movepool: [MoveSnapshot]
        /// How this side's AI plays.
        public var difficulty: Difficulty
        /// Level override; `nil` uses the rules' level.
        public var level: Int?
        /// Items this side can use; empty by default.
        public var bag: BattleBag

        public init(
            pokemon: P,
            movepool: [MoveSnapshot],
            difficulty: Difficulty = .fair,
            level: Int? = nil,
            bag: BattleBag = .empty
        ) {
            self.pokemon = pokemon
            self.movepool = movepool
            self.difficulty = difficulty
            self.level = level
            self.bag = bag
        }
    }

    /// A move choice, reported to the `onPick` observer.
    public struct Pick: Sendable {
        public let side: Side
        public let attacker: Combatant
        public let defender: Combatant
        public let move: MoveSnapshot
    }

    /// The outcome of one simulated battle.
    public struct Result: Sendable {
        /// `nil` if the battle hit the turn limit.
        public let winner: Side?
        public let turns: Int
        public let playerLoadout: [MoveSnapshot]
        public let opponentLoadout: [MoveSnapshot]
        public let finalState: BattleState
    }

    /// Plays one battle. Each side's loadout gets its difficulty's
    /// handicap (``LoadoutStrategy/adjust(picks:pool:fighter:opponent:typeChart:difficulty:using:)``);
    /// `onPick` sees every move choice, for checking invariants.
    ///
    /// As in the games, a battle always ends: once every move is out of PP
    /// only Struggle is left, and its HP cost runs out. `maxTurns` is a
    /// safety net well past that (accuracy drops and sleep can make a
    /// battle long).
    ///
    /// Every random choice (loadout handicaps, move picks and the engine's
    /// rolls) comes from `generator`, so a seeded generator replays the
    /// same battle exactly.
    public static func battle<P: PokemonData, O: PokemonData>(
        player: Fighter<P>,
        opponent: Fighter<O>,
        rules: BattleRules = .standard,
        typeChart: TypeChart,
        maxTurns: Int = 200,
        using generator: inout some RandomNumberGenerator,
        onPick: (Pick) -> Void = { _ in }
    ) -> Result {
        let playerProbe = Combatant(pokemon: player.pokemon, moves: [], rules: rules, level: player.level)
        let opponentProbe = Combatant(pokemon: opponent.pokemon, moves: [], rules: rules, level: opponent.level)
        let playerMoves = LoadoutStrategy.adjust(
            picks: LoadoutStrategy.heuristicPick(fighter: playerProbe, opponent: opponentProbe, moves: player.movepool, typeChart: typeChart),
            pool: player.movepool, fighter: playerProbe, opponent: opponentProbe, typeChart: typeChart,
            difficulty: player.difficulty, using: &generator
        )
        let opponentMoves = LoadoutStrategy.adjust(
            picks: LoadoutStrategy.heuristicPick(fighter: opponentProbe, opponent: playerProbe, moves: opponent.movepool, typeChart: typeChart),
            pool: opponent.movepool, fighter: opponentProbe, opponent: playerProbe, typeChart: typeChart,
            difficulty: opponent.difficulty, using: &generator
        )
        var engine = BattleEngine(
            state: BattleState(
                player: Combatant(pokemon: player.pokemon, moves: playerMoves, rules: rules, level: player.level),
                opponent: Combatant(pokemon: opponent.pokemon, moves: opponentMoves, rules: rules, level: opponent.level),
                playerBag: player.bag,
                opponentBag: opponent.bag,
                rules: rules
            ),
            typeChart: typeChart
        )
        var history: [Side: [String]] = [:]
        for turn in 1...maxTurns {
            let playerAction = action(.player, engine: engine, history: &history, difficulty: player.difficulty, typeChart: typeChart, using: &generator, onPick: onPick)
            let opponentAction = action(.opponent, engine: engine, history: &history, difficulty: opponent.difficulty, typeChart: typeChart, using: &generator, onPick: onPick)
            for event in engine.resolveRound(player: playerAction, opponent: opponentAction, using: &generator) {
                if case .ended(let winner) = event {
                    return Result(winner: winner, turns: turn, playerLoadout: playerMoves, opponentLoadout: opponentMoves, finalState: engine.state)
                }
            }
        }
        return Result(winner: nil, turns: maxTurns, playerLoadout: playerMoves, opponentLoadout: opponentMoves, finalState: engine.state)
    }

    /// An item from ``ItemStrategy`` if it picks one, otherwise a move
    /// (recorded in `history`).
    private static func action(
        _ side: Side,
        engine: BattleEngine,
        history: inout [Side: [String]],
        difficulty: Difficulty,
        typeChart: some TypeEffectivenessProviding,
        using generator: inout some RandomNumberGenerator,
        onPick: (Pick) -> Void
    ) -> BattleAction<MoveSnapshot> {
        if let item = ItemStrategy.pick(
            for: side, in: engine.state, typeChart: typeChart, difficulty: difficulty, using: &generator
        ) {
            return .item(item)
        }
        let move = pick(side, engine: engine, history: history[side] ?? [], difficulty: difficulty, typeChart: typeChart, using: &generator, onPick: onPick)
        history[side, default: []].append(move.name)
        return .move(move)
    }

    private static func pick(
        _ side: Side,
        engine: BattleEngine,
        history: [String],
        difficulty: Difficulty,
        typeChart: some TypeEffectivenessProviding,
        using generator: inout some RandomNumberGenerator,
        onPick: (Pick) -> Void
    ) -> MoveSnapshot {
        let attacker = side == .player ? engine.state.player : engine.state.opponent
        let defender = side == .player ? engine.state.opponent : engine.state.player
        let moves = attacker.moves
        let heuristic = MoveStrategy.heuristicPick(
            attacker: attacker, defender: defender, moves: moves, typeChart: typeChart,
            recentMoves: Array(history.suffix(4)), difficulty: difficulty, using: &generator
        ) ?? moves[0]
        let fallback = MoveStrategy.strongestAttack(attacker: attacker, defender: defender, moves: moves, typeChart: typeChart) ?? heuristic
        let move = MoveStrategy.adjust(
            pick: heuristic, attacker: attacker, defender: defender, moves: moves,
            typeChart: typeChart, fallback: fallback
        )
        onPick(Pick(side: side, attacker: attacker, defender: defender, move: move))
        return move
    }
}
