import Foundation

/// What one side does in a round: use a move, or use an item from its bag.
///
/// Passed to ``BattleEngine/resolveRound(player:opponent:using:)``. An item
/// takes the turn and always happens before any move that round, whatever
/// the move's priority; when both sides use an item, the faster one goes
/// first.
public enum BattleAction<M: MoveData> {
    case move(M)
    /// An item from the bag. `moveName` is the move it's used on, for an
    /// item that restores one move's PP (``BattleItem/targetsMove``).
    case item(BattleItem, moveName: String? = nil)
}

extension BattleAction: Sendable where M: Sendable {}
