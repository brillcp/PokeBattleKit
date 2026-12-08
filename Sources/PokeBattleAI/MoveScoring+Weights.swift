import PokeBattleCore

// MARK: - Weights

extension MoveScoring {
    /// Tunable weights collected in one place so the scoring functions
    /// read as descriptions, not magic constants. Additive weights are in
    /// HP-of-damage points; `...Mult` values multiply the score.
    public enum Weights {
        /// Sentinel for moves that can't work; far below any real score.
        public static let disallowed: Double = -100
        /// Bonus for a KO, scaled by the chance of getting it. Ending the
        /// fight is worth more than the HP it removes.
        public static let koBonus: Double = 40
        /// Bonus when two hits would KO, so the AI prefers attacks that
        /// set up a KO next turn.
        public static let twoHitKOBonus: Double = 10
        /// Mean of the engine's 85-100% damage roll.
        public static let averageRoll: Double = DamageCalculator.averageRoll
        /// Discount on value that only pays off over future turns, which
        /// may never come (crits, misses, a faster KO).
        public static let futureDiscount: Double = 0.75
        /// How many future actions count when pricing boosts, statuses and
        /// heals. Short fights mean long-term value is speculative.
        public static let horizon: Int = 2
        /// In-battle penalty per turn of the current streak of one move.
        public static let repeatPenalty: Double = 3
        /// Multiplier on a support move's in-battle score per non-attacking
        /// move the AI just used in a row.
        public static let supportStreakDecay: Double = 0.5
        public static let rechargeRecentMult: Double = 0.2
        public static let redundantStatusPenalty: Double = 25
    }
}
