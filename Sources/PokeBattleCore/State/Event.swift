import Foundation

/// Discrete event emitted during a turn for sequential animation playback.
///
/// ``BattleEngine/resolveRound(player:opponent:)`` returns the
/// round's events in the order they happened. The engine has already applied
/// all of them to its ``BattleEngine/state`` by the time you receive them, so
/// a UI typically walks the list one event at a time, animating each (HP bar
/// drain, message text, faint) and tracking displayed HP itself, then syncs
/// to the final state. The `Side` in each case is the combatant the event
/// happens *to*: for ``damaged(_:amount:effectiveness:crit:)`` that's the
/// target, for ``used(_:moveName:)`` the user.
///
/// `Codable` with a flat `"type"` discriminator (e.g.
/// `{"type":"damaged","side":"opponent","amount":42,...}`) so event logs can
/// be stored or sent to another process.
public enum Event: Sendable, Codable {
    /// A side starts its action. Always the first event of a move action,
    /// even when the move then fails.
    case used(Side, moveName: String)
    /// `side`'s trainer used `itemName` (its PokeAPI name) from the bag: the
    /// first event of an item action. Followed by the item's effects
    /// (``healed(_:amount:)``, ``statusCured(_:_:)``,
    /// ``statChanged(_:stat:delta:)``), or by ``failed(_:)`` when it had
    /// none.
    case usedItem(Side, itemName: String)
    /// An item cured `side` of `status`.
    case statusCured(Side, Status)
    /// The Poké Ball thrown at `side` shook `count` times (0-3). Follows
    /// ``usedItem(_:itemName:)`` (whose side is the thrower), and is
    /// followed by ``caught(_:)`` or ``brokeFree(_:)``.
    case ballShook(Side, count: Int)
    /// `side` was caught. Followed only by ``ended(winner:)``, a win for
    /// the thrower.
    case caught(Side)
    /// `side` broke out of the ball.
    case brokeFree(Side)
    case missed(Side)
    /// HP lost by `side`. `effectiveness` is the type multiplier (use
    /// it for "super effective" messages). An `amount` and
    /// `effectiveness` of 0 means the move had no effect.
    case damaged(Side, amount: Int, effectiveness: Double, crit: Bool)
    case statusApplied(Side, Status)
    /// End-of-round burn or poison damage.
    case statusTick(Side, Status, amount: Int)
    /// A stat stage change; `stat` is the PokeAPI stat name (including
    /// "accuracy" and "evasion") and `delta` the change made, which is less
    /// than the move's when it reached +/-6.
    case statChanged(Side, stat: String, delta: Int)
    /// A status move couldn't change `side`'s `stat` because it's already
    /// at +6 (`rising`) or -6: "won't go any higher" or "any lower".
    case statAtLimit(Side, stat: String, rising: Bool)
    /// `side`'s move took one PP from `moveName` (its PokeAPI name). Not a
    /// result to show; it keeps a follower's PP in step (see
    /// ``BattleState/apply(_:)``).
    case ppSpent(Side, moveName: String)
    /// An item restored `amount` PP to `side`'s `moveName`.
    case ppRestored(Side, moveName: String, amount: Int)
    /// Dire Hit: `side`'s critical-hit stage rose ("is getting pumped").
    case gettingPumped(Side)
    /// Guard Spec: `side` is shrouded in Mist, so the opponent can't lower
    /// its stats for five turns.
    case mistStarted(Side)
    /// The Mist kept `side`'s stats from being lowered.
    case protectedByMist(Side)
    /// `side`'s Mist wore off at the end of the round.
    case mistEnded(Side)
    case healed(Side, amount: Int)
    /// Damage the attacker takes from its own move (negative drain).
    case recoil(Side, amount: Int)
    /// The side spent its action recharging after a move like Hyper Beam.
    /// Follows ``used(_:moveName:)``, or stands alone when an item was
    /// chosen for the recharge turn (the item isn't used).
    case recharging(Side)
    case wokeUp(Side)
    case fastAsleep(Side)
    /// `side` is frozen and can't move this turn.
    case frozenSolid(Side)
    /// `side` thawed out (by chance at the start of its turn, or when hit
    /// by a Fire-type move).
    case thawed(Side)
    case fullyParalyzed(Side)
    /// Focus Punch failed because its user was hit first.
    case lostFocus(Side)
    /// `side` flinched and lost its action. Not preceded by a
    /// ``used(_:moveName:)``, because the move is never used.
    case flinched(Side)
    /// `side`'s move failed: Fake Out after the first turn, or Dream Eater
    /// against a target that isn't asleep. After ``usedItem(_:itemName:)``,
    /// the item had no effect; on its own, the item wasn't in the bag.
    case failed(Side)
    /// A multi-hit move hit `side` `count` times. Follows that move's single
    /// ``damaged(_:amount:effectiveness:crit:)`` event, which carries the
    /// total damage of all hits.
    case hitCount(Side, count: Int)
    /// Emitted right before ``ended(winner:)``, unless the battle ended
    /// with a catch (``caught(_:)``).
    case fainted(Side)
    /// The battle is over; always the last event. The engine always reports
    /// a winner; `nil` is available to hosts that model draws or forfeits.
    case ended(winner: Side?)

