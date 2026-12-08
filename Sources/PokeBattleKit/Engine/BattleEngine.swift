import Foundation

/// Synchronous turn resolver for a one-on-one battle.
///
/// A pure value type with no UI or actor dependencies: it owns a
/// ``BattleState`` and a ``TypeChart``, and the only way to change the state
/// is ``resolveRound(player:opponent:using:)``. Because it's a `Sendable`
/// struct, copying the engine (or its ``state``) gives an independent
/// snapshot, so a host can hand a copy to a background AI or keep one for
/// undo without any locking.
///
/// Typical use:
///
/// ```swift
/// var engine = BattleEngine(state: BattleState(player: me, opponent: foe),
///                           typeChart: PokeBattleKit.typeChart)
/// let events = engine.resolveRound(playerMove: myPick, opponentMove: aiPick)
/// for event in events { await animate(event) }   // play back in order
/// let hp = engine.state.player.currentHP          // final state after the round
/// ```
///
/// The engine is *not* deterministic: accuracy checks, crits, damage rolls,
/// full paralysis, secondary-effect chances, sleep length and speed ties are
/// all drawn from the generator passed to
/// ``resolveRound(playerMove:opponentMove:using:)``, so a seeded generator
/// replays a battle exactly; ``resolveRound(playerMove:opponentMove:)`` uses
/// the system random number generator. The AI helpers in this package use
/// the deterministic
/// ``DamageCalculator/estimateDamage(move:attacker:defender:typeChart:)``
/// instead.
public struct BattleEngine: Sendable {
    /// Internal (not private) so the engine's other files can read it.
    let typeChart: TypeChart

    /// The battle after the most recent round. Read it after
    /// ``resolveRound(player:opponent:using:)`` to refresh HP bars, status
    /// badges and bags; the returned events describe how it got there.
    ///
    /// Settable within the package only, so the engine's files (moves,
    /// items, catching, end of round) can update it.
    public internal(set) var state: BattleState

    public init(state: BattleState, typeChart: TypeChart) {
        self.state = state
        self.typeChart = typeChart
    }

