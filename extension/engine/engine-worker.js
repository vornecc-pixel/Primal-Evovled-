importScripts('stockfish.js');

let engine = null;
let booting = null;
let closed = false;

function send(type, payload = {}) { self.postMessage({ type, ...payload }); }
async function start() {
  if (engine) return engine;
  if (booting) return booting;
  closed = false;
  booting = (async () => {
    try {
      const root = new URL('.', self.location.href).href;
      engine = await Stockfish({
        locateFile: file => new URL(file, root).href,
        mainScriptUrlOrBlob: new URL('stockfish.js', root).href,
        print: line => send('line', { line: String(line) }),
        printErr: line => send('stderr', { line: String(line) }),
      });
      if (closed) { try { engine.postMessage('quit'); } catch {} engine = null; return null; }
      engine.addMessageListener(line => send('line', { line: String(line) }));
      send('ready');
      return engine;
    } catch (error) {
      engine = null;
      send('error', { message: error?.message || String(error) });
      throw error;
    } finally { booting = null; }
  })();
  return booting;
}

self.onmessage = async event => {
  const message = event.data || {};
  if (message.type === 'start') { await start(); return; }
  if (message.type === 'stop') {
    closed = true;
    if (engine) { try { engine.postMessage('stop'); engine.postMessage('quit'); } catch {} }
    engine = null;
    send('stopped');
    return;
  }
  if (message.type === 'mount-tablebase') {
    try {
      const instance = await start();
      const requested = String(message.path || '/syzygy').split(String.fromCharCode(92)).join('/');
      const path = `/${requested.split('/').filter(Boolean).join('/')}`;
      instance.FS.mkdirTree(path);
      let count = 0;
      for (const file of message.files || []) {
        const name = String(file.name || '').split('/').pop();
        if (!/\.(rtbw|rtbz)$/i.test(name)) continue;
        instance.FS.writeFile(`${path}/${name}`, new Uint8Array(file.buffer));
        count++;
      }
      mountedTablebases = count;
      mountedTablebasePath = path;
      instance.postMessage(`setoption name SyzygyPath value ${path}`);
      send('tablebases-mounted', { count, path });
    } catch (error) { send('tablebase-error', { message: `Tablebase mount failed: ${error?.message || error}` }); }
    return;
  }
  if (message.type === 'command') {
    const instance = await start();
    if (closed) return;
    try { instance.postMessage(String(message.command)); }
    catch (error) { send('error', { message: error?.message || String(error) }); }
  }
};

let mountedTablebases = 0;
let mountedTablebasePath = '/syzygy';