    // MARK: - Sides

    /// The combatant the event happens to (see ``Event``); `nil` for
    /// ``ended(winner:)``, which is about the battle rather than a side.
    public var side: Side? {
        switch self {
        case .used(let side, _),
             .usedItem(let side, _),
             .statusCured(let side, _),
             .ballShook(let side, _),
             .caught(let side),
             .brokeFree(let side),
             .missed(let side),
             .damaged(let side, _, _, _),
             .statusApplied(let side, _),
             .statusTick(let side, _, _),
             .statChanged(let side, _, _),
             .statAtLimit(let side, _, _),
             .ppSpent(let side, _),
             .ppRestored(let side, _, _),
             .gettingPumped(let side),
             .mistStarted(let side),
             .protectedByMist(let side),
             .mistEnded(let side),
             .healed(let side, _),
             .recoil(let side, _),
             .recharging(let side),
             .wokeUp(let side),
             .fastAsleep(let side),
             .frozenSolid(let side),
             .thawed(let side),
             .fullyParalyzed(let side),
             .lostFocus(let side),
             .flinched(let side),
             .failed(let side),
             .hitCount(let side, _),
             .fainted(let side):
            side
        case .ended:
            nil
        }
    }

    /// The same event with every ``Side`` in it (including the winner)
    /// replaced by `transform`'s result, the rest unchanged.
    public func mapSides(_ transform: (Side) -> Side) -> Event {
        switch self {
        case .used(let side, let moveName): .used(transform(side), moveName: moveName)
        case .usedItem(let side, let itemName): .usedItem(transform(side), itemName: itemName)
        case .statusCured(let side, let status): .statusCured(transform(side), status)
        case .ballShook(let side, let count): .ballShook(transform(side), count: count)
        case .caught(let side): .caught(transform(side))
        case .brokeFree(let side): .brokeFree(transform(side))
        case .missed(let side): .missed(transform(side))
        case .damaged(let side, let amount, let effectiveness, let crit): .damaged(transform(side), amount: amount, effectiveness: effectiveness, crit: crit)
        case .statusApplied(let side, let status): .statusApplied(transform(side), status)
        case .statusTick(let side, let status, let amount): .statusTick(transform(side), status, amount: amount)
        case .statChanged(let side, let stat, let delta): .statChanged(transform(side), stat: stat, delta: delta)
        case .statAtLimit(let side, let stat, let rising): .statAtLimit(transform(side), stat: stat, rising: rising)
        case .ppSpent(let side, let moveName): .ppSpent(transform(side), moveName: moveName)
        case .ppRestored(let side, let moveName, let amount): .ppRestored(transform(side), moveName: moveName, amount: amount)
        case .gettingPumped(let side): .gettingPumped(transform(side))
        case .mistStarted(let side): .mistStarted(transform(side))
        case .protectedByMist(let side): .protectedByMist(transform(side))
        case .mistEnded(let side): .mistEnded(transform(side))
        case .healed(let side, let amount): .healed(transform(side), amount: amount)
        case .recoil(let side, let amount): .recoil(transform(side), amount: amount)
        case .recharging(let side): .recharging(transform(side))
        case .wokeUp(let side): .wokeUp(transform(side))
        case .fastAsleep(let side): .fastAsleep(transform(side))
        case .frozenSolid(let side): .frozenSolid(transform(side))
        case .thawed(let side): .thawed(transform(side))
        case .fullyParalyzed(let side): .fullyParalyzed(transform(side))
        case .lostFocus(let side): .lostFocus(transform(side))
        case .flinched(let side): .flinched(transform(side))
        case .failed(let side): .failed(transform(side))
        case .hitCount(let side, let count): .hitCount(transform(side), count: count)
        case .fainted(let side): .fainted(transform(side))
        case .ended(let winner): .ended(winner: winner.map(transform))
        }
    }

