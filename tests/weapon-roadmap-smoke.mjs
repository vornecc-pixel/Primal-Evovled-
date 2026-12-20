import assert from 'node:assert/strict';
import { access, readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const plan = JSON.parse(await readFile(path.join(root, 'docs/shattered-moon-weapon-overhaul.json'), 'utf8'));
const doc = await readFile(path.join(root, 'docs/shattered-moon-weapon-overhaul.md'), 'utf8');
const gallery = await readFile(path.join(root, 'docs/shattered-moon-weapon-concepts.md'), 'utf8');

assert.equal(plan.schema, 1);
assert.equal(plan.status, 'design-only-no-animation-clips');
assert.match(plan.scope, /Every catalogued core melee weapon subtype/);
for (const [key, minimum] of [['melee_families', 55], ['ranged_families', 14], ['new_weapon_concepts', 4]]) {
  assert.ok(Array.isArray(plan[key]) && plan[key].length >= minimum, `${key} coverage unexpectedly shrank`);
  const ids = plan[key].map(item => item.subtype ?? item.id);
  assert.equal(new Set(ids).size, ids.length, `${key} has duplicate IDs`);
  for (const item of plan[key]) {
    assert.ok(item.style || item.signature_sequence, `${key} entry is missing a design note: ${item.subtype ?? item.id}`);
  }
}
for (const subtype of ['Katana', 'Kusarigama', 'Rifle', 'Musket', 'TitanGiantSword', 'Wakidzashi', 'GlaivebowArrow']) {
  assert.ok([...plan.melee_families, ...plan.ranged_families].some(item => item.subtype === subtype), `missing catalog subtype ${subtype}`);
}
for (const concept of plan.new_weapon_concepts) {
  assert.ok(concept.name && concept.weapon_class && concept.animation_requirement);
  assert.ok(concept.signature_sequence.length >= 4, `${concept.name} needs a full signature sequence`);
  assert.ok(concept.icon?.startsWith('sprites/'), `${concept.name} has no sprite reference`);
  const descriptorPath = path.join(root, 'Mods/shattered-moon/assets', `${concept.icon}.asset`);
  const descriptor = await readFile(descriptorPath, 'utf8');
  const texture = descriptor.match(/^texture=(.+)$/m)?.[1];
  assert.ok(texture, `${concept.name} icon descriptor has no texture`);
  const image = await readFile(path.join(root, 'Mods/shattered-moon/assets', texture));
  assert.equal(image.toString('hex', 0, 8), '89504e470d0a1a0a', `${concept.name} icon is not PNG`);
  assert.ok(image.readUInt32BE(16) >= 256 && image.readUInt32BE(20) >= 256, `${concept.name} icon is too small`);
}
assert.match(doc, /60 melee weapon families, 15 ranged families/);
assert.match(doc, /No custom `\.bytes` animation clips or bespoke weapon classes are included yet/i);
assert.match(doc, /Next required input to turn the plan into implementation/);
for (const concept of plan.new_weapon_concepts) {
  const imageName = concept.icon.split('/').at(-1) + '.png';
  assert.ok(gallery.includes(imageName), `concept gallery does not show ${concept.name}`);
}
assert.match(gallery, /illustrations show the intended future shapes/i);
assert.match(gallery, /same ritual-katana 3D model/i);
console.log(`PASS weapon overhaul roadmap: ${plan.melee_families.length} melee families, ${plan.ranged_families.length} ranged families, ${plan.new_weapon_concepts.length} illustrated weapon concepts (design only)`);
