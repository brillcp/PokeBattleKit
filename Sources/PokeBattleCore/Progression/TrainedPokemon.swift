import Foundation

/// A Pokémon a player raises: its level and experience on its growth rate,
/// every move it has learned, and the ones it carries into battle.
///
/// The rules of raising one, kept apart from how a host stores it: a
/// level-up teaches the moves the species learns on the way, learned moves
/// are never forgotten, a new move is carried while fewer than
/// ``maxCarriedMoves`` are, and an evolution keeps the level, experience
/// and moves while teaching the new species' moves up to its level.
public struct TrainedPokemon: Codable, Hashable, Sendable {
    /// What one award of experience changed.
    public struct Growth: Hashable, Sendable {
        public let levelUp: LevelProgress.LevelUp
        /// Moves learned on the way, in the order learned.
        public let newMoves: [String]

        public init(levelUp: LevelProgress.LevelUp, newMoves: [String]) {
            self.levelUp = levelUp
            self.newMoves = newMoves
        }
    }

    /// How many moves a Pokémon takes into battle.
    public static let maxCarriedMoves = 4

    /// Its level and total experience.
    public private(set) var progress: LevelProgress
    /// Every move it has learned, in the order learned.
    public private(set) var learnedMoves: [String]
    /// The up to four moves it takes into battle, in order; all learned.
    public private(set) var carriedMoves: [String]

    /// A Pokémon at the start of `level` that knows every move `learnset`
    /// teaches by then and carries the last four, like a wild one in the
    /// games.
    public init(level: Int, rate: GrowthRate, learnset: Learnset) {
        let learned = learnset.moves(upTo: level)
        self.progress = LevelProgress(level: level, rate: rate)
        self.learnedMoves = learned
        self.carriedMoves = Array(learned.suffix(Self.maxCarriedMoves))
    }

    /// A Pokémon as it was saved: `experience` in total on `rate`, with its
    /// moves.
    public init(rate: GrowthRate, experience: Int, learnedMoves: [String], carriedMoves: [String]) {
        var progress = LevelProgress(level: 1, rate: rate)
        progress.gain(experience - progress.experience)
        self.progress = progress
        self.learnedMoves = learnedMoves
        self.carriedMoves = carriedMoves
    }

    public var level: Int { progress.level }
    public var experience: Int { progress.experience }

    /// Adds `points` of experience. A level-up teaches it the moves
    /// `learnset` (its species') lists on the way. Returns what changed, or
    /// `nil` when the level stays.
    @discardableResult
    public mutating func gain(_ points: Int, learnset: Learnset) -> Growth? {
        guard let levelUp = progress.gain(points) else { return nil }
        let newMoves = learn(learnset.moves(learnedAfter: levelUp.from, upTo: levelUp.to))
        return Growth(levelUp: levelUp, newMoves: newMoves)
    }

    /// Evolves into a species with `learnset`, keeping its level,
    /// experience and moves, and learning the moves the new species knows
    /// by its level. Returns those moves.
    @discardableResult
    public mutating func evolve(learnset: Learnset) -> [String] {
        learn(learnset.moves(upTo: level))
    }

    /// Takes `moves` into battle: the first four that it has learned, in
    /// order, without repeats. Keeps the current ones if none are learned.
    public mutating func carry(_ moves: [String]) {
        var picked: [String] = []
        for move in moves where learnedMoves.contains(move) && !picked.contains(move) {
            picked.append(move)
        }
        guard !picked.isEmpty else { return }
        carriedMoves = Array(picked.prefix(Self.maxCarriedMoves))
    }
}

// MARK: - Private
private extension TrainedPokemon {
    /// Adds the moves it hasn't learned yet, and carries them while it
    /// carries fewer than four. Returns the ones that were new.
    mutating func learn(_ moves: [String]) -> [String] {
        let new = moves.filter { !learnedMoves.contains($0) }
        learnedMoves.append(contentsOf: new)
        for move in new where carriedMoves.count < Self.maxCarriedMoves {
            carriedMoves.append(move)
        }
        return new
    }
}
