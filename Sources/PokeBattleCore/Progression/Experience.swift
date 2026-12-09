import Foundation

/// Experience for beating or catching a Pokémon, by the main games'
/// Generation V formula. A win against a higher level gives more than the
/// defeated species' base share; one against a far lower level gives
/// almost nothing.
public enum Experience {
    /// Experience the winner gains for defeating or catching a Pokémon.
    ///
    /// - Parameters:
    ///   - baseExperience: The defeated species' base experience
    ///     (PokeAPI's `pokemon.base_experience`, e.g. 50 for Pidgey).
    ///   - level: The defeated Pokémon's level.
    ///   - winnerLevel: The level of the Pokémon gaining the experience.
    ///   - multiplier: Scales the result, to tune how fast Pokémon level up;
    ///     1 is the games' own pace.
    public static func gained(
        baseExperience: Int,
        level: Int,
        winnerLevel: Int,
        multiplier: Double = 1
    ) -> Int {
        let defeated = Double(max(1, level))
        let winner = Double(max(1, winnerLevel))
        let share = Double(max(0, baseExperience)) * defeated / 5
        let scale = pow((2 * defeated + 10) / (defeated + winner + 10), 2.5)
        let points = (share * scale).rounded(.down) + 1
        return Int((points * max(0, multiplier)).rounded(.down))
    }
}
