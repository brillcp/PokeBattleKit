import Foundation

/// Immutable, Sendable value copy of a move for use inside the engine.
///
/// ``MoveData`` isn't `Sendable` (so app-side model classes can conform),
/// which means an arbitrary conformer can't safely be stored in a
/// ``Combatant`` or cross into a background AI task. Snapshotting with
/// ``init(from:)`` copies every field into a plain struct that can. Derived
/// values such as ``isRechargeMove`` are captured as they were at copy time.
public struct MoveSnapshot: MoveData, Codable, Hashable, Sendable {
    public let name: String
    public let displayName: String
    public let power: Int?
    public let accuracy: Int?
    public let priority: Int
    public let damageClass: String
    public let typeName: String
    public let ailment: String
    public let ailmentChance: Int
    public let drain: Int
    public let healing: Int
    public let effectChance: Int?
    public let statChangeNames: [String]
    public let statChangeDeltas: [Int]
    public let isRechargeMove: Bool
    public let hasSelfDebuff: Bool
    public let statChangeTarget: StatChangeTarget?
    public let minHits: Int?
    public let maxHits: Int?
    public let critRate: Int
    public let flinchChance: Int
    public let pp: Int?

    public init(
        name: String,
        displayName: String,
        power: Int?,
        accuracy: Int?,
        priority: Int,
        damageClass: String,
        typeName: String,
        ailment: String,
        ailmentChance: Int,
        drain: Int,
        healing: Int,
        effectChance: Int?,
        statChangeNames: [String],
        statChangeDeltas: [Int],
        isRechargeMove: Bool,
        hasSelfDebuff: Bool,
        statChangeTarget: StatChangeTarget? = nil,
        minHits: Int? = nil,
        maxHits: Int? = nil,
        critRate: Int = 0,
        flinchChance: Int = 0,
        pp: Int? = nil
    ) {
        self.name = name
        self.displayName = displayName
        self.power = power
        self.accuracy = accuracy
        self.priority = priority
        self.damageClass = damageClass
        self.typeName = typeName
        self.ailment = ailment
        self.ailmentChance = ailmentChance
        self.drain = drain
        self.healing = healing
        self.effectChance = effectChance
        self.statChangeNames = statChangeNames
        self.statChangeDeltas = statChangeDeltas
        self.isRechargeMove = isRechargeMove
        self.hasSelfDebuff = hasSelfDebuff
        self.statChangeTarget = statChangeTarget
        self.minHits = minHits
        self.maxHits = maxHits
        self.critRate = critRate
        self.flinchChance = flinchChance
        self.pp = pp
    }

    /// Build a snapshot from any `MoveData` conformer.
    public init(from source: some MoveData) {
        self.name = source.name
        self.displayName = source.displayName
        self.power = source.power
        self.accuracy = source.accuracy
        self.priority = source.priority
        self.damageClass = source.damageClass
        self.typeName = source.typeName
        self.ailment = source.ailment
        self.ailmentChance = source.ailmentChance
        self.drain = source.drain
        self.healing = source.healing
        self.effectChance = source.effectChance
        self.statChangeNames = source.statChangeNames
        self.statChangeDeltas = source.statChangeDeltas
        self.isRechargeMove = source.isRechargeMove
        self.hasSelfDebuff = source.hasSelfDebuff
        self.statChangeTarget = source.statChangeTarget
        self.minHits = source.minHits
        self.maxHits = source.maxHits
        self.critRate = source.critRate
        self.flinchChance = source.flinchChance
        self.pp = source.pp
    }
}

public extension MoveSnapshot {
    /// Struggle, what a Pokémon uses once every move it carries is out of
    /// PP, as in the games: 50 power, never misses, typeless (see
    /// ``SpeciesMoveRules``), and costs the user a quarter of its max HP.
    /// It has no PP of its own.
    static let struggle = MoveSnapshot(
        name: "struggle", displayName: "Struggle", power: 50, accuracy: nil, priority: 0,
        damageClass: "physical", typeName: "normal", ailment: "none", ailmentChance: 0, drain: 0, healing: -25,
        effectChance: nil, statChangeNames: [], statChangeDeltas: [], isRechargeMove: false, hasSelfDebuff: false
    )
}