    /// Resolves one round in which both sides act, and returns what happened
    /// as an ordered list of ``Event`` values for the UI to play back.
    ///
    /// A round runs in two parts:
    /// 1. **Actions.** Both sides act in turn order: items first (an item
    ///    is used before any move, whatever its priority), then higher move
    ///    `priority`; on equal priority the higher
    ///    ``Combatant/effectiveSpeed`` goes first (speed stat stages apply,
    ///    then paralysis halves it); an exact tie is a coin flip.
    ///    The battle ends immediately when anyone faints after an action, so
    ///    a KO'd defender never gets its turn.
    ///    A side that flinched (hit by a flinching move like Fake Out before
    ///    it moved) loses its action.
    /// 2. **End of round.** Burn (1/16 max HP), poison (1/8 max HP) and
    ///    Toxic (1/16 more each round) tick in the same order. If a tick
    ///    causes a faint, the battle ends there.
    ///
    /// Every move action starts with a ``Event/used(_:moveName:)`` event,
    /// even if the move then fails (recharging, asleep, fully paralyzed,
    /// missed), and always produces at least one follow-up event. The one
    /// exception is a flinch, which is a lone ``Event/flinched(_:)`` because
    /// the move is never used. When a battle ends the list finishes with
    /// ``Event/fainted(_:)`` followed by ``Event/ended(winner:)``.
    ///
    /// An item action starts with ``Event/usedItem(_:itemName:)``, takes one
    /// of that item out of the side's bag in ``state``, and applies the
    /// item's effects in order (see ``BattleItem/Effect``): healing, cures
    /// and stat boosts on the user. A Poké Ball is thrown at a wild opponent
    /// instead (see ``CatchCalculator``): ``Event/ballShook(_:count:)``,
    /// then ``Event/caught(_:)`` and ``Event/ended(winner:)`` (the battle is
    /// won), or ``Event/brokeFree(_:)``. Items work through sleep, freeze
    /// and paralysis. On a recharge turn the side recharges instead (a lone
    /// ``Event/recharging(_:)``), and an item that
    /// ``BattleState/canUse(_:by:)`` rules out (not in the bag, past the
    /// limit, nothing it would do, no wild opponent for a ball) is a lone
    /// ``Event/failed(_:)`` and stays in the bag.
    ///
    /// The moves don't need to belong to the combatants; the engine uses
    /// whatever it's given. PP is not tracked.
    ///
    /// - Parameter generator: The source of every random roll in the round.
    ///   Pass a seeded generator to make battles reproducible.
    /// - Returns: The round's events in playback order, or an empty array if
    ///   the battle has already ended.
    public mutating func resolveRound<PlayerMove: MoveData, OpponentMove: MoveData>(
        player: BattleAction<PlayerMove>,
        opponent: BattleAction<OpponentMove>,
        using generator: inout some RandomNumberGenerator
    ) -> [Event] {
        guard case .selectingMove = state.phase else { return [] }
        var events: [Event] = []
        state.phase = .resolving

        let order = orderedSides(
            player: (Self.priority(of: player), state.player.effectiveSpeed),
            opponent: (Self.priority(of: opponent), state.opponent.effectiveSpeed),
            using: &generator
        )
        var round = Round()

        for side in order {
            if combatant(side).isFainted || combatant(side.opposite).isFainted { continue }
            switch side {
            case .player:
                perform(player, side: .player, events: &events, round: &round, using: &generator)
            case .opponent:
                perform(opponent, side: .opponent, events: &events, round: &round, using: &generator)
            }
            round.acted.insert(side)

            if let caught = round.caught {
                state.phase = .ended(winner: caught.opposite)
                events.append(.ended(winner: caught.opposite))
                return events
            }

            if let result = checkFaint(after: side, events: &events) {
                return result
            }
        }

        // End-of-round residual damage. The first side to faint here loses;
        // the other side doesn't tick.
        for side in order {
            applyStatusTick(side: side, events: &events)
            if combatant(side).isFainted {
                events.append(.fainted(side))
                state.phase = .ended(winner: side.opposite)
                events.append(.ended(winner: side.opposite))
                return events
            }
        }

        state.phase = .selectingMove
        return events
    }

    /// ``resolveRound(player:opponent:using:)`` with the system random
    /// number generator.
    public mutating func resolveRound<PlayerMove: MoveData, OpponentMove: MoveData>(
        player: BattleAction<PlayerMove>,
        opponent: BattleAction<OpponentMove>
    ) -> [Event] {
        var generator = SystemRandomNumberGenerator()
        return resolveRound(player: player, opponent: opponent, using: &generator)
    }

    /// A round in which both sides use a move:
    /// ``resolveRound(player:opponent:using:)`` with two move actions.
    public mutating func resolveRound(
        playerMove: some MoveData,
        opponentMove: some MoveData,
        using generator: inout some RandomNumberGenerator
    ) -> [Event] {
        resolveRound(player: .move(playerMove), opponent: .move(opponentMove), using: &generator)
    }

    /// ``resolveRound(playerMove:opponentMove:using:)`` with the system
    /// random number generator.
    public mutating func resolveRound(
        playerMove: some MoveData,
        opponentMove: some MoveData
    ) -> [Event] {
        var generator = SystemRandomNumberGenerator()
        return resolveRound(playerMove: playerMove, opponentMove: opponentMove, using: &generator)
    }
}

// MARK: - Internal

