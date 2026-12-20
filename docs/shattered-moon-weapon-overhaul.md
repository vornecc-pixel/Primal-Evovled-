# Shattered Moon: weapon animation overhaul plan

**Status:** family-wide custom-animation design; 0.5.0 registers four provisional reward weapons using the stock Katana model/moves. No custom `.bytes` animation clips or bespoke weapon classes are included yet.

This plan follows the requested **full-game weapon-family scope**, not just the four existing Shattered Moon reward katanas. The target is bespoke choreography for every core weapon family, plus four original Shattered Moon weapons. “Every weapon” means every weapon **moveset family/subtype**: stock item variants that share a subtype use the same family animation set, unless a later item-specific fork is intentionally authored. It does not mean hundreds of visually named skins each need a duplicate copy of the same animation.

The accompanying `shattered-moon-weapon-overhaul.json` is the coverage ledger: 60 melee weapon families, 15 ranged families, and four new-weapon concepts. Family names come from Eclipse's [core item/subtype catalog](https://dawc17.github.io/ProjectEclipse/catalog/items/). Ranged families are tracked separately because throw, aim, recoil, reload, and projectile behavior have different timing and validation needs from melee attacks.

## The four original weapons

| Weapon | Move identity | Signature chain |
| --- | --- | --- |
| **Lunar Tether** | Crescent hook and meteor-chain counterweight; hook, catch, reel, orbit. | Hooked low sweep → chain catch → reel-in slash → Lunar Orbit |
| **Bellbreaker** | Paired bronze bell hammers; alternating impacts and a resonant double hit. | Left check → right drop → Resonant Double → Vault-Shatter |
| **Glasswake Twins** | Asymmetric long shard and short crescent dagger; feints and mirrored paths. | Crossed guard → long/short feint → Prism Step → Split Reflection |
| **Starfall Pike** | Long black-metal pike with broken ring; measured reach and planted thrusts. | Tip thrust → shaft check → falling-star step-through → Ringbreak |

Original concept icons have been added as PNG textures and sprite descriptors under `Mods/shattered-moon/assets/`; the JSON ledger points to each icon. The 0.5.0 build registers the four names as provisional Katana-family reward items using the known ritual-katana model, stock Katana moves, and existing perk effects. Their concept icons do not match the stock in-fight katana silhouette. Turning them into the planned four distinct weapon families requires models/hit-edge names and native move inventory verified in the target Eclipse build's Weapon Workshop/Moveset Lab; guessed subtype/model references could make the mod fail to load or leave attacks without valid hitboxes.

## Animation coverage target

For every listed melee subtype, first inventory its actual native moves in the game's Moveset Lab. Then author/import a native `.bytes` clip for **each selectable weapon move** in that family—not merely one showcase slash. Preserve the move's intended startup, attack, recovery, and interruption windows; add weapon-specific combo links only where the clip timing supports them. The choreography notes in the JSON are identity guides, not a substitute for the per-move inventory.

For ranged subtypes, inventory the animation-addressable moves and create distinct aim/throw/release/recoil/recovery clips as applicable. Projectile speed, collision, ammunition, and tether logic are not created by animation clips and need separate core-supported content and testing.

## Build order

1. **Capture the baseline:** in the target game version, record every selectable move, native move name, source clip, sample/frame length, attack windows, combo links, weapon edges, and subtype for all 60 melee and 15 ranged families. Save this as a reviewed inventory before patching anything.
2. **Prototype one family:** use Katana as a low-risk control and a second family with different geometry (for example BattleHammers). Create real skeleton-compatible clips in the supported workflow, then fork moves per subtype rather than globally replacing shared moves. Verify move-window/clip-length fit.
3. **Create the four bespoke weapon classes:** import and validate models/edge names, register final IDs only after the class plan is settled, copy the closest native class's move inventory, and replace the copied moves with their authored clips. Give each new item an icon, shop/reward path, localization, and documented balance target.
4. **Expand family-by-family:** author and test the complete move inventory for every catalogued family. Keep the patch set modular so a conflict in one family does not mask the rest. Do not silently fall back to a renamed stock clip and call it custom.
5. **Verify in Eclipse:** install the ZIP from a clean Mods state; confirm load/details; inspect each imported clip in the Lab; test both player and AI selection, all hit edges, walls, air/ground transitions, combo windows, sound/VFX timing, and repeated matches. Check conflicts with other enabled move mods and online restrictions.
6. **Release only verified work:** update the coverage ledger with clip paths and test status, bump the mod version, rebuild the install ZIP, and attach the ZIP to a GitHub release if upload works. Label any untested family as pending rather than complete.

## Why this is design-only right now

Eclipse move registration needs native `.bytes` clips compatible with the fighter skeleton. This repository has neither the Eclipse runtime nor a native animation-authoring/export workflow. The four 0.5.0 prototypes use the stock ritual-katana model and Katana moveset as an explicit fallback; they are not bespoke classes or custom animation. Lua cannot synthesize valid character motion from descriptive text. No custom clip files were fabricated, and runtime support remains unverified.

**Next required input to turn the plan into implementation:** a set of genuine native `.bytes` clips exported from the game's supported authoring workflow, or access to the target game's animation-authoring environment. The first useful batch is one complete weapon family's clips plus its Moveset Lab move inventory; after that passes in-game, the workflow can scale across the coverage ledger.

## Implementation constraints

- The documented `sf2.moves.fork` / `sf2.moves.patch` path is preferable for weapon-specific edits; a new weapon subtype requires each intended move to be copied from a compatible subtype (`like = ...`) or explicitly unlocked. A subtype alone does not create an animation or a moveset.
- The documented animation handle is `sf2.assets.binary("animations/<name>")`, backed by `assets/animations/<name>.bytes`. Renaming an unrelated clip does not convert it.
- Custom weapon models must expose edge names compatible with the selected move hitboxes. The Workshop's importer and live fighter preview are part of validation, not optional polish.
- Exclusive native move patches can conflict with other mods. Scope forks to exact weapon subtypes/items and document any conflicts.
- This is an unusually broad combat overhaul. Eclipse's documented moveset-mod restrictions, including online versus availability, must be treated as release criteria and stated to players.
