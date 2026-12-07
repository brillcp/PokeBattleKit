import Foundation

/// What one side does in a round: use a move, or use an item from its bag.
///
/// Passed to ``BattleEngine/resolveRound(player:opponent:using:)``. An item
/// takes the turn and always happens before any move that round, whatever
/// the move's priority; when both sides use an item, the faster one goes
/// first.
public enum BattleAction<M: MoveData> {
    case move(M)
    case item(BattleItem)
}

extension BattleAction: Sendable where M: Sendable {}