extension BattleEngine {
    /// Number of hits for a move with PokeAPI's `min_hits`/`max_hits`: 1
    /// for single-hit moves, the fixed count when they're equal, the
    /// 35/35/15/15% distribution for 2-5 hit moves, and uniform otherwise.
    static func rollHits(
        min minHits: Int?,
        max maxHits: Int?,
        using generator: inout some RandomNumberGenerator
    ) -> Int {
        guard let maxHits, maxHits > 1 else { return 1 }
        let minHits = Swift.max(1, minHits ?? maxHits)
        guard minHits < maxHits else { return maxHits }
        if minHits == 2, maxHits == 5 {
            let roll = Double.random(in: 0..<1, using: &generator)
            switch roll {
            case ..<0.35: return 2
            case ..<0.70: return 3
            case ..<0.85: return 4
            default: return 5
            }
        }
        return Int.random(in: minHits...maxHits, using: &generator)
    }

    /// ``rollHits(min:max:using:)`` with the system random number generator.
    static func rollHits(min minHits: Int?, max maxHits: Int?) -> Int {
        var generator = SystemRandomNumberGenerator()
        return rollHits(min: minHits, max: maxHits, using: &generator)
    }
}

// MARK: - Round

/// Shared by the engine's files (``BattleEngine`` is split by concern:
/// moves, items, catching, end-of-round damage).
extension BattleEngine {
    /// What's happened so far in the current round.
    struct Round {
        /// Sides that have already taken their action.
        var acted: Set<Side> = []
        /// Sides that took damage; Focus Punch fails if its user is in here.
        var hit: Set<Side> = []
        /// Sides that flinched and lose their action.
        var flinched: Set<Side> = []
        /// The side caught in a Poké Ball this round; the battle ends.
        var caught: Side?
    }

    /// The priority bracket items act in: above every move.
    static let itemPriority = Int.max

    static func priority<M: MoveData>(of action: BattleAction<M>) -> Int {
        switch action {
        case .move(let move): move.priority
        case .item: itemPriority
        }
    }

    /// Resolves one side's action, a move or an item.
    mutating func perform<M: MoveData>(
        _ action: BattleAction<M>,
        side: Side,
        events: inout [Event],
        round: inout Round,
        using generator: inout some RandomNumberGenerator
    ) {
        switch action {
        case .move(let move):
            performAction(side: side, move: move, events: &events, round: &round, using: &generator)
        case .item(let item):
            useItem(item, side: side, events: &events, round: &round, using: &generator)
        }
    }

    /// Turn order: priority bracket first (items above every move), then
    /// effective speed, then a coin flip on an exact tie. Each key is
    /// `(priority, effective speed)`.
    func orderedSides(
        player playerKey: (Int, Int),
        opponent opponentKey: (Int, Int),
        using generator: inout some RandomNumberGenerator
    ) -> [Side] {
        if playerKey.0 != opponentKey.0 {
            return playerKey.0 > opponentKey.0 ? [.player, .opponent] : [.opponent, .player]
        }
        if playerKey.1 != opponentKey.1 {
            return playerKey.1 > opponentKey.1 ? [.player, .opponent] : [.opponent, .player]
        }
        return Bool.random(using: &generator) ? [.player, .opponent] : [.opponent, .player]
    }

    func combatant(_ side: Side) -> Combatant {
        side == .player ? state.player : state.opponent
    }

    /// Ends the battle if either side fainted during `side`'s action and
    /// returns the finished event list. The acting side is checked first, so
    /// if a move KOs the target but the user also faints from recoil, the
    /// user loses.
    mutating func checkFaint(after side: Side, events: inout [Event]) -> [Event]? {
        if combatant(side).isFainted {
            events.append(.fainted(side))
            state.phase = .ended(winner: side.opposite)
            events.append(.ended(winner: side.opposite))
            return events
        }
        if combatant(side.opposite).isFainted {
            events.append(.fainted(side.opposite))
            state.phase = .ended(winner: side)
            events.append(.ended(winner: side))
            return events
        }
        return nil
    }

    mutating func mutate(_ side: Side, _ body: (inout Combatant) -> Void) {
        if side == .player {
            body(&state.player)
        } else {
            body(&state.opponent)
        }
    }
}
