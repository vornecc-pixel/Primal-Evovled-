const DEFAULTS = {
  enabled: true,
  mode: 'humanized',
  activeProfileId: 'casual',
  profiles: [],
};

chrome.runtime.onInstalled.addListener(async () => {
  const stored = await chrome.storage.local.get(['enabled', 'mode', 'activeProfileId', 'profiles']);
  const missing = {};
  for (const [key, value] of Object.entries(DEFAULTS)) if (stored[key] === undefined) missing[key] = value;
  if (Object.keys(missing).length) await chrome.storage.local.set(missing);
});

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type === 'open-dashboard') {
    chrome.tabs.create({ url: chrome.runtime.getURL('dashboard.html') });
    sendResponse({ ok: true });
    return false;
  }
  if (message?.type === 'get-summary') {
    chrome.storage.local.get(['enabled', 'mode', 'activeProfileId', 'profiles']).then(sendResponse);
    return true;
  }
  if (message?.type === 'set-quick-mode') {
    chrome.storage.local.set({ mode: message.mode }).then(() => sendResponse({ ok: true }));
    return true;
  }
  if (message?.type === 'set-enabled') {
    chrome.storage.local.set({ enabled: Boolean(message.enabled) }).then(() => sendResponse({ ok: true }));
    return true;
  }
  return false;
});
