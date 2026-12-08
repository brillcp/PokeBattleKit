// Umbrella module: `import PokeBattleKit` brings in the whole kit. Import a
// single module instead to depend on less:
// - PokeBattleCore: battle state, the engine, items, catching and the type
//   chart. No I/O and no global state.
// - PokeBattleAI: move, item, loadout and matchmaking strategies.
// - PokeBattleMultiplayer: the transport-agnostic peer battle protocol.
@_exported import PokeBattleCore
@_exported import PokeBattleAI
@_exported import PokeBattleMultiplayer
