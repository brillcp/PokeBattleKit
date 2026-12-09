import Foundation

/// How fast a species levels up: one of the main games' six experience
/// curves, named as PokeAPI names them (`pokemon-species.growth_rate`).
/// Every species in an evolution line shares its curve.
public enum GrowthRate: String, Codable, Hashable, Sendable, CaseIterable {
    case fast
    /// "Medium fast" in the games.
    case medium
    case mediumSlow = "medium-slow"
    case slow
    /// "Erratic" in the games: slow early, very fast late.
    case erratic = "slow-then-very-fast"
    /// "Fluctuating" in the games: fast early, very slow late.
    case fluctuating = "fast-then-very-slow"

    /// The highest level a Pokémon can reach.
    public static let maxLevel = 100

    /// Total experience a Pokémon on this curve has at the start of
    /// `level` (clamped to 1...``maxLevel``); 0 at level 1.
    public func experience(forLevel level: Int) -> Int {
        let n = min(Self.maxLevel, max(1, level))
        guard n > 1 else { return 0 }
        let cube = n * n * n
        // Whole-number arithmetic, rounding down like the games.
        let total = switch self {
        case .fast:
            4 * cube / 5
        case .medium:
            cube
        case .mediumSlow:
            6 * cube / 5 - 15 * n * n + 100 * n - 140
        case .slow:
            5 * cube / 4
        case .erratic:
            switch n {
            case ..<50: cube * (100 - n) / 50
            case ..<68: cube * (150 - n) / 100
            case ..<98: cube * ((1911 - 10 * n) / 3) / 500
            default: cube * (160 - n) / 100
            }
        case .fluctuating:
            switch n {
            case ..<15: cube * ((n + 1) / 3 + 24) / 50
            case ..<36: cube * (n + 14) / 50
            default: cube * (n / 2 + 32) / 50
            }
        }
        return max(0, total)
    }

    /// The level a Pokémon on this curve is at with `experience` in total.
    public func level(forExperience experience: Int) -> Int {
        var level = 1
        while level < Self.maxLevel, self.experience(forLevel: level + 1) <= experience {
            level += 1
        }
        return level
    }
}
