import Foundation

/// A Pokémon's level and its total experience on its species' growth
/// rate.
public struct LevelProgress: Codable, Hashable, Sendable {
    /// Levels gained by one award of experience.
    public struct LevelUp: Hashable, Sendable {
        /// The level before.
        public let from: Int
        /// The level after; higher than ``from``.
        public let to: Int
    }

    public let rate: GrowthRate
    public private(set) var experience: Int
    public private(set) var level: Int

    /// A Pokémon at the start of `level`, with the experience that takes.
    public init(level: Int, rate: GrowthRate) {
        self.rate = rate
        self.level = min(GrowthRate.maxLevel, max(1, level))
        self.experience = rate.experience(forLevel: self.level)
    }

    /// How far it is from this level to the next, 0...1; 1 at the highest
    /// level.
    public var progressToNextLevel: Double {
        guard level < GrowthRate.maxLevel else { return 1 }
        let start = rate.experience(forLevel: level)
        let next = rate.experience(forLevel: level + 1)
        return Double(experience - start) / Double(max(1, next - start))
    }

    /// Experience still needed for the next level; 0 at the highest level.
    public var experienceToNextLevel: Int {
        guard level < GrowthRate.maxLevel else { return 0 }
        return rate.experience(forLevel: level + 1) - experience
    }

    /// Adds `points` of experience. Returns the levels gained, or `nil` when
    /// the level stays. Experience stops at the highest level's total.
    @discardableResult
    public mutating func gain(_ points: Int) -> LevelUp? {
        let cap = rate.experience(forLevel: GrowthRate.maxLevel)
        experience = min(cap, experience + max(0, points))
        let before = level
        level = rate.level(forExperience: experience)
        return level > before ? LevelUp(from: before, to: level) : nil
    }
}
