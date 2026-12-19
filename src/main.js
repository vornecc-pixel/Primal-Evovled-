import { Chess } from 'chess.js';
import './style.css';

const TYPES = ['q', 'r', 'b', 'n', 'p'];
const VALUES = { p: 1, n: 3.15, b: 3.3, r: 5.1, q: 9.2, k: 0 };
const GLYPHS = {
  w: { k: '♔', q: '♕', r: '♖', b: '♗', n: '♘', p: '♙' },
  b: { k: '♚', q: '♛', r: '♜', b: '♝', n: '♞', p: '♟' },
};
const FILES = 'abcdefgh';
const $ = (selector) => document.querySelector(selector);
let game = new Chess();
let pockets = { w: emptyPocket(), b: emptyPocket() };
let promotedSquares = new Set();
let history = [];
let flipped = false;
let selectedSquare = null;
let selectedPocket = null;
let legalTargets = [];
let latestSuggestion = null;
let toastTimer;

function emptyPocket() { return { p: 0, n: 0, b: 0, r: 0, q: 0 }; }
function clonePockets(value = pockets) { return { w: { ...value.w }, b: { ...value.b } }; }
function sideName(color) { return color === 'w' ? 'White' : 'Black'; }
function algebraic(file, rank) { return `${FILES[file]}${rank}`; }
function squareColor(square) {
  const file = FILES.indexOf(square[0]);
  return (file + Number(square[1])) % 2 === 1 ? 'dark' : 'light';
}
function pocketFen(value = pockets) {
  return ['w', 'b'].flatMap(color => TYPES.slice().reverse().flatMap(type => Array(value[color][type] || 0).fill(color === 'w' ? type.toUpperCase() : type))).join('');
}
function crazyFen() {
  const [, ...rest] = game.fen().split(' ');
  const placement = game.board().map((rank, row) => {
    let text = '', empty = 0;
    rank.forEach((piece, file) => {
      if (!piece) { empty++; return; }
      if (empty) { text += empty; empty = 0; }
      const square = `${FILES[file]}${8 - row}`;
      text += piece.color === 'w' ? piece.type.toUpperCase() : piece.type;
      if (promotedSquares.has(square)) text += '~';
    });
    if (empty) text += empty;
    return text;
  }).join('/');
  return `${placement}[${pocketFen()}] ${rest.join(' ')}`;
}
function readPromotedSquares(placement) {
  const promoted = new Set();
  placement.split('/').forEach((rankText, row) => {
    let file = 0;
    for (let i = 0; i < rankText.length; i++) {
      const char = rankText[i];
      if (/\d/.test(char)) { file += Number(char); continue; }
      if (char === '~') continue;
      if (rankText[i + 1] === '~') { promoted.add(algebraic(file, 8 - row)); i++; }
      file++;
    }
  });
  return promoted;
}
function parseFen(input) {
  const trimmed = input.trim();
  if (!trimmed) throw new Error('Paste a FEN position first.');
  const parts = trimmed.split(/\s+/);
  const match = parts[0].match(/^([^[]+)(?:\[([pnbrqPNBRQ]*)\])?$/);
  if (!match) throw new Error('Could not read the board or pocket pieces. Check the FEN format.');
  const promoted = readPromotedSquares(match[1]);
  const placement = match[1].replace(/~/g, '');
  const extendedFen = [placement, ...parts.slice(1)].join(' ');
  let parsed;
  try { parsed = new Chess(extendedFen); }
  catch { throw new Error('That FEN is not valid. Check the board, turn, and castling fields.'); }
  const nextPockets = { w: emptyPocket(), b: emptyPocket() };
  for (const piece of match[2] || '') {
    const color = piece === piece.toUpperCase() ? 'w' : 'b';
    nextPockets[color][piece.toLowerCase()] += 1;
  }
  return { parsed, nextPockets, promoted };
}
function boardPlacementWithDrop(fen, square, piece) {
  const parts = fen.split(' ');
  const ranks = parts[0].split('/');
  const rankIndex = 8 - Number(square[1]);
  const fileIndex = FILES.indexOf(square[0]);
  const chars = [];
  for (const char of ranks[rankIndex]) {
    if (/\d/.test(char)) chars.push(...Array(Number(char)).fill(null));
    else chars.push(char);
  }
  if (chars.length !== 8 || chars[fileIndex]) return null;
  chars[fileIndex] = piece;
  let compressed = '';
  let empty = 0;
  for (const char of chars) {
    if (!char) empty++;
    else { if (empty) compressed += empty; compressed += char; empty = 0; }
  }
  if (empty) compressed += empty;
  ranks[rankIndex] = compressed;
  parts[0] = ranks.join('/');
  parts[3] = '-';
  parts[4] = '0';
  if (game.turn() === 'b') parts[5] = String((Number(parts[5]) || 1) + 1);
  parts[1] = game.turn() === 'w' ? 'b' : 'w';
  return parts.join(' ');
}
function dropIsLegal(square, color = game.turn(), type = selectedPocket?.type) {
  if (!type || !pockets[color][type] || type === 'k') return false;
  if (game.get(square)) return false;
  if (type === 'p' && (square[1] === '1' || square[1] === '8')) return false;
  const fen = boardPlacementWithDrop(game.fen(), square, color === 'w' ? type.toUpperCase() : type);
  if (!fen) return false;
  try { const check = new Chess(fen); return !check.isCheck(); }
  catch { return false; }
}
function getDropTargets(type, color = game.turn()) {
  const targets = [];
  if (!pockets[color][type]) return targets;
  for (const file of FILES) for (let rank = 1; rank <= 8; rank++) {
    const square = `${file}${rank}`;
    if (dropIsLegal(square, color, type)) targets.push(square);
  }
  return targets;
}
function saveSnapshot(move) {
  history.push({ fen: game.fen(), pockets: clonePockets(), promoted: new Set(promotedSquares), move, color: game.turn() });
}
function makeBoardMove(from, to, promotion = 'q') {
  const snapshot = { fen: game.fen(), pockets: clonePockets(), promoted: new Set(promotedSquares), move: null, color: game.turn() };
  const movedPromoted = promotedSquares.has(from);
  history.push(snapshot);
  try {
    const move = game.move({ from, to, promotion });
    if (!move) { history.pop(); return false; }
    snapshot.move = { san: move.san, from, to, kind: 'move' };
    const capturedSquare = move.flags.includes('e') ? `${to[0]}${Number(to[1]) + (move.color === 'w' ? -1 : 1)}` : to;
    const capturedPromoted = promotedSquares.has(capturedSquare);
    if (move.captured) pockets[move.color][capturedPromoted ? 'p' : move.captured] += 1;
    promotedSquares.delete(from);
    promotedSquares.delete(capturedSquare);
    promotedSquares.delete(to);
    if (movedPromoted || move.promotion) promotedSquares.add(to);
    clearSelection();
    resetSuggestionUI();
    refresh();
    return true;
  } catch { history.pop(); return false; }
}
function makeDrop(square, type = selectedPocket?.type, color = game.turn()) {
  if (!dropIsLegal(square, color, type)) return false;
  const beforeFen = game.fen();
  const piece = color === 'w' ? type.toUpperCase() : type;
  const nextFen = boardPlacementWithDrop(beforeFen, square, piece);
  const notation = `${type.toUpperCase()}@${square}`;
  saveSnapshot({ san: notation, from: null, to: square, kind: 'drop', type });
  pockets[color][type] -= 1;
  try { game.load(nextFen); }
  catch { history.pop(); pockets[color][type] += 1; return false; }
  clearSelection();
  resetSuggestionUI();
  refresh();
  return true;
}
function clearSelection() { selectedSquare = null; selectedPocket = null; legalTargets = []; }
function resetSuggestionUI() {
  latestSuggestion = null;
  $('#best-move').textContent = '—';
  $('#best-move-desc').textContent = 'Position changed. Scan again for a fresh plan.';
  $('#try-move').disabled = true;
}
function chooseSquare(square) {
  const target = legalTargets.find(item => item.to === square);
  if (target && selectedSquare) { makeBoardMove(selectedSquare, square); return; }
  if (selectedPocket && legalTargets.includes(square)) { makeDrop(square); return; }
  const piece = game.get(square);
  if (piece && piece.color === game.turn()) {
    selectedSquare = square;
    selectedPocket = null;
    legalTargets = game.moves({ square, verbose: true }).map(move => ({ to: move.to, capture: Boolean(move.captured) }));
  } else clearSelection();
  renderBoard();
  renderPockets();
}
function selectPocket(color, type) {
  if (color !== game.turn() || !pockets[color][type]) return;
  selectedSquare = null;
  selectedPocket = { color, type };
  legalTargets = getDropTargets(type, color);
  renderBoard();
  renderPockets();
}
function renderBoard() {
  const board = $('#board');
  const rows = flipped ? [...Array(8).keys()] : [...Array(8).keys()].reverse();
  const files = flipped ? [...FILES].reverse() : [...FILES];
  const lastMove = history.at(-1)?.move;
  const checkedKing = game.isCheck() ? findKing(game.turn()) : null;
  board.innerHTML = '';
  for (const row of rows) for (const file of files) {
    const rank = row + 1;
    const square = algebraic(FILES.indexOf(file), rank);
    const piece = game.get(square);
    const cell = document.createElement('div');
    cell.className = `square ${squareColor(square)}`;
    cell.setAttribute('role', 'gridcell');
    cell.setAttribute('aria-label', `${square}${piece ? `, ${piece.color === 'w' ? 'white' : 'black'} ${piece.type}` : ''}`);
    if (selectedSquare === square || selectedPocket && legalTargets.includes(square) && game.turn() === selectedPocket.color && false) cell.classList.add('selected');
    if (lastMove && (lastMove.from === square || lastMove.to === square)) cell.classList.add('last-move');
    if (checkedKing === square) cell.classList.add('in-check');
    if (legalTargets.some(target => (typeof target === 'string' ? target : target.to) === square)) {
      cell.classList.add(piece ? 'legal-capture' : 'legal-target');
    }
    if (latestSuggestion && latestSuggestion.to === square) cell.classList.add('hint-target');
    if (piece) {
      const glyph = document.createElement('span');
      glyph.className = `piece ${piece.color === 'w' ? 'white-piece' : 'black-piece'}`;
      glyph.textContent = GLYPHS[piece.color][piece.type];
      glyph.draggable = true;
      glyph.addEventListener('dragstart', event => { if (piece.color !== game.turn()) { event.preventDefault(); return; } selectedSquare = square; legalTargets = game.moves({ square, verbose: true }).map(m => ({ to: m.to, capture: !!m.captured })); event.dataTransfer.setData('text/plain', square); setTimeout(renderBoard, 0); });
      cell.append(glyph);
    }
    if (file === (flipped ? 'h' : 'a')) { const coord = document.createElement('span'); coord.className = 'coord rank'; coord.textContent = rank; cell.append(coord); }
    if (rank === (flipped ? 8 : 1)) { const coord = document.createElement('span'); coord.className = 'coord file'; coord.textContent = file; cell.append(coord); }
    cell.addEventListener('click', () => chooseSquare(square));
    cell.addEventListener('dragover', event => { if (selectedSquare) event.preventDefault(); });
    cell.addEventListener('drop', event => { event.preventDefault(); const from = event.dataTransfer.getData('text/plain') || selectedSquare; if (from) makeBoardMove(from, square); });
    board.append(cell);
  }
  $('#rank-coords').innerHTML = rows.map(n => `<span>${n + 1}</span>`).join('');
  $('#file-coords').innerHTML = files.map(file => `<span>${file}</span>`).join('');
  $('#turn-label').textContent = `${sideName(game.turn())} to move`;
  $('#turn-dot').classList.toggle('black', game.turn() === 'b');
  $('#move-count').textContent = `Move ${game.moveNumber()}`;
  $('#opponent-sub').textContent = `Black · ${game.turn() === 'b' ? 'to move' : 'waiting'}`;
  $('#you-sub').textContent = `White · ${game.turn() === 'w' ? 'to move' : 'waiting'}`;
  $('#fen-display').textContent = crazyFen();
  $('#undo-button').disabled = history.length === 0;
  $('#undo-button').style.opacity = history.length ? '1' : '.45';
}
function renderPockets() {
  for (const color of ['w', 'b']) {
    const node = color === 'w' ? $('#white-pocket') : $('#black-pocket');
    node.innerHTML = '';
    const types = TYPES.filter(type => pockets[color][type] > 0);
    if (!types.length) { node.innerHTML = '<span class="pocket-empty">Nothing yet</span>'; continue; }
    for (const type of types) {
      const piece = document.createElement('button');
      piece.className = `pocket-piece ${color === 'w' ? 'white-piece' : 'black-piece'}${selectedPocket?.color === color && selectedPocket?.type === type ? ' selected' : ''}`;
      piece.type = 'button';
      piece.title = `Drop ${sideName(color)} ${type}`;
      piece.innerHTML = `<span class="pocket-glyph">${GLYPHS[color][type]}</span><span class="pocket-count">${pockets[color][type]}</span>`;
      piece.disabled = color !== game.turn();
      piece.addEventListener('click', () => selectPocket(color, type));
      node.append(piece);
    }
  }
  const material = color => {
    const count = TYPES.reduce((sum, type) => sum + pockets[color][type], 0);
    return count ? TYPES.filter(type => pockets[color][type]).map(type => `<span class="material-piece">${GLYPHS[color][type]}</span><span class="material-count">${pockets[color][type]}</span>`).join('') : '';
  };
  $('#opponent-material').innerHTML = material('b');
  $('#you-material').innerHTML = material('w');
}
function renderHistory() {
  const node = $('#move-list');
  const pairCount = Math.ceil(history.length / 2);
  $('#history-count').textContent = `${history.length} ${history.length === 1 ? 'ply' : 'plies'}`;
  if (!history.length) { node.innerHTML = '<div class="empty-history">Moves will appear here as you play.</div>'; return; }
  node.innerHTML = '';
  for (let index = 0; index < pairCount; index++) {
    const row = document.createElement('div'); row.className = 'move-row';
    row.innerHTML = `<span class="move-number">${index + 1}.</span><span class="move-cell">${history[index * 2]?.move.san || ''}</span><span class="move-cell">${history[index * 2 + 1]?.move.san || ''}</span>`;
    node.append(row);
  }
}
function findKing(color, position = game) {
  for (const rank of '12345678') for (const file of FILES) { const square = `${file}${rank}`; const piece = position.get(square); if (piece?.type === 'k' && piece.color === color) return square; }
  return null;
}
function evaluate(position, hand) {
  let score = 0;
  const board = position.board();
  let phase = 0;
  for (let r = 0; r < 8; r++) for (let f = 0; f < 8; f++) {
    const piece = board[r][f]; if (!piece) continue;
    const sign = piece.color === 'w' ? 1 : -1;
    score += sign * VALUES[piece.type];
    if (piece.type !== 'p' && piece.type !== 'k') phase++;
    const advance = piece.color === 'w' ? 6 - r : r - 1;
    if (piece.type === 'p') score += sign * Math.max(0, advance) * .035;
    if (['n', 'b'].includes(piece.type) && r >= 2 && r <= 5 && f >= 2 && f <= 5) score += sign * .08;
    const square = `${FILES[f]}${8-r}`;
    if (piece.type !== 'k' && position.isAttacked(square, piece.color === 'w' ? 'b' : 'w')) {
      const defended = position.isAttacked(square, piece.color);
      score -= sign * VALUES[piece.type] * (defended ? .045 : .2);
    }
  }
  for (const color of ['w', 'b']) for (const type of TYPES) score += (color === 'w' ? 1 : -1) * VALUES[type] * (hand[color][type] || 0) * 1.13;
  if (position.isCheck()) score += position.turn() === 'w' ? -0.18 : 0.18;
  const whiteKing = findKing('w', position), blackKing = findKing('b', position);
  if (whiteKing && position.isAttacked(whiteKing, 'b')) score -= .25;
  if (blackKing && position.isAttacked(blackKing, 'w')) score += .25;
  return score;
}
function getCandidates() {
  const color = game.turn();
  const candidates = game.moves({ verbose: true }).map(move => ({ kind: 'move', from: move.from, to: move.to, promotion: move.promotion, san: move.san, captured: move.captured, moving: move.piece }));
  for (const type of TYPES) if (pockets[color][type]) for (const square of getDropTargets(type, color)) candidates.push({ kind: 'drop', to: square, type, san: `${type.toUpperCase()}@${square}` });
  return candidates;
}
function evaluateCandidate(candidate) {
  const test = new Chess(game.fen());
  const hand = clonePockets();
  try {
    if (candidate.kind === 'move') {
      const move = test.move({ from: candidate.from, to: candidate.to, promotion: candidate.promotion || 'q' });
      if (move?.captured) hand[move.color][move.captured]++;
    } else {
      const fen = boardPlacementWithDrop(game.fen(), candidate.to, game.turn() === 'w' ? candidate.type.toUpperCase() : candidate.type);
      test.load(fen); hand[game.turn()][candidate.type]--;
    }
  } catch { return game.turn() === 'w' ? -999 : 999; }
  const raw = evaluate(test, hand);
  return raw;
}
function analyzePosition() {
  const currentScore = evaluate(game, pockets);
  const candidates = getCandidates();
  if (!candidates.length) {
    latestSuggestion = null;
    $('#best-move').textContent = game.isCheckmate() ? 'MATE' : '—';
    $('#best-move-desc').textContent = game.isCheckmate() ? `${sideName(game.turn())} has no escape.` : 'No legal moves in this position.';
    $('#try-move').disabled = true;
    renderInsights(currentScore, null);
    renderEvaluation(currentScore);
    renderBoard();
    return;
  }
  const ranked = candidates.map(candidate => ({ ...candidate, value: evaluateCandidate(candidate) }));
  ranked.sort((a, b) => game.turn() === 'w' ? b.value - a.value : a.value - b.value);
  latestSuggestion = ranked[0];
  renderEvaluation(currentScore);
  renderInsights(currentScore, ranked[0]);
  $('#best-move').textContent = ranked[0].san;
  $('#best-move-desc').textContent = describeMove(ranked[0]);
  $('#try-move').disabled = false;
  renderBoard();
}
function describeMove(move) {
  if (move.kind === 'drop') return `Drop a ${move.type === 'n' ? 'knight' : ({q:'queen',r:'rook',b:'bishop',p:'pawn'})[move.type]} into the position.`;
  if (move.captured) return `Win a ${({q:'queen',r:'rook',b:'bishop',n:'knight',p:'pawn'})[move.captured]} and add it to your pocket.`;
  if (move.san.includes('+')) return 'Give check and force a response.';
  return `Play ${move.san} to improve your position.`;
}
function renderEvaluation(score) {
  const shown = Math.max(-9.9, Math.min(9.9, score));
  $('#eval-number').textContent = `${shown >= 0 ? '+' : ''}${shown.toFixed(1)}`;
  $('#eval-side').textContent = Math.abs(shown) < .2 ? 'EVEN' : shown > 0 ? 'WHITE' : 'BLACK';
  $('#eval-number').style.color = Math.abs(shown) < .2 ? '#d4fb69' : shown > 0 ? '#d4fb69' : '#d7ded5';
  const percent = 50 + Math.max(-42, Math.min(42, shown * 10));
  const fill = $('#eval-fill');
  fill.style.width = `${Math.abs(percent - 50) * 2}%`;
  fill.style.background = shown >= 0 ? '#71885a' : '#899087';
  fill.style.marginLeft = shown >= 0 ? '0' : 'auto';
}
function renderInsights(score, best) {
  const items = [];
  if (game.isCheck()) items.push({ icon: '!', text: `${sideName(game.turn())} is in check. Find a safe response first.`, warning: true });
  const side = game.turn();
  const pocketCount = TYPES.reduce((sum, type) => sum + pockets[side][type], 0);
  if (pocketCount) {
    const premium = TYPES.filter(type => pockets[side][type] > 0).map(type => type.toUpperCase()).join(' · ');
    items.push({ icon: '↘', text: `Pocket ready: ${premium}. A drop can create a brand-new threat.` });
  } else items.push({ icon: '＋', text: 'No pieces in hand yet. Captures become future drop threats.' });
  if (best?.kind === 'drop') items.push({ icon: '✳', text: `${best.type.toUpperCase()}@${best.to} is the standout drop in this scan.` });
  else if (best?.captured) items.push({ icon: '✳', text: `The capture on ${best.to} adds a ${best.captured.toUpperCase()} to your pocket.` });
  else if (best) items.push({ icon: '✳', text: `Consider ${best.san}; look for a follow-up drop after your opponent replies.` });
  const ownKing = findKing(side);
  if (ownKing && game.isAttacked(ownKing, side === 'w' ? 'b' : 'w') && !game.isCheck()) items.push({ icon: '!', text: 'Your king is under pressure. Keep an eye on forcing checks.', warning: true });
  $('#insights').innerHTML = items.slice(0, 3).map(item => `<div class="insight${item.warning ? ' warning' : ''}"><span class="insight-mark">${item.icon}</span><span>${item.text}</span></div>`).join('');
}
function refresh() { renderBoard(); renderPockets(); renderHistory(); }
function showToast(message) {
  const toast = $('#toast'); toast.textContent = message; toast.classList.add('show'); clearTimeout(toastTimer); toastTimer = setTimeout(() => toast.classList.remove('show'), 2200);
}
function undo() {
  const state = history.pop(); if (!state) return;
  game.load(state.fen); pockets = clonePockets(state.pockets); promotedSquares = new Set(state.promoted); clearSelection(); latestSuggestion = null;
  $('#best-move').textContent = '—'; $('#best-move-desc').textContent = 'Scan the position to find a plan.'; $('#try-move').disabled = true;
  refresh();
}
function openImport(prefill = '') { $('#fen-input').value = prefill; $('#modal-error').textContent = ''; $('#import-modal').hidden = false; $('#fen-input').focus(); }
function loadPosition(input) {
  try {
    const state = parseFen(input); game = state.parsed; pockets = state.nextPockets; promotedSquares = state.promoted; history = []; clearSelection(); latestSuggestion = null;
    $('#best-move').textContent = '—'; $('#best-move-desc').textContent = 'Scan the position to find a plan.'; $('#try-move').disabled = true;
    $('#import-modal').hidden = true; refresh(); renderEvaluation(evaluate(game, pockets));
    const overlay = $('#board-overlay'); overlay.hidden = false; setTimeout(() => overlay.hidden = true, 1300);
  } catch (error) { $('#modal-error').textContent = error.message; }
}

$('#board').addEventListener('click', event => { if (event.target === $('#board')) clearSelection(); });
$('#undo-button').addEventListener('click', undo);
$('#flip-button').addEventListener('click', () => { flipped = !flipped; renderBoard(); });
$('#copy-fen').addEventListener('click', async () => { try { await navigator.clipboard.writeText(crazyFen()); showToast('Crazyhouse FEN copied'); } catch { showToast('Clipboard access is unavailable'); } });
$('#fen-edit').addEventListener('click', () => openImport(crazyFen()));
$('#import-open').addEventListener('click', () => openImport(''));
$('#load-fen').addEventListener('click', () => loadPosition($('#fen-input').value));
$('#fen-input').addEventListener('keydown', event => { if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') loadPosition(event.currentTarget.value); });
$('#new-game').addEventListener('click', () => { game = new Chess(); pockets = { w: emptyPocket(), b: emptyPocket() }; promotedSquares = new Set(); history = []; clearSelection(); latestSuggestion = null; $('#best-move').textContent = '—'; $('#best-move-desc').textContent = 'Scan the position to find a plan.'; $('#try-move').disabled = true; renderEvaluation(0); refresh(); });
$('#analyze-button').addEventListener('click', analyzePosition);
$('#try-move').addEventListener('click', () => { if (!latestSuggestion) return; latestSuggestion.kind === 'drop' ? makeDrop(latestSuggestion.to, latestSuggestion.type) : makeBoardMove(latestSuggestion.from, latestSuggestion.to, latestSuggestion.promotion || 'q'); });
document.querySelectorAll('[data-close]').forEach(button => button.addEventListener('click', () => { $('#import-modal').hidden = true; }));
$('#import-modal').addEventListener('click', event => { if (event.target === $('#import-modal')) $('#import-modal').hidden = true; });
$('#help-button').addEventListener('click', () => { $('#help-modal').hidden = false; });
document.querySelectorAll('[data-help-close]').forEach(button => button.addEventListener('click', () => { $('#help-modal').hidden = true; }));
document.addEventListener('keydown', event => { if (event.key === 'Escape') { $('#import-modal').hidden = true; $('#help-modal').hidden = true; } });

renderEvaluation(0);
refresh();
