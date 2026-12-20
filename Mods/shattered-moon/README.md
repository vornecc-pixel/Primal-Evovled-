# The Shattered Moon — Eclipse expansion pack

**Version:** 0.5.1 (level-1 preview access)
**Mod ID:** `arena.shattered-moon`
**Game format:** Eclipse Modding folder/ZIP (`mod.toml`)

An original dark-fantasy expansion in three acts: a silent signal leads from a broken-moon observatory, across an ashbound causeway, and into a glass cathedral where the Hollow Regent's true form waits. Defeating the Regent opens a post-game descent into the Starless Vault and the engine beneath the moon.

## Pack contents

- **12 main-story encounters** across three illustrated map pages. For preview access, every encounter is visible and unlocked from the first campaign session, even at player level 1; victories still advance counters and focus the map.
- **Three Starless Vault encounters** are also visible and unlocked immediately in this preview build, rather than gated behind the Hollow Regent, so the full expansion can be inspected without completing earlier fights.
- **Four original arenas** with generated environments, custom previews, and distinct stage tags.
- **Five short story sequences:** the opening, two act transitions, the ending, and a post-game vault entrance. Main-act intro scenes are remembered per campaign; the vault scene follows the saved first-clear record.
- **16 named fighter variants** across rival encounters, bosses, the raid, and the post-game route, using the game's existing fighter templates, silhouettes, and compatible stock moves.
- **An optional Underworld raid** with an 18-bar boss shield and raid-specific repeatable mode.
- **Eight reward weapon variants:** the original four reward katanas plus four new story rewards—Lunar Tether, Bellbreaker, Glasswake Twins, and Starfall Pike. These four prototypes have original concept icons but intentionally reuse the stock ritual-katana 3D model, Katana subtype/moves, and existing innate perks; they are intended as playable weapon variants, not bespoke weapon classes.
- **Three original procedural PCM audio assets:** a looping 32-second ambient theme, a moon chime, and a glass-clash effect. A standard-library Python script rebuilds them.
- **End-to-end visual/audio skin:** original split-panorama artwork replaces the game's start-loading, loading, menu-loading, act-transition, and versus panels; the lunar theme also replaces the title-menu music. A separate player setting controls this skin, and another controls combat finishers.
- **Optional combat presentation effects** (moonlit decisive-KO grade, shard particles, and clash audio) behind a player setting.
- **Profile achievements and counters** for expansion victories and boss wins.

The mod is additive: it does not patch core moves or replace existing stages. It reuses the game's ritual-katana model, while the expansion's illustrations, icons, and synthesized audio are original to this project. The presentation skin changes full-screen transition artwork and menu music; it does not replace the game's title-menu layout or core interface controls.

## Install the ZIP in Eclipse

1. Use `releases/The-Shattered-Moon-0.5.1.zip` from the repository.
2. In Eclipse, open **Mods** from the title screen and choose **Install ZIP**.
3. Select the ZIP and confirm the displayed mod details.
4. Choose **Apply & Restart**. Start a campaign and open the map; the first act is appended after the existing story pages. The raid appears on the Underworld map.
5. To disable or remove the pack, return to **Mods** and use the game's mod controls.

The archive intentionally places `mod.toml` at its root for the in-game ZIP installer. The unpacked source folder `Mods/shattered-moon/` is also ready to copy into the game's `Mods` folder.

## Source layout

- `mod.toml` — identity and `core` dependency.
- `scripts/main.lua` — pages, arenas, fighters, 15 story encounters, raid, rewards, story, progression, achievements, and effects.
- `localizations/eng.toml` — all English campaign and menu text.
- `assets/sprites/`, `assets/textures/` — four arena backgrounds, custom rival/boss portraits, emblem, eight reward-weapon icons (including four concept-weapon prototypes), and split-screen loading/act/versus panels.
- `assets/audio/` — original 16-bit PCM WAV music and sound effects.
- `tools/generate_audio.py` — reproducible procedural source for the WAV assets.
- `tools/package_mod.py` — builds the versioned ZIP and checks its root manifest, paths, and CRC.
- `icon.png` — mod-menu artwork.

## Local checks

From the repository root:

```sh
npm run test:shattered-moon
npx --yes luaparse Mods/shattered-moon/scripts/main.lua
python3 Mods/shattered-moon/tools/generate_audio.py
npm run package:shattered-moon
```

The smoke test checks manifest fields, expected registrations, all Lua text keys, asset paths and sprite crop bounds, and PCM headers. `luaparse` checks Lua syntax. Neither check validates Eclipse runtime API compatibility, how art is framed in-game, combat balance, nor reward handling.

## Planned weapon overhaul (design only)

A full-game weapon-family animation plan now lives at [`../../docs/shattered-moon-weapon-overhaul.md`](../../docs/shattered-moon-weapon-overhaul.md), with a machine-checked family ledger in [`../../docs/shattered-moon-weapon-overhaul.json`](../../docs/shattered-moon-weapon-overhaul.json) and concept art at [`../../docs/shattered-moon-weapon-concepts.md`](../../docs/shattered-moon-weapon-concepts.md). It covers 60 melee families, 15 ranged families, and four original weapon concepts. The 0.5.1 build makes the entire expansion map immediately visible and unlocked from the first campaign session, even for a level-1 player. The four weapon prototypes are registered and awarded in story fights, but they all reuse the known-compatible ritual-katana model, Katana subtype/moves, and existing perk effects. Their icons show the concept weapons, so the in-fight 3D model will not yet match those silhouettes. They have **no custom `.bytes` animations or bespoke 3D models** and have not been runtime-tested. The roadmap keeps that future work separate and lists the required native clips, model/hit-edge authoring, and in-game validation criteria.

## Playtest caveats

- This repository does not include the Eclipse runtime; the pack has **not** been installed or played in-game. The map layout, UI sizing, progression callbacks, audio playback, raid behavior, and fight balance still need validation in the target game build.
- The documentation says mod-created fights on the game's **main save** do not pay rewards, and the main save does not offer mod-added forge recipes. This pack awards its weapons from fights, so confirm the save type/build permits those rewards before relying on the gear progression.
- `core` compatibility is declared as `>=2.0 <3.0`; a game build outside that range may reject the package.
- The weapon rewards are katana variants using one stock ritual-katana model and the native Katana moveset, not bespoke 3D weapons or new animation clips.
- English is the supplied localization; the game can fall back to English for other language settings.
- The mod/content IDs introduced in 0.1.0 remain stable as the pack grows. Avoid renaming IDs after players have saves with the mod enabled.

API references used: [Install mods](https://dawc17.github.io/ProjectEclipse/start/install/), [Battles and bosses](https://dawc17.github.io/ProjectEclipse/guides/story-battles/), [Underworld and modes](https://dawc17.github.io/ProjectEclipse/guides/underworld-and-modes/), [Combat scripting](https://dawc17.github.io/ProjectEclipse/guides/combat-scripting/), and [Sharing mods](https://dawc17.github.io/ProjectEclipse/guides/sharing-mods/).
