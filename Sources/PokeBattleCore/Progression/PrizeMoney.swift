import Foundation

/// The money a player wins for beating a Pokémon, after the main games'
/// prize money: a fixed amount per level of the Pokémon beaten, so a
/// tougher battle pays more.
public enum PrizeMoney {
    /// Money per level of the Pokémon beaten. Tuned in play.
    public static let perLevel = 20

    /// The money for beating a Pokémon at `level`: 100 for a level 5 one.
    public static func forWin(over level: Int) -> Int {
        max(1, level) * perLevel
    }
}
