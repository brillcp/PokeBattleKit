import Foundation

public extension BattleItem {
    /// What the item costs in a shop, in Poké Dollars, or `nil` for one no
    /// shop sells (Master Ball, Cherish Ball, Friend Ball).
    ///
    /// The prices are PokeAPI's own: the `cost` column of its
    /// `items.csv`. Its item endpoint no longer serves that field, and its
    /// newer per-game prices cover only a few items so far, so they're kept
    /// here for every item the engine supports.
    var price: Int? {
        Self.prices[name]
    }

    /// ``price`` for the supported item with this PokeAPI name.
    static func price(of name: String) -> Int? {
        prices[name]
    }
}

// MARK: - Private

private extension BattleItem {
    static let prices: [String: Int] = [
        "potion": 200,
        "oran-berry": 80,
        "sitrus-berry": 80,
        "berry-juice": 200,
        "sweet-heart": 3000,
        "fresh-water": 200,
        "soda-pop": 300,
        "super-potion": 700,
        "energy-powder": 500,
        "lemonade": 400,
        "moomoo-milk": 600,
        "hyper-potion": 1500,
        "energy-root": 1200,
        "max-potion": 2500,
        "full-restore": 3000,
        "revive": 2000,
        "max-revive": 4000,
        "antidote": 200,
        "pecha-berry": 80,
        "burn-heal": 200,
        "rawst-berry": 80,
        "ice-heal": 200,
        "aspear-berry": 80,
        "awakening": 200,
        "chesto-berry": 80,
        "paralyze-heal": 200,
        "cheri-berry": 80,
        "full-heal": 400,
        "heal-powder": 300,
        "lum-berry": 80,
        "lava-cookie": 350,
        "old-gateau": 350,
        "casteliacone": 350,
        "lumiose-galette": 350,
        "shalour-sable": 350,
        "big-malasada": 350,
        "pewter-crunchies": 250,
        "poke-ball": 200,
        "premier-ball": 20,
        "luxury-ball": 3000,
        "heal-ball": 300,
        "great-ball": 600,
        "ultra-ball": 800,
        "quick-ball": 1000,
        "timer-ball": 1000,
        "net-ball": 1000,
        "nest-ball": 1000,
        "dusk-ball": 1000,
        "repeat-ball": 1000,
        "x-attack": 1000,
        "x-defense": 2000,
        "x-sp-atk": 1000,
        "x-sp-def": 2000,
        "x-speed": 1000,
        "max-mushrooms": 6000,
        "x-accuracy": 1000,
        "rage-candy-bar": 350,
        "revival-herb": 2800,
        "max-honey": 4000,
        "sport-ball": 300,
        "dire-hit": 1000,
        "guard-spec": 1500,
        "ether": 1200,
        "max-ether": 2000,
        "elixir": 3000,
        "max-elixir": 4500,
        "leppa-berry": 80,
    ]
}