    /// Whether the event is something that happened to show the player,
    /// rather than bookkeeping: everything but ``ppSpent(_:moveName:)``.
    public var isResult: Bool {
        if case .ppSpent = self { return false }
        return true
    }

    /// The same event seen from the other side: every ``Side`` flipped, the
    /// rest unchanged. For networked battles, where one device resolves
    /// rounds from its own perspective and the other plays them mirrored so
    /// its own combatant is always ``Side/player``.
    public var mirrored: Event {
        mapSides(\.opposite)
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case type, side, moveName, itemName, amount, effectiveness, crit, status, stat, delta, winner, count, rising
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        if type == "ended" {
            self = .ended(winner: try c.decodeIfPresent(Side.self, forKey: .winner))
            return
        }
        let side = try c.decode(Side.self, forKey: .side)
        switch type {
        case "used":
            self = .used(side, moveName: try c.decode(String.self, forKey: .moveName))
        case "usedItem":
            self = .usedItem(side, itemName: try c.decode(String.self, forKey: .itemName))
        case "statusCured":
            self = .statusCured(side, try c.decode(Status.self, forKey: .status))
        case "ballShook":
            self = .ballShook(side, count: try c.decode(Int.self, forKey: .count))
        case "caught": self = .caught(side)
        case "brokeFree": self = .brokeFree(side)
        case "missed": self = .missed(side)
        case "damaged":
            self = .damaged(side, amount: try c.decode(Int.self, forKey: .amount), effectiveness: try c.decode(Double.self, forKey: .effectiveness), crit: try c.decode(Bool.self, forKey: .crit))
        case "statusApplied":
            self = .statusApplied(side, try c.decode(Status.self, forKey: .status))
        case "statusTick":
            self = .statusTick(side, try c.decode(Status.self, forKey: .status), amount: try c.decode(Int.self, forKey: .amount))
        case "statChanged":
            self = .statChanged(side, stat: try c.decode(String.self, forKey: .stat), delta: try c.decode(Int.self, forKey: .delta))
        case "statAtLimit":
            self = .statAtLimit(side, stat: try c.decode(String.self, forKey: .stat), rising: try c.decode(Bool.self, forKey: .rising))
        case "ppSpent":
            self = .ppSpent(side, moveName: try c.decode(String.self, forKey: .moveName))
        case "ppRestored":
            self = .ppRestored(side, moveName: try c.decode(String.self, forKey: .moveName), amount: try c.decode(Int.self, forKey: .amount))
        case "gettingPumped": self = .gettingPumped(side)
        case "mistStarted": self = .mistStarted(side)
        case "protectedByMist": self = .protectedByMist(side)
        case "mistEnded": self = .mistEnded(side)
        case "healed":
            self = .healed(side, amount: try c.decode(Int.self, forKey: .amount))
        case "recoil":
            self = .recoil(side, amount: try c.decode(Int.self, forKey: .amount))
        case "recharging": self = .recharging(side)
        case "wokeUp": self = .wokeUp(side)
        case "fastAsleep": self = .fastAsleep(side)
        case "frozenSolid": self = .frozenSolid(side)
        case "thawed": self = .thawed(side)
        case "fullyParalyzed": self = .fullyParalyzed(side)
        case "lostFocus": self = .lostFocus(side)
        case "flinched": self = .flinched(side)
        case "failed": self = .failed(side)
        case "hitCount":
            self = .hitCount(side, count: try c.decode(Int.self, forKey: .count))
        case "fainted": self = .fainted(side)
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown event type: \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(side, forKey: .side)
        switch self {
        case .used(_, let moveName):
            try c.encode("used", forKey: .type)
            try c.encode(moveName, forKey: .moveName)
        case .usedItem(_, let itemName):
            try c.encode("usedItem", forKey: .type)
            try c.encode(itemName, forKey: .itemName)
        case .statusCured(_, let status):
            try c.encode("statusCured", forKey: .type)
            try c.encode(status, forKey: .status)
        case .ballShook(_, let count):
            try c.encode("ballShook", forKey: .type)
            try c.encode(count, forKey: .count)
        case .caught:
            try c.encode("caught", forKey: .type)
        case .brokeFree:
            try c.encode("brokeFree", forKey: .type)
        case .missed:
            try c.encode("missed", forKey: .type)
        case .damaged(_, let amount, let effectiveness, let crit):
            try c.encode("damaged", forKey: .type)
            try c.encode(amount, forKey: .amount)
            try c.encode(effectiveness, forKey: .effectiveness)
            try c.encode(crit, forKey: .crit)
        case .statusApplied(_, let status):
            try c.encode("statusApplied", forKey: .type)
            try c.encode(status, forKey: .status)
        case .statusTick(_, let status, let amount):
            try c.encode("statusTick", forKey: .type)
            try c.encode(status, forKey: .status)
            try c.encode(amount, forKey: .amount)
        case .statChanged(_, let stat, let delta):
            try c.encode("statChanged", forKey: .type)
            try c.encode(stat, forKey: .stat)
            try c.encode(delta, forKey: .delta)
        case .statAtLimit(_, let stat, let rising):
            try c.encode("statAtLimit", forKey: .type)
            try c.encode(stat, forKey: .stat)
            try c.encode(rising, forKey: .rising)
        case .ppSpent(_, let moveName):
            try c.encode("ppSpent", forKey: .type)
            try c.encode(moveName, forKey: .moveName)
        case .ppRestored(_, let moveName, let amount):
            try c.encode("ppRestored", forKey: .type)
            try c.encode(moveName, forKey: .moveName)
            try c.encode(amount, forKey: .amount)
        case .gettingPumped:
            try c.encode("gettingPumped", forKey: .type)
        case .mistStarted:
            try c.encode("mistStarted", forKey: .type)
        case .protectedByMist:
            try c.encode("protectedByMist", forKey: .type)
        case .mistEnded:
            try c.encode("mistEnded", forKey: .type)
        case .healed(_, let amount):
            try c.encode("healed", forKey: .type)
            try c.encode(amount, forKey: .amount)
        case .recoil(_, let amount):
            try c.encode("recoil", forKey: .type)
            try c.encode(amount, forKey: .amount)
        case .recharging:
            try c.encode("recharging", forKey: .type)
        case .wokeUp:
            try c.encode("wokeUp", forKey: .type)
        case .fastAsleep:
            try c.encode("fastAsleep", forKey: .type)
        case .frozenSolid:
            try c.encode("frozenSolid", forKey: .type)
        case .thawed:
            try c.encode("thawed", forKey: .type)
        case .fullyParalyzed:
            try c.encode("fullyParalyzed", forKey: .type)
        case .lostFocus:
            try c.encode("lostFocus", forKey: .type)
        case .flinched:
            try c.encode("flinched", forKey: .type)
        case .failed:
            try c.encode("failed", forKey: .type)
        case .hitCount(_, let count):
            try c.encode("hitCount", forKey: .type)
            try c.encode(count, forKey: .count)
        case .fainted:
            try c.encode("fainted", forKey: .type)
        case .ended(let winner):
            try c.encode("ended", forKey: .type)
            try c.encodeIfPresent(winner, forKey: .winner)
        }
    }
}
