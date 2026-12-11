import Foundation

/// The games' valuables: worth nothing in battle, only money. A shop buys
/// one for half its price and never sells them. Wild Pokémon hold some
/// (a Pearl on Shellder, Stardust on Staryu), so they can drop.
///
/// The prices are PokeAPI's own: the `cost` column of its `items.csv`.
public enum Treasure {
    /// Every treasure's PokeAPI name, cheapest first.
    public static let names: [String] = prices.map(\.name)

    /// What `name` is worth, or `nil` if it isn't a treasure.
    public static func price(of name: String) -> Int? {
        prices.first { $0.name == name }?.price
    }
}

// MARK: - Private

private extension Treasure {
    static let prices: [(name: String, price: Int)] = [
        ("tiny-mushroom", 500),
        ("pearl", 2000),
        ("stardust", 3000),
        ("big-mushroom", 5000),
        ("rare-bone", 5000),
        ("big-pearl", 8000),
        ("nugget", 10000),
        ("star-piece", 12000),
        ("balm-mushroom", 15000),
        ("pearl-string", 20000),
        ("comet-shard", 25000),
        ("big-nugget", 40000),
        ("relic-gold", 60000),
    ]
}
