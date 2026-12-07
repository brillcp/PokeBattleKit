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
    /// How many items each side may use this battle; `nil` for no limit.
    /// Usually ``BattleRules/itemsPerBattle``.
    public var itemUseLimit: Int?
    /// Items each side has used so far.
    public var playerItemsUsed = 0
    public var opponentItemsUsed = 0
    /// Internal so hosts can't bypass the engine's phase rules. Hosts learn
    /// that the battle is over from ``Event/ended(winner:)``.
    var phase: Phase = .selectingMove

    public init(
        player: Combatant,
        opponent: Combatant,
        playerBag: BattleBag = .empty,
        opponentBag: BattleBag = .empty,
        itemUseLimit: Int? = nil
    ) {
        self.player = player
        self.opponent = opponent
        self.playerBag = playerBag
        self.opponentBag = opponentBag
        self.itemUseLimit = itemUseLimit
    }

    /// The bag of `side`.
    public func bag(for side: Side) -> BattleBag {
        side == .player ? playerBag : opponentBag
    }

    /// Items `side` has used so far.
    public func itemsUsed(by side: Side) -> Int {
        side == .player ? playerItemsUsed : opponentItemsUsed
    }

    /// How many more items `side` may use; `nil` with no limit.
    public func itemUsesLeft(for side: Side) -> Int? {
        itemUseLimit.map { max(0, $0 - itemsUsed(by: side)) }
    }

    /// Whether `side` can use any item at all right now: it carries one,
    /// hasn't reached the limit, and isn't due to recharge.
    public func canUseItems(_ side: Side) -> Bool {
        let combatant = side == .player ? player : opponent
        return !bag(for: side).isEmpty && itemUsesLeft(for: side) != 0 && !combatant.mustRecharge
    }
}
