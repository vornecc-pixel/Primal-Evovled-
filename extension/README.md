# Housemate Chess Engine — Brave MV3 extension

This is the ready-to-load extension folder. It runs locally in Brave/Chromium and includes a real Stockfish 14 NNUE WebAssembly engine. It does not connect to chess.com or inject code into websites.

## Install in Brave

1. Open `brave://extensions`.
2. Turn on **Developer mode**.
3. Choose **Load unpacked**.
4. Select this `extension/` folder (the folder containing `manifest.json`).
5. Pin **Housemate Chess Engine** from Brave's Extensions menu.
6. Click the toolbar icon and choose **Open chess desk**.

The first engine start initializes the packaged WASM. If Stockfish reports that shared memory or cross-origin isolation is unavailable, reload the extension and Brave; this build uses a WebAssembly thread pool and the manifest declares MV3 COEP/COOP isolation. No remote engine, font, analytics, or game service is used.

## Features

- Popup: pause/resume the assistant, switch Humanized / Grandmaster / Custom mode, see the active profile, open the dashboard.
- Standard chess board with legal moves, castling, en passant, promotions (queen by default), check/checkmate/draw rules, 5+0 clocks, undo turn, flip, FEN import/export, and PGN import/export.
- Play as White against Stockfish, on-demand position analysis, MultiPV candidates, centipawn and mate scores, PV display, depth/nodes/NPS, evaluation graph, opening label, and move-quality notes when a pre-move evaluation is available.
- Ten strength presets and editable humanization controls. Strength affects Stockfish UCI `Skill Level` and `UCI_LimitStrength`/`UCI_Elo` where supported; candidate sampling and time controls provide additional deliberate weakening.
- Advanced UCI controls for depth, MultiPV, Hash, Threads, skill, move overhead, time/nodes limits, NNUE, analysis, PV visibility, Syzygy probe depth/path, and opening starter.
- Twelve combinable style weights; they adjust ranking only among legal MultiPV engine candidates.
- Persistent local profiles: save, rename, duplicate, delete custom profiles, export/import JSON, compare two profiles, reset one section, or reset all local settings.
- Optional Syzygy file import: choose a directory of `.rtbw` / `.rtbz` files; files are stored in IndexedDB on-device and mounted into Stockfish's virtual filesystem at engine startup. Start with a small set—tablebases can consume substantial disk and memory.

## Modes, profiles, and setting map

- **Humanized:** the engine uses the active profile's Elo/Skill calibration and a bounded, complexity-sensitive `go movetime`; it samples among MultiPV alternatives according to accuracy, mistake/inaccuracy/blunder rates, randomness, style, and defensive caution. Time-pressure settings apply to the desk's 5+0 clock. It can make intentional errors only from available candidate lines.
- **Grandmaster:** uses Stockfish's maximum skill, no deliberate blunders, a 20-second / 20-million-node / depth-30 search ceiling, 512 MB hash and four threads (subject to browser/CPU limits). Those are search ceilings, not a guarantee of a rating or a full-depth proof.
- **Custom:** uses the selected saved profile's independently editable humanization, engine, and style values.
- **Presets:** Beginner, Casual Player, Intermediate, Advanced, Expert, Candidate Master, FIDE Master, International Master, Grandmaster, and Super Grandmaster. Presets set real engine Skill/Elo options, candidate behavior, and search budgets. Their Elo values are targets/estimates, not match-calibrated ratings.

Humanization controls: playing strength target (Elo), move accuracy, average/minimum/maximum thinking time, timing randomness, blunder/mistake/inaccuracy rates, tactical awareness, positional understanding, opening knowledge, endgame knowledge, defensive awareness, aggressiveness, risk tolerance, time-pressure behavior, move-selection randomness, and consistency.

Engine controls: search depth, MultiPV count, hash memory, CPU threads, UCI skill, move overhead, maximum search time, node limit, Syzygy tablebase enable/probe depth/virtual path and imported files, built-in opening starter, NNUE evaluation toggle, principal-variation display, and analysis toggle. These controls are sent to the UCI engine; depth, nodes, and movetime are sent as search limits.

Style weights can be combined: Aggressive, Defensive, Positional, Tactical, Universal, Attacking, Solid, Dynamic, Risky, Simplified, Material-focused, and Initiative-focused. They make bounded changes to ranking within Stockfish's legal MultiPV candidates. Each slider/number/toggle has an individual reset control; section reset buttons restore humanization or style defaults, and Reset all clears profiles, stats, and imported tablebase files.

Profiles can be named, saved, renamed, duplicated, deleted (built-in preset entries are protected), exported/imported as JSON, and compared. Changes persist in local extension storage after Brave restarts.

## Privacy and permissions

The manifest requests only `storage`. There are no site host permissions or content scripts: the extension is a standalone chess desk and does not read pages, play on a Chess.com account, or transmit games. Profiles are stored in `chrome.storage.local`; imported tablebase files are stored in local IndexedDB.

## Engine and licensing

The included UCI engine is a Stockfish NNUE WASM build from `stockfish-nnue.wasm` (GPL-3.0). See `engine/Copying.txt`, `engine/AUTHORS`, and the source repository [hi-ogawa/Stockfish](https://github.com/hi-ogawa/Stockfish) (upstream Stockfish source is available from [official-stockfish/Stockfish](https://github.com/official-stockfish/Stockfish)). The `chess.js` rules library is MIT-licensed; see `vendor/CHESS-LICENSE.txt`.

## Important limitations

- The packaged Stockfish build is an older Stockfish NNUE release, not current Stockfish. Grandmaster mode uses its highest configured skill and a larger search budget; it cannot guarantee superhuman play on every device.
- Elo is an approximate target, not a measured rating. The built-in presets map to UCI limits/skill levels and have **not** been calibrated by a statistically significant match suite against rated opponents. Values above Stockfish's UCI Elo cap use its highest skill instead.
- Humanization frequencies can only choose among the engine's available MultiPV candidates, so a requested blunder is not guaranteed when the candidate list is short. Styles are small candidate-ranking preferences, not alternate evaluation networks.
- The built-in opening starter is intentionally small. It is not an opening database. Tablebase files are not bundled; only imported files can be probed. Tablebase matching depends on the files the user selects.
- Move-quality labels require an engine scan of the position before the move. The accuracy estimate is an approximate evaluation-loss statistic, not a tournament-grade accuracy metric.
- No Chess.com page integration or automatic online play is included. This avoids broad site access and protects account/game privacy.
- The dashboard supports one human side (White) versus the engine (Black); FEN/PGN positions are also useful for analysis.

## Smoke test

From the repository root, run:

```sh
node tests/extension-smoke.mjs
```

It checks chess.js castling, en passant, promotion, invalid move rejection, PGN roundtrip, Stockfish UCI options/readiness, and a constrained WASM search.
