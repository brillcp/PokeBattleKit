# PokeBattleKit

A standalone Swift package for simulating Pokemon battles, powered by [PokeAPI](https://pokeapi.co).
Used in [PokedexUI](https://github.com/brillcp/pokedexui). Written by [Viktor Gidlöf](https://viktorgidlof.com)

## Features

- **Type chart**: full Gen I-VIII effectiveness matchups via `TypeChart` (conforms to `TypeEffectivenessProviding`)
- **Main-series stats**: combatants use the main-series stat formulas with perfect IVs, no EVs and a neutral nature, at `BattleRules.level` (50 by default). The AI opponent's level varies with the `Difficulty` (see [AI strategies](#ai-strategies))
- **Battle bulk**: max HP is scaled so a reference attack takes `BattleRules.referenceHitsToKO` hits (12 by default, about 4x real-game HP) while each hit stays real-game size, so a one-on-one fight without switching lasts several turns instead of one or two. Healing, Rest, and burn and poison damage use the real HP (`baseMaxHP`), so they keep their real-game size relative to attacks. Use `BattleRules.realGameHP` for real-game HP
- **Damage calculator**: Gen-V+ formula with STAB, uncapped type effectiveness (4x weaknesses hit 4x), crits that ignore unfavourable stat stages at the games' crit stages (1 in 24, 1 in 8, 1 in 2, always: raised by high-crit moves and Dire Hit), burn penalty, stat stages, and multi-hit moves (`DamageCalculator`)
- **Battle engine**: turn-based 1v1 combat with move priority and stage-adjusted speed, stat stages (with "won't go any higher/lower" at ±6), accuracy and evasion stages with the games' hit chance (`BattleEngine.hitChance(of:attacker:defender:)`: Sand Attack, Double Team), PP (each use spends one, a miss too; a move out of PP becomes Struggle), Mist from Guard Spec, flinching, status effects (paralysis, burn, poison, Toxic's escalating poison, sleep for 1-3 turns) with type immunities (Electric can't be paralyzed, Fire can't be burned, Poison/Steel can't be poisoned, Thunder Wave fails on Ground), 2-5 hit moves, Fake Out on the first turn only, recharge, and faint detection (`BattleEngine`)
- **Move classification**: recharge, self-debuff, charging, self-KO, first-turn-only and unsupported move sets (`MoveClassification`). `MoveData.isBattleReady` drops moves the engine can't model faithfully (confusion-only, Leech Seed, trapping, Belly Drum, ...)
- **Situational power** (`DamageCalculator.power(of:attacker:defender:context:)`): Return/Frustration, weight-based (Low Kick, Heavy Slam), HP-based (Reversal, Crush Grip), Speed-based (Gyro Ball, Electro Ball), stage-based (Stored Power, Punishment), conditional doubling (Facade, Hex, Venoshock, Brine, Acrobatics, Avalanche, Payback, Bolt Beak, Assurance), fixed damage (Seismic Toss, Night Shade, Super Fang, Endeavor), and stat swaps (Foul Play, Body Press, Psyshock)
- **Freeze**: 20% thaw chance per turn, thawed by Fire attacks, Ice types immune
- **Every Pokémon can battle**: forms with tiny PokeAPI learnsets use their base species' (`PokemonForms`), and `LoadoutStrategy.withFallbackAttack` adds Struggle (typeless, quarter-HP recoil) when nothing else can attack
- **Species-specific moves**: `SpeciesMoveRules` resolves moves that depend on their user before the engine or AI uses them: Ivy Cudgel takes Ogerpon's mask type, Raging Bull the Paldean Tauros breed type, Aura Wheel Morpeko's mode, Revelation Dance/Judgment/Multi-Attack the user's type, and Tera Blast only lowers its user's stats for Stellar Terapagos
- **Data-driven stat changes**: who a move's stat changes hit comes from PokeAPI's move `target` and `meta.category`, so Close Combat lowers its user's defences and Crunch the target's
- **AI strategies**: scoring, heuristic picking, and post-pick corrections for three decisions, all with a `Difficulty` (`.easy`, `.fair` (default), `.hard`):
  - `MoveScoring` + `MoveStrategy`: in-battle move selection that values every move in HP of damage, including boosts, statuses and heals, and is aware of KO and speed threats
  - `LoadoutStrategy`: role-based 4-move loadouts (two attack types, then status/boost/heal or coverage), shortlisting, filling, and an easy-mode handicap
  - `MatchmakingStrategy` + `Candidate`: fair matchups by simulated strength (`PokemonStrength`) and type matchup, and a weighted random pick favouring tense matchups. Fairness is symmetric, so it picks an opponent for a player or a player for an opponent
- **Strength ratings** (`PokemonStrength`): an Elo-style rating for every Pokémon from simulated battles under these rules (shipped as `strength-ratings.json`), with a BST-based estimate for anything unrated
- **Progression**: the main games' six growth rates (`GrowthRate`), the Gen V experience formula with a tunable multiplier (`Experience`), level-ups that report the levels gained (`LevelProgress`), level-up learnsets merged across games (`Learnset`), evolution by level (`LevelEvolution`), wild levels from a species alone (`WildLevel`), a raised Pokémon's level, learned and carried moves (`TrainedPokemon`), and prize money for a win (`PrizeMoney`) (see [Progression](#progression))
- **Battles between two devices**: `PeerBattle` runs the host-authoritative turn protocol (commit, resolve, replay, with stale messages ignored) over any transport, `BattleMessage` is the wire format, and `Event.mirrored` flips a round's events to the other device's side (see [Battles between two devices](#battles-between-two-devices))
- **PokeAPI decoding, no networking**: `PokeAPIMove` and `PokeAPIType` decode PokeAPI's `/move` and `/type` responses, and `Move(pokeAPI:)` and `TypeChart(pokeAPI:)` turn them into the catalogue. Fetching and caching are the app's job (see [Loading the catalogue](#loading-the-catalogue))
- **Three modules**: `PokeBattleCore` (state, engine, items, catching, type chart), `PokeBattleAI` (strategies and strength ratings) and `PokeBattleMultiplayer` (the two-device protocol); `import PokeBattleKit` brings in all three
- **Protocol-driven**: `MoveData`, `PokemonData`, and `TypeEffectivenessProviding` let consumers use their own model types
- **Swift 6 concurrency-safe**: value-type, `Sendable` engine and state, and no global state (see [Concurrency](#concurrency))

## Requirements

- iOS 18+ / macOS 15+
- Swift 6.0+ (Swift 6 language mode)

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/brillcp/PokeBattleKit", .upToNextMajor(from: "0.2.5"))
]
```

Depend on the `PokeBattleKit` product for everything, or on `PokeBattleCore`, `PokeBattleAI` or `PokeBattleMultiplayer` alone.

## Usage

### Loading the catalogue

The kit does no networking and keeps no global state. Fetch PokeAPI's moves and types with your own client (decoding with `.convertFromSnakeCase`), build the catalogue, cache it however you like (`Move` and `TypeChart` are `Codable`) and pass the type chart to whatever needs it:

```swift
import PokeBattleKit

let moves = try await client.fetchAll("move", as: PokeAPIMove.self).map(Move.init(pokeAPI:))
let typeChart = TypeChart(pokeAPI: try await client.fetchAll("type", as: PokeAPIType.self))
```

`TypeChart(pokeAPI:)` skips the types that aren't battle types (`unknown`, `shadow`, `stellar`), so pass every type the API lists.

### Running a battle

```swift
let player = Combatant(pokemon: playerData, moves: playerMoveSnapshots)
let opponent = Combatant(pokemon: opponentData, moves: opponentMoveSnapshots)
let state = BattleState(player: player, opponent: opponent)
var engine = BattleEngine(state: state, typeChart: typeChart)

let events = engine.resolveRound(player: .move(thunderbolt), opponent: .move(flamethrower))
for event in events {
    // .used, .damaged, .hitCount, .flinched, .statusApplied, .fainted, .ended, etc.
}
```

Every event except `.ended` happens to one side, which `event.side` reports. `event.mapSides(_:)` rewrites the sides (`event.mirrored` flips them).

### Items

Each side can bring a bag of items (`BattleBag`, any number of each) and use one instead of a move, up to `BattleRules.itemsPerBattle` (3 by default; `BattleState` takes the rules) per battle. `BattleItem.all` lists the supported items, by PokeAPI name: potions and other healing items, status cures, revives (outside battle only), X items (X Accuracy too), Dire Hit, Guard Spec and PP items (Ether, Max Ether, Elixir, Max Elixir, Leppa Berry). An item for one move (Ether, Max Ether, Leppa Berry: `targetsMove`) needs that move named: `.item(item, moveName: "tackle")`. Using an item takes the turn and happens before any move. Fixed heals scale with the battle's HP bar.

```swift
let state = BattleState(player: player, opponent: opponent,
                        playerBag: BattleBag(["hyper-potion": 2, "full-heal": 1]),
                        opponentBag: ItemStrategy.bag(for: .hard),
                        rules: .standard)
var engine = BattleEngine(state: state, typeChart: typeChart)

let aiAction: BattleAction<Move> = ItemStrategy.pick(
    for: .opponent, in: engine.state, typeChart: typeChart, difficulty: .hard
).map { .item($0) } ?? .move(flamethrower)
let events = engine.resolveRound(player: .item(BattleItem.named("hyper-potion")!), opponent: aiAction)
// .usedItem, then .healed / .statusCured / .statChanged / .statAtLimit / .gettingPumped / .mistStarted / .ppRestored;
// .failed if the item can't be used
```

`PokemonCondition` is how a Pokémon is between battles, as in the games, where it isn't healed afterwards: the HP it lost (kept as lost, so a level-up's extra HP lands on top), its status, any sleep turns left and the PP each move has used (kept for a move it stops carrying, as `PokemonCondition(of:after:)` does). `PokemonCondition(of:)` reads it off a combatant after a battle; `applied(to:)` puts it on the next one.

Between battles, `useOutsideBattle(on:)` uses an item on a `Combatant` the way the games' bag does: healing, cures and PP while it stands (`useOutsideBattle(on:moveName:)` for an Ether), and a revive (Revive half HP; Max Revive, Revival Herb and Max Honey full) once it has fainted; `canUseOutsideBattle(on:)` says whether it would do anything. Stat boosts and Poké Balls only work in battle, and a revive never does.

Each item has a shop `price` in Poké Dollars (PokeAPI's own `cost` for it, or `nil` for the Master and Cherish Balls; `BattleItem.price(of:)` by name).

`Treasure` lists the items worth only money, with their prices: the games' valuables (Nugget, Pearl, Bottle Caps, relics), Sun and Moon's lost items, fossils, one-per-type sets (Plates, Gems, Tera Shards), Apricorns, Mulch and curry and sandwich ingredients. They're worth nothing in battle and sold to a shop for half (`Treasure.price(of:)`). Prices are PokeAPI's `cost`, except the relics PokeAPI doesn't price.

A beaten wild Pokémon can drop an item, decided by `Loot.roll(heldItems:level:types:isLegendary:)` rather than by PokeAPI: first an item it was holding in the games (`HeldItem`, PokeAPI's `held_items`) at its own chance (`ItemDrop`), if it can drop at all (an item a battle can use, or a `Treasure`); otherwise a quarter of wins (`Loot.dropChance`, every win over a legendary or mythical) drop one item from the pool for the opponent's level, with treasures its types lean towards (its own Tera Shard, Gem and Plate; Pearls and Heart Scales for Water and Ice; Mushrooms for Grass, Bug and Poison; Apricorns for Grass and Bug; Stardust, Rare Bones and Nuggets for Rock, Ground and Steel; fossils for Rock). A set entry (`Loot.Entry(oneOf:weight:)`: food, lost items, fossils) picks one of its items evenly. `Loot.drop(...)` takes the rolls, for tests.

Each item is a list of `BattleItem.Effect`s (heal, cure, boost, catch) with a `target` (the user's own Pokémon, or the opponent for a Poké Ball; `targetSide(whenUsedBy:)` gives the side, and `isPokeBall` tells balls apart). `BattleState.canUse(_:by:)` is the one rule for whether an item can be used right now; the engine, `ItemStrategy` and your UI all follow it. `BattleState.apply(_:)` plays events onto a copy of the state, for a screen that updates as a turn plays out or a device without an engine.

### Catching

In a battle against a wild Pokémon (`BattleState(..., wild: WildEncounter(isNight:caughtBefore:))`), the player can throw Poké Balls from the bag. The catch follows the Gen V+ formula (`CatchCalculator`): the species' `captureRate` (from `PokemonData`), the target's HP and status, and the ball's bonus (Great 1.5×, Ultra 2×, Quick, Timer, Net, Nest, Dusk, Repeat, Master). A throw emits `.usedItem`, `.ballShook(count:)`, then `.caught` and `.ended` (a win) or `.brokeFree`. Balls don't count toward the item limit.

### Progression

Raising a Pokémon outside battle: levels, experience, moves and evolution. The battle itself takes a level through `Combatant(pokemon:moves:rules:level:)`.

```swift
// Experience for beating (or catching) a level 5 Pidgey with a level 5 Charmander, at 3x pace
let points = Experience.gained(baseExperience: 50, level: 5, winnerLevel: 5, multiplier: 3)

var progress = LevelProgress(level: 5, rate: .mediumSlow)
if let levelUp = progress.gain(points) {
    // Moves picked up on the way, from every game's level-up list merged
    let learned = learnset.moves(learnedAfter: levelUp.from, upTo: levelUp.to)
    // Bulbasaur becomes Ivysaur at 16
    let evolution = LevelEvolution.reached(at: levelUp.to, among: [LevelEvolution(species: "ivysaur", minLevel: 16)])
}

// A wild Ivysaur is met at 16-24, a Mewtwo at 50-70, whatever the player's level
let range = WildLevel.range(stage: .evolvesAt(level: 16), baseStatTotal: 405, isLegendary: false)

// The player's own Pokémon: experience, the moves it learns on the way, and the four it carries
var charmander = TrainedPokemon(level: 5, rate: .mediumSlow, learnset: learnset)
let growth = charmander.gain(points, learnset: learnset)   // levels gained and new moves, or nil
charmander.carry(["ember", "scratch"])

// 100 for beating a level 5 Pokémon
let money = PrizeMoney.forWin(over: 5)
```

- `GrowthRate` decodes PokeAPI's `growth_rate` names and gives the exact total experience per level of each curve.
- `Learnset` keeps each level-up move once, at the lowest level any game lists; moves PokeAPI marks as learned on evolving (level 0) count as level 1. TM, tutor and breeding moves aren't part of it.
- `WildLevel` places first stages at 2-8, evolved species from their evolution level, legendaries at 50-70, and the rest by base stat total.
- `TrainedPokemon` never forgets a move: a new one is carried while fewer than four are, and evolving keeps the level, experience and moves while teaching the new species' moves up to its level.

### Battles between two devices

`PeerBattle` is one device's half of a two-device battle, with no networking of its own: the host runs the engine, and both devices play the host's resolved rounds, so rolls can't diverge. Each device sees the battle from its own side. Feed it this device's moves and the peer's messages, and carry out the steps it returns; `BattleMessage<Fighter>` is the whole wire format (greeting, challenge exchange, turns), generic over your app's fighter summary, to send over any transport:

```swift
var battle = PeerBattle(role: .host, state: state, typeChart: chart, peerMoves: theirMoves)

func perform(_ steps: [PeerBattle.Step]) async {
    for step in steps {
        switch step {
        case .send(let turn): transport.send(BattleMessage<MyFighter>.turn(turn))
        case .play(let events): await animate(events)   // already from this device's side
        case .peerCommitted: showPrompt("Choose your move")
        case .ended(let winner): showResult(winner)
        }
    }
}

await perform(battle.commit(.move(myMove)))
// When a message arrives:
if case .turn(let turn) = message { await perform(battle.receive(turn)) }
```

### AI strategies

The AI layer is rule-based. Scoring is deterministic; picking depends on the `Difficulty`:

| Difficulty | Opponent level | Loadout | Move choice |
| --- | --- | --- | --- |
| `.easy` | 6 below the player | Strongest attack swapped for a weak one | Random among moves within 35% of the best |
| `.fair` (default) | Same as the player | No handicap | Weighted random among moves within 10% of the best |
| `.hard` | 7 above the player | No handicap | Always the best-scoring move |

The level gaps (`Difficulty.opponentLevelOffset`, applied with `BattleRules.opponentLevel(for:)`) are calibrated with the balance simulation so a good player wins about 90% / 50% / 20% of battles (`Difficulty.targetPlayerWinRate`); a test keeps them there.

Everything that rolls takes a `using:` random number generator: the engine (`BattleEngine.resolveRound`, `DamageCalculator.computeDamage`), the AI (`MoveStrategy.heuristicPick`, `LoadoutStrategy.adjust`, `MatchmakingStrategy.pick`) and the test suite's `BattleSimulator`, so a seeded simulation replays exactly. Overloads without it use the system generator.

```swift
let chart = typeChart

// Score a move in battle context
let score = MoveScoring.inBattleScore(
    move: thunderbolt, attacker: player, defender: opponent,
    typeChart: chart, recentMoves: ["thunderbolt", "ice-beam"]
)

// Heuristic move pick (fair by default)
let pick = MoveStrategy.heuristicPick(
    attacker: player, defender: opponent, moves: loadout, typeChart: chart,
    recentMoves: [], difficulty: .fair
)

// Reason only with the moves the player has revealed so far
let scouted = player.knowing(onlyMoves: ["thunderbolt"])

// Build a 4-move loadout
let loadout = LoadoutStrategy.heuristicPick(
    fighter: opponent, opponent: player, moves: fullMovePool, typeChart: chart
)

// Pick a fair opponent (by simulated strength), skipping recent ones
let opponent = MatchmakingStrategy.pick(
    for: playerCandidate, from: candidates, typeChart: chart, excluding: recentIDs
)
let chance = MatchmakingStrategy.predictedWinChance(of: playerCandidate, against: opponent!)
```

### Tuning weights

`MoveScoring` values every move in one unit, HP of damage. An attack is worth the damage it's expected to deal (capped at the target's remaining HP) plus a KO bonus scaled by the chance of a KO. A support move is worth the damage it gains or prevents over the next few actions, worked out from a short forecast of the fight: each side's best damage per action, who moves first, and how many actions each side gets before fainting. So a Swords Dance is worthless when the AI is about to be KO'd, a heal is worthless at full HP, and burning a physical attacker is worth the damage it won't deal.

The remaining weights are public in `MoveScoring.Weights`:

| Weight | Default | Effect |
| --- | --- | --- |
| `koBonus` | 40 | Bonus for a KO, scaled by its chance (accuracy and damage roll) |
| `twoHitKOBonus` | 10 | Bonus for an attack that sets up a KO next turn |
| `futureDiscount` | 0.75 | Discount on value that only pays off in later turns |
| `horizon` | 2 | How many future actions boosts, statuses and heals are valued over |
| `repeatPenalty` | 3 | Mild penalty per turn of repeating a move, to vary near-equal picks |

See [`MoveScoring+Weights.swift`](Sources/PokeBattleAI/MoveScoring+Weights.swift) for the full list.

## Concurrency

PokeBattleKit builds in the **Swift 6 language mode**, so data-race safety is checked by the compiler:

| Type | Model | Why |
| --- | --- | --- |
| `BattleEngine`, `BattleState`, `Combatant`, `Event`, `Move`, `TypeChart` | `Sendable` value types | Copy freely between actors; mutate a local `var engine` |
| `PokeAPIMove`, `PokeAPIType` | `Sendable` decodable structs | Decode on any task, so a client can fetch moves in parallel |

The AI strategies (`MoveScoring`, `MoveStrategy`, `LoadoutStrategy`, `MatchmakingStrategy`) are pure static functions over `Sendable` inputs, so they can run on any actor, including off the main thread for heavy pool scoring.

## Testing

The test suite uses **Swift Testing** (`import Testing`), with descriptive `@Test("…")` names, parameterized tests (`@Test(arguments:)`) for input/expected tables, and `#require` for preconditions. Run it with:

```sh
swift test
```

The whole-Pokédex and balance simulations play thousands of seeded battles, so they only run with `SIMULATE=1` (in release; a few minutes):

```sh
SIMULATE=1 swift test -c release -Xswiftc -enable-testing --filter "PokedexSimulationTests|BalanceSimulationTests"
```

The suite runs against an offline snapshot of all of PokeAPI (`Tests/PokeBattleKitTests/Resources/pokeapi-snapshot.json`; refresh with `python3 Scripts/fetch_pokeapi_snapshot.py`), so battle quality is checked for every move and every Pokémon, not just the battles someone plays:

- `MoveCatalogAuditTests` decodes every move through the package's own PokeAPI decoding and fails if any value the engine reads is unknown, or if a learnable move with an unusual mechanic isn't explicitly modeled, approximated (`MoveClassification.approximations`) or excluded. It prints a catalogue report.
- `PokedexSimulationTests` runs AI-vs-AI battles across the whole Pokédex, with opponents picked by `MatchmakingStrategy.pick` as an app would, and checks every battle: no unusable move picked, a real attack in every loadout, no sure KO passed up on hard, several turns per battle, no stalls, each difficulty's target win rate, and that the strength ratings still predict outcomes.

After changing the rules or the AI, regenerate the ratings, then recalibrate the difficulty level gaps (both run in release; a few minutes each):

```sh
GENERATE_RATINGS=1 swift test -c release -Xswiftc -enable-testing --filter generateStrengthRatings
CALIBRATE=1 swift test -c release -Xswiftc -enable-testing --filter calibrateDifficulty
```
- `BalanceSimulationTests` is the quick version over 24 hand-picked fixture Pokémon.

## Modernization

The Swift Testing suite follows the `modernize-tests` guidance from the **agent skills Apple ships for Xcode's coding assistant** (export them with `xcrun agent skills export --output-dir <path>`): descriptive test names, parameterized tests, and `#require` for preconditions.

## Architecture

```
Sources/
  PokeBattleCore/           No I/O, no global state
    Progression/            GrowthRate, Experience, LevelProgress, Learnset, LevelEvolution, WildLevel, TrainedPokemon, PrizeMoney
    State/                  BattleState, BattleRules, Combatant, Event, BattleAction, WildEncounter, Phase, Side, Status, MoveSnapshot
    Engine/                 BattleEngine (+Moves, +Items, +Catching, +Residual), DamageCalculator, CatchCalculator, MovePower, StatStage
    Items/                  BattleItem, BattleBag, ItemPrices, ItemDrop, Loot, Treasure
    Models/                 Move, PokemonForms
    MoveClassification/     DamageClass, recharge/self-debuff/charging/unsupported move sets, SpeciesMoveRules
    PokeAPI/                PokeAPIMove, PokeAPIType (decoding only)
    Protocols/              MoveData, PokemonData, TypeEffectivenessProviding
    TypeChart/              TypeChart, TypeMatchup
  PokeBattleAI/             Difficulty, MoveScoring (+Weights, +Outlook, +Damage, +Effects), MoveStrategy, ItemStrategy, LoadoutStrategy, MatchmakingStrategy, PokemonStrength, strength-ratings.json
  PokeBattleMultiplayer/    PeerBattle (two-device turn protocol), BattleMessage, TurnMessage, ChallengePayload
  PokeBattleKit/            Umbrella module re-exporting the three
Tests/PokeBattleKitTests/
  Support/                  BattleSimulator (headless AI-vs-AI battles for the simulations and rating generator)
```

## License

MIT
