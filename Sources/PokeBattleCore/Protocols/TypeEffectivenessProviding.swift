import Foundation

/// Provides type-effectiveness multipliers for damage calculation.
///
/// ``TypeChart`` is the standard implementation. The damage calculator and
/// the AI strategies are generic over this protocol so tests can supply a
/// small fixed chart. It requires `Sendable` so a chart can be shared with
/// AI work running off the main actor.
public protocol TypeEffectivenessProviding: Sendable {
    /// Combined multiplier for `attacking` type against all `defenders` types.
    func multiplier(attacking: String, defenders: [String]) -> Double
}
