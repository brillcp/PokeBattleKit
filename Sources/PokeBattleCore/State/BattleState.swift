import Foundation

/// Snapshot of an in-flight battle. Mutated by
/// ``BattleEngine/resolveRound(player:opponent:using:)`` once per turn.
///
/// A plain value: copies are independent, and it's `Sendable`, so it can be
/// handed to an AI running on another actor without sharing mutable state.
/// A new state always starts in the move-selection phase.
public struct BattleState: Sendable {
    public var player: Combatant
    public var opponent: Combatant
    /// The items each side carries this battle. The engine takes an item
    /// out when it's used.
    public var playerBag: BattleBag
    public var opponentBag: BattleBag
    /// The rules the battle is played by. The combatants were built with
    /// them too (level, HP); the state applies the rest, like
    /// ``BattleRules/itemsPerBattle``.
    public var rules: BattleRules
    /// Items each side has used so far. Poké Balls don't count.
    public var playerItemsUsed = 0
    public var opponentItemsUsed = 0
    /// Set when the opponent is a wild Pokémon the player can catch.
    public var wild: WildEncounter?
    /// Internal so hosts can't bypass the engine's phase rules. Hosts learn
    /// that the battle is over from ``Event/ended(winner:)``.
    var phase: Phase = .selectingMove

    public init(
        player: Combatant,
        opponent: Combatant,
        playerBag: BattleBag = .empty,
        opponentBag: BattleBag = .empty,
        rules: BattleRules = .standard,
        wild: WildEncounter? = nil
    ) {
        self.player = player
        self.opponent = opponent
        self.playerBag = playerBag
        self.opponentBag = opponentBag
        self.rules = rules
        self.wild = wild
    }

    /// The bag of `side`.
    public func bag(for side: Side) -> BattleBag {
        side == .player ? playerBag : opponentBag
    }

    /// How many items each side may use this battle; `nil` for no limit.
    /// ``BattleRules/itemsPerBattle``.
    public var itemUseLimit: Int? { rules.itemsPerBattle }

    /// Items `side` has used so far.
    public func itemsUsed(by side: Side) -> Int {
        side == .player ? playerItemsUsed : opponentItemsUsed
    }

    /// How many more items `side` may use; `nil` with no limit.
    public func itemUsesLeft(for side: Side) -> Int? {
        itemUseLimit.map { max(0, $0 - itemsUsed(by: side)) }
    }

    /// The combatant on `side`.
    public func combatant(_ side: Side) -> Combatant {
        side == .player ? player : opponent
    }

    /// Whether `side` has an item it could use right now (see
    /// ``canUse(_:by:)``).
    public func canUseItems(_ side: Side) -> Bool {
        bag(for: side).items.contains { canUse($0, by: side) }
    }

    /// Whether `side` may use items this turn at all, whatever is in its
    /// bag: it isn't due to recharge, and it has item uses left or a wild
    /// opponent to throw a Poké Ball at (balls don't count toward the
    /// limit). For a bag button that stays open to browse.
    public func mayUseItems(_ side: Side) -> Bool {
        !combatant(side).mustRecharge && (itemUsesLeft(for: side) != 0 || canCatch(by: side))
    }

    /// The one rule for whether `side` can use `item` right now, followed by
    /// the engine, the AI and the UI: it has one, isn't due to recharge,
    /// and the item would do something. For an item on the user's own
    /// Pokémon that means uses left (``itemUseLimit``) and an effect
    /// (``BattleItem/hasEffect(on:moveName:)``; for an item used on one
    /// move, on `moveName`, or on any move before one is picked); for a
    /// Poké Ball, a catchable opponent (``canCatch(by:)``), with no limit.
    public func canUse(_ item: BattleItem, by side: Side, moveName: String? = nil) -> Bool {
        let user = combatant(side)
        guard bag(for: side).count(of: item.name) > 0, !user.mustRecharge else { return false }
        switch item.target {
        case .opponent:
            return item.isPokeBall && canCatch(by: side)
        case .user:
            return itemUsesLeft(for: side) != 0 && item.hasEffect(on: user, moveName: moveName)
        }
    }

    /// Whether `side` can throw a Poké Ball: only the player, only in a
    /// wild battle, and only at a species that can be caught.
    public func canCatch(by side: Side) -> Bool {
        side == .player && wild != nil && opponent.captureRate != nil && !opponent.isFainted
    }
}
