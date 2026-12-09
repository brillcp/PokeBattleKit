import Foundation

/// The moves a species learns by levelling up, one level per move.
///
/// PokeAPI lists level-up moves separately for each game, and the lists
/// differ. A learnset merges them: a move any game teaches by level is in
/// it once, at the lowest level any game lists. Level 0 (PokeAPI's mark for
/// a move learned on evolving) counts as level 1, so an evolved Pokémon
/// knows it already. Moves learned only by TM, tutor or breeding are not
/// part of it.
public struct Learnset: Codable, Hashable, Sendable {
    /// A move and the level it's learned at.
    public struct Entry: Codable, Hashable, Sendable {
        /// The move's PokeAPI name.
        public let move: String
        public let level: Int

        public init(move: String, level: Int) {
            self.move = move
            self.level = level
        }
    }

    /// One entry per move, by level, then by name.
    public let entries: [Entry]

    /// Merges `entries` from every game: each move once, at its lowest
    /// level.
    public init(_ entries: [Entry]) {
        var lowest: [String: Int] = [:]
        for entry in entries {
            let level = max(1, entry.level)
            lowest[entry.move] = min(lowest[entry.move] ?? level, level)
        }
        self.entries = lowest
            .map { Entry(move: $0.key, level: $0.value) }
            .sorted { ($0.level, $0.move) < ($1.level, $1.move) }
    }

    /// Every move learned by `level`, in the order learned.
    public func moves(upTo level: Int) -> [String] {
        entries.filter { $0.level <= level }.map(\.move)
    }

    /// The moves learned on the way from `from` to `to`: above `from`, up to
    /// and including `to`, in the order learned.
    public func moves(learnedAfter from: Int, upTo to: Int) -> [String] {
        entries.filter { $0.level > from && $0.level <= to }.map(\.move)
    }
}
