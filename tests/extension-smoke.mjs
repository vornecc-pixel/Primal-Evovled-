import assert from 'node:assert/strict';
import { access, readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { Chess } from '../node_modules/chess.js/dist/esm/chess.js';

const require = createRequire(import.meta.url);
const Stockfish = require('../extension/engine/stockfish.js');

async function testExtensionPackage() {
  const manifest = JSON.parse(await readFile(new URL('../extension/manifest.json', import.meta.url), 'utf8'));
  assert.equal(manifest.manifest_version, 3);
  assert.deepEqual(manifest.permissions, ['storage']);
  assert.equal(manifest.host_permissions, undefined);
  assert.equal(manifest.content_scripts, undefined);
  for (const path of ['popup.html', 'dashboard.html', 'background.js', 'engine/engine-worker.js', 'engine/stockfish.js', 'engine/stockfish.worker.js', 'engine/stockfish.wasm', 'vendor/chess.js', 'icons/icon128.png']) {
    await access(new URL(`../extension/${path}`, import.meta.url));
  }
  console.log('PASS extension package: MV3 manifest, least-privilege permissions, and local runtime assets');
}

function testRules() {
  const start = new Chess();
  start.move('e4');
  assert.equal(start.turn(), 'b');
  assert.throws(() => start.move({ from: 'e7', to: 'e4' }));

  const castle = new Chess('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
  assert.equal(castle.move('O-O').san, 'O-O');

  const ep = new Chess('4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1');
  assert.equal(ep.move('exd6').flags.includes('e'), true);

  const promotion = new Chess('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
  assert.equal(promotion.move({ from: 'a7', to: 'a8', promotion: 'q' }).promotion, 'q');

  const pgn = new Chess();
  pgn.move('d4'); pgn.move('d5'); pgn.move('c4');
  const loaded = new Chess(); loaded.loadPgn(pgn.pgn());
  assert.deepEqual(loaded.history(), pgn.history());
  console.log('PASS chess.js: legal moves, rejection, castling, en passant, promotion, PGN roundtrip');
}

async function testUci() {
  const wasmBinary = await readFile(new URL('../extension/engine/stockfish.wasm', import.meta.url));
  const engine = await Stockfish({ wasmBinary });
  const lines = [];
  let stage = 'uci';
  let finished = false;
  const finish = (error) => {
    if (finished) return;
    finished = true;
    try { engine.postMessage('quit'); } catch {}
    error ? reject(error) : resolve();
  };
  let resolve, reject;
  const result = new Promise((res, rej) => { resolve = res; reject = rej; });
  const timeout = setTimeout(() => finish(new Error('Stockfish UCI smoke test timed out')), 12000);
  engine.addMessageListener(line => {
    const text = String(line).trim();
    if (!text) return;
    lines.push(text);
    if (stage === 'uci' && text === 'uciok') {
      stage = 'ready';
      engine.postMessage('setoption name Threads value 1');
      engine.postMessage('setoption name Hash value 16');
      engine.postMessage('setoption name MultiPV value 3');
      engine.postMessage('setoption name Skill Level value 10');
      engine.postMessage('setoption name UCI_LimitStrength value true');
      engine.postMessage('setoption name UCI_Elo value 1600');
      engine.postMessage('setoption name Move Overhead value 25');
      engine.postMessage('setoption name SyzygyProbeDepth value 4');
      engine.postMessage('setoption name Use NNUE value true');
      engine.postMessage('isready');
    } else if (stage === 'ready' && text === 'readyok') {
      stage = 'search';
      engine.postMessage('position startpos');
      engine.postMessage('go depth 8 nodes 150000 movetime 7000');
    } else if (stage === 'search' && /^bestmove [a-h][1-8][a-h][1-8][qrbn]?(?: ponder [a-h][1-8][a-h][1-8][qrbn]?)?$/.test(text)) {
      finish();
    }
  });
  engine.postMessage('uci');
  try { await result; } finally { clearTimeout(timeout); }
  for (const option of ['option name Threads', 'option name Hash', 'option name MultiPV', 'option name Skill Level', 'option name UCI_Elo', 'option name SyzygyPath']) {
    assert(lines.some(line => line.includes(option)), `missing UCI option: ${option}`);
  }
  const infoLines = lines.filter(line => line.startsWith('info depth '));
  assert(infoLines.some(line => line.includes('multipv 3')), 'MultiPV setting did not produce three candidate lines');
  const maxDepth = Math.max(...infoLines.map(line => Number(line.match(/\bdepth (\d+)/)?.[1] || 0)));
  assert(maxDepth <= 8, `depth ceiling was exceeded: ${maxDepth}`);
  const bestLine = lines.find(line => /^bestmove [a-h][1-8][a-h][1-8][qrbn]?(?: ponder [a-h][1-8][a-h][1-8][qrbn]?)?$/.test(line));
  assert(bestLine, 'engine did not produce a valid UCI move');
  const uci = bestLine.split(/\s+/)[1];
  const start = new Chess();
  assert.doesNotThrow(() => start.move({ from: uci.slice(0, 2), to: uci.slice(2, 4), promotion: uci[4] || 'q' }));
  console.log('PASS Stockfish WASM: UCI options, readiness handshake, constrained depth/nodes/time search, legal move validated by chess.js');
}

await testExtensionPackage();
testRules();
await testUci();
