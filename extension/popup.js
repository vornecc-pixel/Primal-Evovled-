const $ = selector => document.querySelector(selector);
const send = message => chrome.runtime.sendMessage(message);
const presets = [
  { id: 'beginner', name: 'Beginner', elo: 800 },
  { id: 'casual', name: 'Casual Player', elo: 1400 },
  { id: 'intermediate', name: 'Intermediate', elo: 1800 },
  { id: 'advanced', name: 'Advanced', elo: 2200 },
  { id: 'expert', name: 'Expert', elo: 2500 },
  { id: 'candidate-master', name: 'Candidate Master', elo: 2650 },
  { id: 'fide-master', name: 'FIDE Master', elo: 2750 },
  { id: 'international-master', name: 'International Master', elo: 2850 },
  { id: 'grandmaster', name: 'Grandmaster', elo: 3000 },
  { id: 'super-grandmaster', name: 'Super Grandmaster', elo: 3200 },
];
let state;
function profile() { return state?.profiles?.find(item => item.id === state.activeProfileId); }
function render() {
  if (!state) return;
  $('#enabled').checked = state.enabled !== false;
  $('#status').textContent = state.enabled === false ? 'Paused' : 'Enabled · local engine';
  document.querySelectorAll('[data-mode]').forEach(button => button.classList.toggle('active', button.dataset.mode === state.mode));
  const active = profile();
  const preset = presets.find(item => item.id === state.activeProfileId);
  $('#profile-name').textContent = active?.name || preset?.name || 'Custom profile';
  $('#profile-elo').textContent = active?.humanization?.elo ? `~${active.humanization.elo} Elo*` : preset ? `~${preset.elo} Elo*` : 'Custom strength';
}
async function init() {
  state = await send({ type: 'get-summary' });
  render();
  $('#enabled').addEventListener('change', async event => {
    state.enabled = event.target.checked;
    await send({ type: 'set-enabled', enabled: state.enabled });
    render();
  });
  document.querySelectorAll('[data-mode]').forEach(button => button.addEventListener('click', async () => {
    state.mode = button.dataset.mode;
    await send({ type: 'set-quick-mode', mode: state.mode });
    render();
  }));
  $('#open-dashboard').addEventListener('click', () => send({ type: 'open-dashboard' }));
  $('#profile-link').addEventListener('click', () => send({ type: 'open-dashboard' }));
  chrome.storage.onChanged.addListener((changes, area) => {
    if (area === 'local' && ['enabled', 'mode', 'activeProfileId', 'profiles'].some(key => changes[key])) {
      chrome.storage.local.get(['enabled', 'mode', 'activeProfileId', 'profiles']).then(next => { state = next; render(); });
    }
  });
}
init();
