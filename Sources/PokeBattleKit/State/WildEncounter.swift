import Foundation

/// Marks a battle as one against a wild Pokémon, which the player can
/// catch with Poké Balls, and carries what some balls depend on. Set it on
/// ``BattleState/wild``; battles between two trainers (or devices) leave
/// it `nil`.
public struct WildEncounter: Sendable, Hashable, Codable {
    /// Whether it's night, for the Dusk Ball.
    public var isNight: Bool
    /// Whether the player has caught this species before, for the Repeat
    /// Ball.
    public var caughtBefore: Bool

    public init(isNight: Bool = false, caughtBefore: Bool = false) {
        self.isNight = isNight
        self.caughtBefore = caughtBefore
    }
}
