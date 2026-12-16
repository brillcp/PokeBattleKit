import PokeBattleCore

/// Heuristic AI for pre-battle loadout construction. Flow:
/// 1. `shortlist` ranks a movepool best first, for a host app that wants
///    to offer the choice to something else (a player, or a model).
/// 2. `heuristicPick` returns a complete loadout; use it directly, or as the
///    fallback when an external picker is unavailable or returns junk.
/// 3. `fill` pads a partial external pick up to 4.
///
/// All candidates are ranked with
/// ``MoveScoring/score(move:fighter:opponent:typeChart:)`` against the
/// specific opponent, so loadouts are tailored to the matchup. Pass moves
/// already filtered with ``MoveData/isBattleReady``. Everything here is
/// deterministic.
public enum LoadoutStrategy {

    /// Up to `limit` moves, chosen to cover every role and returned
    /// best-first by score.
    ///
    /// When `limit` is smaller than the pool, moves are picked from
    /// prioritized buckets: super-effective damaging moves first, then
    /// other damaging moves, boosts, disruption, and finally anything left,
    /// so a short list still covers the roles. The picked moves are then
    /// ordered by score, so "first" always means "best" (a weak
    /// super-effective move doesn't sit above a strong neutral one).
    public static func shortlist<M: MoveData>(
        fighter: Combatant,
        opponent: Combatant,
        moves: [M],
        typeChart: some TypeEffectivenessProviding,
        limit: Int = 50
    ) -> [M] {
        let ranked = rankedByScore(moves, fighter: fighter, opponent: opponent, typeChart: typeChart)
        let buckets: [[M]] = [
            ranked.filter { $0.isDamage && typeChart.multiplier(attacking: $0.typeName, defenders: opponent.typeNames) >= 2 },
            ranked.filter(\.isDamage),
            ranked.filter(\.isBoost),
            ranked.filter(\.isDisrupt),
            ranked
        ]
        let picked = Set(collapse(buckets, limit: limit).map(\.name))
        return ranked.filter { picked.contains($0.name) }
    }

    /// A complete loadout of up to four moves, built by role:
    /// 1. the best attack,
    /// 2. the best attack of a different type,
    /// 3. the best support move (boost, status, or heal) if any is worth
    ///    using against this opponent, otherwise another attack of a new
    ///    type,
    /// 4. the best remaining move: an attack of a new type or a support
    ///    move of a different kind than slot 3.
    ///
    /// No two attacks share a type, so the set has coverage instead of
    /// three ways to do the same thing. Slots that can't be filled by role
    /// are topped up from the best-scoring leftovers.
    public static func heuristicPick<M: MoveData>(
        fighter: Combatant,
        opponent: Combatant,
        moves: [M],
        typeChart: some TypeEffectivenessProviding
    ) -> [M] {
        complete(seed: [], fighter: fighter, opponent: opponent, moves: moves, typeChart: typeChart, count: 4)
    }

    /// Pads `seed` (e.g. a partial or partly invalid external pick) to `count`
    /// moves using the same roles as
    /// ``heuristicPick(fighter:opponent:moves:typeChart:)``, so the result
    /// still has a second attack type and room for a support move. Keeps the
    /// seed's order and drops duplicate names; a seed that's already long
    /// enough is truncated to `count`.
    public static func fill<M: MoveData>(
        seed: [M],
        fighter: Combatant,
        opponent: Combatant,
        moves: [M],
        typeChart: some TypeEffectivenessProviding,
        count: Int
    ) -> [M] {
        guard seed.count < count else { return Array(seed.prefix(count)) }
        return complete(seed: seed, fighter: fighter, opponent: opponent, moves: moves, typeChart: typeChart, count: count)
    }

    /// `moves` with `struggle` added when none of them can deal damage, so
    /// every Pokémon can fight. In the games a Pokémon with nothing usable
    /// left uses Struggle; Pokémon like Wobbuffet or Ditto, whose
    /// battle-ready moves are all non-damaging here, get it the same way.
    /// Pass PokeAPI's "struggle" move.
    public static func withFallbackAttack<M: MoveData>(_ moves: [M], struggle: M?) -> [M] {
        guard !moves.contains(where: \.isDamage), let struggle else { return moves }
        return moves + [struggle]
    }
}

