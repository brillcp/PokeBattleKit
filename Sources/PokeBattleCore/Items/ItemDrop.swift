import Foundation

/// An item a wild Pokémon can be holding, and how often, as PokeAPI lists
/// it (`pokemon.held_items`): a Light Ball on 5% of Pikachu, an Oran Berry
/// on 50%.
public struct HeldItem: Codable, Hashable, Sendable {
    /// The item's PokeAPI name.
    public let name: String
    /// The chance it's held, in percent.
    public let rarity: Int

    public init(name: String, rarity: Int) {
        self.name = name
        self.rarity = rarity
    }
}

/// What a beaten wild Pokémon leaves behind, as in the games: one roll
/// decides whether it was holding an item, and which. Each item takes its
/// share of the 100, in order, so at most one drops.
public enum ItemDrop {
    /// The item `roll` (0..<100) lands on among `heldItems`, or `nil` when
    /// it lands past them all.
    public static func drop(from heldItems: [HeldItem], roll: Int) -> String? {
        var threshold = 0
        for item in heldItems {
            threshold += max(0, item.rarity)
            if roll < threshold { return item.name }
        }
        return nil
    }

    /// A random roll for `heldItems`; see ``drop(from:roll:)``.
    public static func roll(from heldItems: [HeldItem], using generator: inout some RandomNumberGenerator) -> String? {
        guard !heldItems.isEmpty else { return nil }
        return drop(from: heldItems, roll: Int.random(in: 0..<100, using: &generator))
    }

    /// A random roll for `heldItems` with the system generator.
    public static func roll(from heldItems: [HeldItem]) -> String? {
        var generator = SystemRandomNumberGenerator()
        return roll(from: heldItems, using: &generator)
    }
}
