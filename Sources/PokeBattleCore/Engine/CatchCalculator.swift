import Foundation

/// The catch formula (Gen V+, as documented on Bulbapedia), without
/// critical captures.
///
/// 1. The modified catch rate
///    `X = (3 * maxHP - 2 * HP) * rate * ball / (3 * maxHP) * status`.
///    `rate` is the species' capture rate (3...255), `ball` the ball's
///    multiplier, and `status` 2.5 for sleep and freeze, 1.5 for paralysis,
///    burn and poison. HP counts as a share of the HP bar, so the battle's
///    bigger bars don't change the odds.
/// 2. At 255 or more the catch always succeeds. Otherwise four shake
///    checks each pass with chance `Y / 65536`, where
///    `Y = 65536 / (255 / X)^(3/16)`. The ball shakes once for each of the
///    first three that pass, and the catch succeeds when all four do.
public enum CatchCalculator {

    /// Chance in 0...1 that a throw catches `target`.
    public static func catchChance(
        ball: BattleItem.CatchBonus,
        thrower: Combatant,
        target: Combatant,
        encounter: WildEncounter
    ) -> Double {
        guard let rate = target.captureRate else { return 0 }
        let x = catchValue(
            rate: rate, maxHP: target.maxHP, currentHP: target.currentHP,
            ball: multiplier(ball, thrower: thrower, target: target, encounter: encounter),
            status: target.status
        )
        return pow(shakeChance(catchValue: x), 4)
    }

    /// The modified catch rate `X`; 255 or more always catches.
    public static func catchValue(rate: Int, maxHP: Int, currentHP: Int, ball: Double, status: Status) -> Double {
        guard ball.isFinite else { return .infinity }
        let maxHP = Double(max(1, maxHP))
        let hp = Double(max(0, min(currentHP, Int(maxHP))))
        return (3 * maxHP - 2 * hp) * Double(rate) * ball / (3 * maxHP) * statusMultiplier(status)
    }

    /// The chance one shake check passes.
    public static func shakeChance(catchValue x: Double) -> Double {
        guard x < 255 else { return 1 }
        guard x > 0 else { return 0 }
        let y = 65536 / pow(255 / x, 3.0 / 16.0)
        return min(1, y / 65536)
    }

    /// 2.5 for sleep and freeze, 1.5 for paralysis, burn and poison.
    public static func statusMultiplier(_ status: Status) -> Double {
        switch status {
        case .sleep, .freeze: 2.5
        case .paralysis, .burn, .poison: 1.5
        case .none: 1
        }
    }

    /// The ball's multiplier for this throw; `.infinity` always catches.
    /// `thrower.turnsActive` is the number of turns before this one.
    public static func multiplier(
        _ ball: BattleItem.CatchBonus,
        thrower: Combatant,
        target: Combatant,
        encounter: WildEncounter
    ) -> Double {
        switch ball {
        case .multiplier(let value):
            return value
        case .always:
            return .infinity
        case .quick:
            return thrower.turnsActive == 0 ? 5 : 1
        case .timer:
            return min(4, 1 + Double(thrower.turnsActive) * 1229 / 4096)
        case .net:
            return target.typeNames.contains { $0 == "water" || $0 == "bug" } ? 3.5 : 1
        case .nest:
            return target.level < 30 ? max(1, Double(41 - target.level) / 10) : 1
        case .dusk:
            return encounter.isNight ? 3 : 1
        case .repeatCatch:
            return encounter.caughtBefore ? 3.5 : 1
        }
    }
}

// MARK: - Internal

extension CatchCalculator {
    /// How many of the four shake checks pass, stopping at the first that
    /// fails; 4 means caught.
    static func rollChecks(catchValue x: Double, using generator: inout some RandomNumberGenerator) -> Int {
        let chance = shakeChance(catchValue: x)
        guard chance < 1 else { return 4 }
        var passed = 0
        while passed < 4, Double.random(in: 0..<1, using: &generator) < chance {
            passed += 1
        }
        return passed
    }
}