// MARK: - Private
private extension LoadoutStrategy {

    /// Moves best-first by score; each move is scored once. Ties keep
    /// their original order.
    static func rankedByScore<M: MoveData>(
        _ moves: [M],
        fighter: Combatant,
        opponent: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> [M] {
        scored(moves, fighter: fighter, opponent: opponent, typeChart: typeChart).map(\.move)
    }

    static func scored<M: MoveData>(
        _ moves: [M],
        fighter: Combatant,
        opponent: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> [(move: M, score: Double)] {
        moves.enumerated()
            .map { (index: $0.offset, move: $0.element, score: MoveScoring.score(move: $0.element, fighter: fighter, opponent: opponent, typeChart: typeChart)) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .map { ($0.move, $0.score) }
    }

    /// Role-based completion behind `heuristicPick` and `fill`. Walks the
    /// roles in order, skipping any the seed already covers: two attacks
    /// of different types, then the best support move, then whichever is
    /// better of a new-type attack and a different kind of support move.
    /// Support moves only count if they score above
    /// ``minimumSupportScore``.
    static func complete<M: MoveData>(
        seed: [M],
        fighter: Combatant,
        opponent: Combatant,
        moves: [M],
        typeChart: some TypeEffectivenessProviding,
        count: Int
    ) -> [M] {
        let ranked = scored(moves, fighter: fighter, opponent: opponent, typeChart: typeChart)
        var picks: [M] = []
        for move in seed where !picks.contains(where: { $0.name == move.name }) { picks.append(move) }

        func taken(_ move: M) -> Bool { picks.contains { $0.name == move.name } }
        func newAttackType(_ move: M) -> Bool {
            move.isDamage && !picks.contains { $0.isDamage && $0.typeName == move.typeName }
        }
        func supportKind(_ move: some MoveData) -> String { move.loadoutCategory }
        let attacks = ranked.filter { $0.move.isDamage && $0.score > MoveScoring.Weights.disallowed }
        let supports = ranked.filter { !$0.move.isDamage && $0.score > minimumSupportScore }

        // Slots 1-2: attacks with different types.
        while picks.count < count, picks.filter(\.isDamage).count < 2,
              let next = attacks.first(where: { !taken($0.move) && newAttackType($0.move) }) {
            picks.append(next.move)
        }
        // Slot 3: the best support move, if one is worth it.
        if picks.count < count, !picks.contains(where: { !$0.isDamage }),
           let support = supports.first(where: { !taken($0.move) }) {
            picks.append(support.move)
        }
        // Remaining slots: the better of a new-type attack and a support
        // move of a kind the loadout doesn't have yet.
        while picks.count < count {
            let kinds = Set(picks.filter { !$0.isDamage }.map(supportKind))
            let attack = attacks.first { !taken($0.move) && newAttackType($0.move) }
            let support = supports.first { !taken($0.move) && !kinds.contains(supportKind($0.move)) }
            guard let next = [attack, support].compactMap({ $0 }).max(by: { $0.score < $1.score }) else { break }
            picks.append(next.move)
        }
        // Anything still missing comes from the best leftovers.
        return collapse([picks, ranked.map(\.move)], limit: count)
    }

    /// Support moves scoring at or below this (in HP-of-damage points)
    /// aren't worth a loadout slot.
    static var minimumSupportScore: Double { 8 }

    /// Walks each bucket in order, taking unseen moves until `limit`.
    /// Shared dedupe core for shortlist / heuristicPick / fill. Bucket order
    /// is the priority order; dedupe is by move name.
    static func collapse<M: MoveData>(_ buckets: [[M]], limit: Int) -> [M] {
        var seen: Set<String> = []
        var out: [M] = []
        for bucket in buckets {
            for move in bucket where seen.insert(move.name).inserted {
                out.append(move)
                if out.count >= limit { return out }
            }
        }
        return out
    }
}
