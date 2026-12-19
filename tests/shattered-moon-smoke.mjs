import assert from 'node:assert/strict';
import { access, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const modRoot = path.join(root, 'Mods/shattered-moon');
const source = await readFile(path.join(modRoot, 'scripts/main.lua'), 'utf8');
const manifest = await readFile(path.join(modRoot, 'mod.toml'), 'utf8');
const english = await readFile(path.join(modRoot, 'localizations/eng.toml'), 'utf8');

assert.match(manifest, /^schema\s*=\s*1/m);
assert.match(manifest, /^id\s*=\s*"arena\.shattered-moon"/m);
assert.match(manifest, /^version\s*=\s*"0\.3\.0"/m);
assert.match(manifest, /^entrypoint\s*=\s*"scripts\/main\.lua"/m);
assert.match(manifest, /^id\s*=\s*"core"/m);
assert.match(manifest, /^version\s*=\s*">=2\.0 <3\.0"/m);
for (const feature of [
  'sf2.map.register', 'sf2.world.register', 'sf2.story.before_fight', 'sf2.story.play_sequence',
  'sf2.map.lock', 'sf2.items.register', 'sf2.perks.register', 'sf2.counters.register',
  'sf2.achievements.register', 'sf2.modes.register', 'sf2.fx.screen', 'sf2.fx.particles',
  'sf2.profile.fight(final_fight_id).wins', 'local vault_progression = {}',
  'sf2.counters.add(vault_heart_wins, 1)', 'id = "heart_beneath_the_moon"',
  'if event.fight ~= raid_fight_id then sf2.counters.add(chapter_wins, 1) end',
  'sf2.story.on("raid_fight_end"',
]) assert.ok(source.includes(feature), `missing feature registration: ${feature}`);

const encounters = [
  'moon_approach', 'ashen_gate', 'glass_observatory', 'shardbound_duel', 'hollow_regent', 'moonfall_rematch',
  'cinder_crossing', 'choir_of_ash', 'last_bellkeeper', 'pale_lens', 'glass_choir_boss', 'regent_unbound',
  'vault_threshold', 'vault_silence', 'starless_heart',
];
for (const id of encounters) assert.ok(source.includes(`"${id}"`), `missing encounter ${id}`);

const keys = [...source.matchAll(/sf2\.text\.get\("([^"]+)"\)/g)].map(match => match[1]);
for (const key of new Set(keys)) {
  assert.match(english, new RegExp(`^${key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\s*=`, 'm'), `missing English localization: ${key}`);
}

for (const [, reference] of source.matchAll(/sf2\.assets\.sprite\("([^"]+)"\)/g)) {
  if (reference.startsWith('core:')) continue;
  await access(path.join(modRoot, 'assets', `${reference}.asset`));
}
for (const [, reference] of source.matchAll(/sf2\.assets\.audio\("([^"]+)"\)/g)) {
  if (reference.startsWith('core:')) continue;
  const audioRoot = path.join(modRoot, 'assets', reference);
  let found = false;
  for (const extension of ['.wav', '.ogg']) {
    try { await access(`${audioRoot}${extension}`); found = true; break; } catch {}
  }
  assert.ok(found, `missing audio asset for ${reference}`);
}

const spriteDescriptors = [
  'assets/sprites/shattered_moon_crest.asset', 'assets/sprites/shattered_moon_map.asset',
  'assets/sprites/ashen_gate_map.asset', 'assets/sprites/glass_observatory_map.asset',
  'assets/sprites/hollow_regent_portrait.asset', 'assets/sprites/ashen_warden_portrait.asset',
  'assets/sprites/bellkeeper_portrait.asset', 'assets/sprites/glass_choirmaster_portrait.asset',
  'assets/sprites/moonbreaker_icon.asset', 'assets/sprites/cinder_vow_icon.asset', 'assets/sprites/glasswake_icon.asset',
  'assets/sprites/starless_vault_map.asset', 'assets/sprites/vault_echo_portrait.asset', 'assets/sprites/astral_sever_icon.asset',
];
for (const relative of spriteDescriptors) {
  const descriptor = await readFile(path.join(modRoot, relative), 'utf8');
  const texture = descriptor.match(/^texture=(.+)$/m)?.[1];
  assert.ok(texture, `${relative} has no texture path`);
  await access(path.join(modRoot, 'assets', texture));
  assert.match(descriptor, /^type=sprite$/m);
  assert.match(descriptor, /^filter="(?:point|bilinear|trilinear)"$/m);
  assert.match(descriptor, /^wrap="(?:clamp|repeat|mirror|mirror_once)"$/m);
}

for (const file of [
  'icon.png',
  'assets/sprites/shattered_moon_crest.asset',
  'assets/sprites/shattered_moon_map.asset',
  'assets/sprites/ashen_gate_map.asset',
  'assets/sprites/glass_observatory_map.asset',
  'assets/sprites/hollow_regent_portrait.asset',
  'assets/sprites/ashen_warden_portrait.asset',
  'assets/sprites/bellkeeper_portrait.asset',
  'assets/sprites/glass_choirmaster_portrait.asset',
  'assets/sprites/moonbreaker_icon.asset',
  'assets/sprites/cinder_vow_icon.asset',
  'assets/sprites/glasswake_icon.asset',
  'assets/sprites/starless_vault_map.asset',
  'assets/sprites/vault_echo_portrait.asset',
  'assets/sprites/astral_sever_icon.asset',
  'assets/textures/shattered_moon_crest.png',
  'assets/textures/shattered_moon_map.png',
  'assets/textures/ashen_gate_map.png',
  'assets/textures/glass_observatory_map.png',
  'assets/textures/hollow_regent_portrait.png',
  'assets/textures/ashen_warden_portrait.png',
  'assets/textures/bellkeeper_portrait.png',
  'assets/textures/glass_choirmaster_portrait.png',
  'assets/textures/moonbreaker_icon.png',
  'assets/textures/cinder_vow_icon.png',
  'assets/textures/glasswake_icon.png',
  'assets/textures/starless_vault_map.png',
  'assets/textures/vault_echo_portrait.png',
  'assets/textures/astral_sever_icon.png',
  'assets/audio/shattered_moon_theme.wav',
  'assets/audio/moon_chime.wav',
  'assets/audio/glass_clash.wav',
]) await access(path.join(modRoot, file));

for (const file of ['shattered_moon_theme.wav', 'moon_chime.wav', 'glass_clash.wav']) {
  const data = await readFile(path.join(modRoot, 'assets/audio', file));
  assert.equal(data.toString('ascii', 0, 4), 'RIFF', `${file} is not RIFF/WAVE`);
  assert.equal(data.toString('ascii', 8, 12), 'WAVE', `${file} is not WAVE`);
  assert.equal(data.readUInt16LE(20), 1, `${file} must be uncompressed PCM`);
  assert.equal(data.readUInt16LE(22), 1, `${file} must be mono`);
  assert.equal(data.readUInt32LE(24), 22050, `${file} must be 22.05 kHz`);
  assert.equal(data.readUInt16LE(32), 2, `${file} must have 16-bit mono block alignment`);
  assert.equal(data.readUInt16LE(34), 16, `${file} must be 16-bit PCM`);
}

console.log('PASS Shattered Moon: mod manifest, 12 main encounters, 3 post-game encounters, raid, progression, rewards, localization, art, and PCM audio');
