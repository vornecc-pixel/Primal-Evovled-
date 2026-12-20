# Housemate chess tools

This repository now includes two related deliverables:

- `extension/` — a ready-to-load Brave/Chromium Manifest V3 chess engine extension. It includes Stockfish NNUE WASM, a full local dashboard, customizable profiles, humanization controls, and standard-chess board/game/analysis features. Start with [extension/README.md](extension/README.md) for the Brave installation guide.
- The repository-root Vite app — the Crazyhouse companion built in the previous step. Run it with `npm install && npm run dev`; it supports Crazyhouse FEN import, pockets/drops, and a lightweight local heuristic scan.

## Brave extension quick install

1. Open `brave://extensions` and enable **Developer mode**.
2. Select **Load unpacked** and choose the `extension/` folder.
3. Pin **Housemate Chess Engine** and open the chess desk from its popup.

No website access permission is requested. The extension does not log into or play on Chess.com. The engine is provided locally under GPL-3.0; see `extension/engine/Copying.txt`, `extension/engine/AUTHORS`, and the extension README for license and capability notes.

## Tests

```sh
npm run build
npm run test:extension
```

The extension's Elo presets are approximate UCI calibration targets, not a rating claim; the included Stockfish build has not undergone a large match-based Elo calibration suite.

## Eclipse game mod pack (separate project)

`Mods/shattered-moon/` contains the source for **The Shattered Moon**, an original three-act Eclipse expansion with 12 main-story encounters, a three-fight post-game route, an Underworld raid, eight shop-listed weapon variants, new shop-listed armor and a helm, custom art/audio, story scenes, and achievements. Its installable ZIP is `releases/The-Shattered-Moon-0.5.2.zip`. In Eclipse, use **Mods > Install ZIP**, then **Apply & Restart**. The expansion map is visible and unlocked from the first campaign session; weapon and gear shop listings have explicit level/coin prices. The repository does not include the Eclipse runtime, so shop visibility and in-game compatibility remain unverified; see `Mods/shattered-moon/README.md`. Weapon variants use original icons but reuse the stock ritual-katana model, Katana subtype and moves; armor and helm use stock models with custom icons. The full custom-animation coverage plan for all core weapon families is in `docs/shattered-moon-weapon-overhaul.md`; native `.bytes` animations and bespoke models remain future work.
